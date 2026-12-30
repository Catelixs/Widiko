import AppKit
import EventKit

/// Appointments and reminders of the Mac itself. macOS asks permission the first time such a
/// widget is on the desktop; nothing leaves the Mac.
final class Agenda: ObservableObject {
    static let shared = Agenda()

    struct Item: Equatable, Hashable, Identifiable {
        var title: String
        var date: Date?
        var isAllDay = false
        var colour: String
        /// Over from this moment.
        var end: Date?
        /// To tick off a reminder.
        var id = ""
        var calendar = ""
    }

    struct Source: Equatable, Identifiable {
        let id: String, title: String, isReminders: Bool
        var canWrite = true
    }

    /// The calendars and the lists with reminders of this Mac, to leave some out.
    @Published private(set) var sources: [Source] = []
    /// Ticked a moment ago: still in sight, so a click by accident can be taken back.
    @Published private(set) var ticked: Set<String> = []
    static let patience: TimeInterval = 2.5
    private var waits: [String: DispatchWorkItem] = [:]
    /// Tests wait by themselves.
    var wait: (DispatchWorkItem) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + Agenda.patience, execute: $0) }
    /// Tells the Reminders app. Tests put something else here.
    lazy var complete: (String) throws -> Void = { [weak self] id in
        guard let store = self?.store, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        reminder.isCompleted = true
        try store.save(reminder, commit: true)
    }

    /// Added a moment ago, to scroll to.
    @Published private(set) var newest: String?
    /// Makes it in the Reminders app and tells what it is there. Tests put something else here.
    lazy var create: (String, String, [String]) throws -> Item? = { [weak self] title, list, hidden in
        guard let store = self?.store else { return nil }
        let all = store.calendars(for: .reminder).filter(\.allowsContentModifications), usual = store.defaultCalendarForNewReminders()
        // Never in a list this widget does not show: it would be gone at once.
        guard let place = all.first(where: { $0.calendarIdentifier == list && !hidden.contains(list) }) ?? all.first(where: { $0.calendarIdentifier == usual?.calendarIdentifier && !hidden.contains($0.calendarIdentifier) })
            ?? all.first(where: { !hidden.contains($0.calendarIdentifier) }) else { return nil }
        let reminder = EKReminder(eventStore: store)
        (reminder.title, reminder.calendar) = (title, place)
        try store.save(reminder, commit: true)
        return Item(title: title, isAllDay: true, colour: place.color.hex, id: reminder.calendarItemIdentifier, calendar: place.calendarIdentifier)
    }

    /// Every line is one. Tells which lines could not be added, or were too many for one time, to try those again.
    func add(_ text: String, to list: String, without hidden: [String]) -> String {
        let lines = TaskItem.lines(text)
        defer { refresh() }
        for (index, line) in lines.prefix(50).enumerated() {
            let left = lines[index...].joined(separator: "\n")
            do {
                guard let item = try create(line, list, hidden) else {
                    Store.shared.message = L("There is no list for new reminders. Make one in the Reminders app.")
                    return left
                }
                if !reminders.contains(where: { $0.id == item.id }) { reminders.append(item) }
                newest = item.id
                forget(.reminder)
            } catch {
                Store.shared.message = L("This reminder could not be added: %@", error.localizedDescription)
                return left
            }
        }
        return lines.dropFirst(50).joined(separator: "\n")
    }

    @Published private(set) var events: [Item] = []
    @Published private(set) var reminders: [Item] = []
    @Published private(set) var refused: Set<EKEntityType> = []
    /// What macOS allows now; nil when it has not been asked yet. Someone can change it in System Settings at any time.
    lazy var isAllowed: (EKEntityType) -> Bool? = { type in
        let status = EKEventStore.authorizationStatus(for: type)
        if status == .notDetermined { return nil }
        if #available(macOS 14, *) { return status == .fullAccess }
        return status == .authorized
    }
    private var store: EKEventStore?
    private var active: Set<EKEntityType> = []
    private var timer: Timer?
    /// macOS answers in its own time: how many questions were asked, and the newest one that was answered.
    private var asked: [EKEntityType: Int] = [:], answered: [EKEntityType: Int] = [:]

    static var sample: [Item] {
        let day = Calendar.current.startOfDay(for: Date())
        return [
            Item(title: L("Team meeting"), date: day.addingTimeInterval(9.5 * 3600), colour: "#4F9DFF"),
            Item(title: L("Lunch with Sam"), date: day.addingTimeInterval(12.5 * 3600), colour: "#FF9F2E"),
            Item(title: L("Dentist"), date: day.addingTimeInterval(39 * 3600), colour: "#FF5CA8"),
            Item(title: L("Birthday"), date: day.addingTimeInterval(48 * 3600), isAllDay: true, colour: "#34C76A")
        ]
    }

    static var sampleReminders: [Item] {
        [L("Buy groceries"), L("Water the plants"), L("Call the garage"), L("Plan the weekend")].map { Item(title: $0, colour: "#4F9DFF", id: $0) }
    }

    func setActive(_ types: Set<EKEntityType>) {
        guard types != active else { return }
        active = types
        timer?.invalidate()
        timer = nil
        // Tests must not ask the user anything.
        #if DEBUG
        let mayAsk = PermissionTest.isOn
        #else
        let mayAsk = false
        #endif
        guard !types.isEmpty, Hook.value("WIDIKO_HOME") == nil || mayAsk else { return }
        if store == nil {
            store = EKEventStore()
            NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .EKEventStoreChanged, object: nil)
            for name in [Notification.Name.NSCalendarDayChanged, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange] { NotificationCenter.default.addObserver(self, selector: #selector(changed), name: name, object: nil) }
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(changed), name: NSWorkspace.didWakeNotification, object: nil)
            // Back from System Settings, where someone may have allowed it.
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(switched), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        for type in types { ask(type) }
    }

    private func ask(_ type: EKEntityType) {
        let done: (Bool, Error?) -> Void = { [weak self] allowed, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if allowed { self.refused.remove(type); self.refresh() } else { self.refused.insert(type) }
            }
        }
        if #available(macOS 14, *) {
            if type == .event { store?.requestFullAccessToEvents(completion: done) } else { store?.requestFullAccessToReminders(completion: done) }
        } else {
            store?.requestAccess(to: type, completion: done)
        }
    }

    /// macOS may tell this from any thread, and sometimes just before the change can be read.
    @objc private func changed() {
        DispatchQueue.main.async { [weak self] in
            self?.store?.refreshSourcesIfNecessary()
            self?.refresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.refresh() }
        }
    }

    @objc private func switched() { if !refused.isEmpty { refresh() } }

    /// Allowed after all, or not any more: then what was read before goes away too.
    func checkPermissions(_ types: Set<EKEntityType>) {
        for type in types {
            switch isAllowed(type) {
            case true? where refused.contains(type):
                refused.remove(type)
                // It was made when it could not read anything.
                store?.reset()
            case false?:
                if !refused.contains(type) { refused.insert(type) }
                forget(type)
                if type == .event { if !events.isEmpty { events = [] } } else if !reminders.isEmpty { reminders = [] }
            default: break
            }
        }
    }

    /// What a widget shows: nothing that is over, and nothing from a calendar that was left out.
    static func shown(_ items: [Item], now: Date, without hidden: [String]) -> [Item] {
        items.filter { ($0.end ?? .distantFuture) > now && !hidden.contains($0.calendar) }
    }

    func tick(_ id: String) {
        guard !id.isEmpty else { return }
        // Ticked again later, it gets the whole time again.
        waits.removeValue(forKey: id)?.cancel()
        if ticked.remove(id) != nil { return }
        ticked.insert(id)
        let work = DispatchWorkItem { [weak self] in self?.finish(id) }
        waits[id] = work
        wait(work)
    }

    private func finish(_ id: String) {
        waits.removeValue(forKey: id)?.cancel()
        guard ticked.contains(id) else { return }
        do {
            try complete(id)
            reminders.removeAll { $0.id == id }
            forget(.reminder)
        } catch { Store.shared.message = L("This reminder could not be ticked off: %@", error.localizedDescription) }
        ticked.remove(id)
        refresh()
    }

    /// Widiko stops: do not wait any longer.
    func finishNow() { ticked.forEach(finish) }

    /// The number of a new question.
    func question(_ type: EKEntityType) -> Int {
        asked[type, default: 0] += 1
        return asked[type]!
    }

    /// An answer that is older than what is shown does not count any more.
    func answer(_ number: Int, _ type: EKEntityType, _ items: [Item]) {
        guard number > answered[type, default: 0] else { return }
        answered[type] = number
        if type == .event { if events != items { events = items } } else if reminders != items { reminders = items }
    }

    /// What was asked before this moment is out of date.
    private func forget(_ type: EKEntityType) { answered[type] = asked[type, default: 0] }

    #if DEBUG
    func pretend(_ items: [Item]) { reminders = items }
    #endif

    private func refresh() {
        guard let store else { return }
        checkPermissions(active)
        let found = [(EKEntityType.event, false), (.reminder, true)].filter { active.contains($0.0) && !refused.contains($0.0) }
            .flatMap { type, isReminders in store.calendars(for: type).map { Source(id: $0.calendarIdentifier, title: $0.title, isReminders: isReminders, canWrite: $0.allowsContentModifications) } }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        if found != sources { sources = found }
        if active.contains(.event), !refused.contains(.event) {
            let number = question(.event)
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let now = Date(), end = now.addingTimeInterval(14 * 86400)
                let found = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
                    .filter { $0.endDate > now && $0.status != .canceled }.sorted { $0.startDate < $1.startDate }.prefix(100)
                    .map { Item(title: $0.title ?? "", date: $0.startDate, isAllDay: $0.isAllDay, colour: $0.calendar?.color.hex ?? "#4F9DFF", end: $0.endDate, calendar: $0.calendar?.calendarIdentifier ?? "") }
                DispatchQueue.main.async { self?.answer(number, .event, Array(found)) }
            }
        }
        if active.contains(.reminder), !refused.contains(.reminder) {
            let number = question(.reminder)
            store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) { [weak self] all in
                // Without a date: the newest last, where it was typed.
                let found = (all ?? []).sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }.map { reminder in
                    Item(title: reminder.title ?? "", date: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                         isAllDay: reminder.dueDateComponents?.hour == nil, colour: reminder.calendar?.color.hex ?? "#4F9DFF", id: reminder.calendarItemIdentifier, calendar: reminder.calendar?.calendarIdentifier ?? "")
                }
                let dated = found.filter { $0.date != nil }.sorted { $0.date! < $1.date! }, rest = found.filter { $0.date == nil }
                DispatchQueue.main.async { self?.answer(number, .reminder, Array(dated.prefix(300)) + rest.suffix(300)) }
            }
        }
    }

    static func openPrivacy(_ reminders: Bool) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(reminders ? "Reminders" : "Calendars")")!)
    }
}

/// Texts that change by themselves. Only traditional proverbs: nobody owns those.
enum Phrases {
    static func proverb(_ date: Date) -> String {
        let list = L("language code") == "nl" ? dutch : english
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return list[day % list.count]
    }

    /// Your own texts take turns, one a day.
    static func text(_ element: Element, _ date: Date) -> String {
        switch element.phrase {
        case .proverb: return proverb(date)
        case .greeting: return greeting(date)
        case .own:
            let list = Wheel.options(element.text), day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
            return list.isEmpty ? L("Write something here") : list[day % list.count]
        }
    }

    static func greeting(_ date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 0..<6: return L("Good night")
        case 6..<12: return L("Good morning")
        case 12..<18: return L("Good afternoon")
        default: return L("Good evening")
        }
    }

    private static let english = [
        "Many hands make light work.", "Actions speak louder than words.", "Every cloud has a silver lining.", "Practice makes perfect.",
        "Better late than never.", "Slow and steady wins the race.", "Where there's a will, there's a way.", "A stitch in time saves nine.",
        "Still waters run deep.", "Look before you leap.", "The early bird catches the worm.", "All that glitters is not gold.",
        "You reap what you sow.", "Two heads are better than one.", "Strike while the iron is hot.", "Rome wasn't built in a day.",
        "Great oaks from little acorns grow.", "Well begun is half done.", "After rain comes sunshine.", "Laughter is the best medicine.", "Home is where the heart is."
    ]

    private static let dutch = [
        "Vele handen maken licht werk.", "Geen woorden maar daden.", "Na regen komt zonneschijn.", "Oefening baart kunst.",
        "Beter laat dan nooit.", "Langzaam aan, dan breekt het lijntje niet.", "Waar een wil is, is een weg.", "Voorkomen is beter dan genezen.",
        "Stille wateren hebben diepe gronden.", "Bezint eer ge begint.", "De morgenstond heeft goud in de mond.", "Het is niet alles goud wat er blinkt.",
        "Wie zaait, zal oogsten.", "Twee weten meer dan één.", "Smeed het ijzer als het heet is.", "Keulen en Aken zijn niet op één dag gebouwd.",
        "Een goed begin is het halve werk.", "Wie het kleine niet eert, is het grote niet weerd.", "Oost west, thuis best.", "De aanhouder wint.", "Goede raad is duur."
    ]
}

enum Countdown {
    /// The moment it counts to: every year again, or once.
    static func target(_ element: Element, now: Date, calendar: Calendar = .current) -> Date {
        guard element.yearly else { return element.moment }
        let wish = calendar.dateComponents([.month, .day, .hour, .minute], from: element.moment)
        if calendar.component(.month, from: now) == wish.month, calendar.component(.day, from: now) == wish.day {
            // Until the moment itself, and then nothing is left for the rest of the day.
            return max(now, calendar.date(bySettingHour: wish.hour ?? 0, minute: wish.minute ?? 0, second: 0, of: now) ?? now)
        }
        return calendar.nextDate(after: now, matching: wish, matchingPolicy: .nextTime) ?? element.moment
    }

    static func days(_ element: Element, now: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: target(element, now: now, calendar: calendar))).day ?? 0
    }

    static func text(_ element: Element, now: Date, calendar: Calendar = .current) -> String {
        let days = abs(days(element, now: now, calendar: calendar))
        switch element.countStyle {
        case .number: return "\(days)"
        case .unit: return days == 1 ? L("day") : L("days")
        case .days: return days == 1 ? L("1 day") : L("%lld days", days)
        case .full:
            let seconds = Int(abs(target(element, now: now, calendar: calendar).timeIntervalSince(now)))
            return L("%lldd %lldh %lldm", seconds / 86400, seconds / 3600 % 24, seconds / 60 % 60)
        }
    }
}
