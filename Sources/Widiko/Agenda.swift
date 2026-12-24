import AppKit
import EventKit

/// Appointments and reminders of the Mac itself. macOS asks permission the first time such a
/// widget is on the desktop; nothing leaves the Mac.
final class Agenda: ObservableObject {
    static let shared = Agenda()

    struct Item: Equatable, Hashable {
        var title: String
        var date: Date?
        var isAllDay = false
        var colour: String
    }

    @Published private(set) var events: [Item] = []
    @Published private(set) var reminders: [Item] = []
    @Published private(set) var refused: Set<EKEntityType> = []
    private var store: EKEventStore?
    private var active: Set<EKEntityType> = []
    private var timer: Timer?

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
        [L("Buy groceries"), L("Water the plants"), L("Call the garage"), L("Plan the weekend")].map { Item(title: $0, colour: "#4F9DFF") }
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
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .EKEventStoreChanged, object: nil)
        }
        let timer = Timer(timeInterval: 300, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 60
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

    @objc private func refresh() {
        guard let store else { return }
        if active.contains(.event), !refused.contains(.event) {
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let now = Date(), end = now.addingTimeInterval(14 * 86400)
                let found = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
                    .filter { $0.endDate > now && $0.status != .canceled }.sorted { $0.startDate < $1.startDate }.prefix(12)
                    .map { Item(title: $0.title ?? "", date: $0.startDate, isAllDay: $0.isAllDay, colour: $0.calendar.color.hex) }
                DispatchQueue.main.async { if self?.events != Array(found) { self?.events = Array(found) } }
            }
        }
        if active.contains(.reminder), !refused.contains(.reminder) {
            store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) { [weak self] all in
                let found = (all ?? []).map { reminder in
                    Item(title: reminder.title ?? "", date: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                         isAllDay: reminder.dueDateComponents?.hour == nil, colour: reminder.calendar?.color.hex ?? "#4F9DFF")
                }
                .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }.prefix(12)
                DispatchQueue.main.async { if self?.reminders != Array(found) { self?.reminders = Array(found) } }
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
        if calendar.component(.month, from: now) == wish.month, calendar.component(.day, from: now) == wish.day { return calendar.startOfDay(for: now) }
        return calendar.nextDate(after: now, matching: wish, matchingPolicy: .nextTime) ?? element.moment
    }

    static func days(_ element: Element, now: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: target(element, now: now, calendar: calendar))).day ?? 0
    }

    static func text(_ element: Element, now: Date) -> String {
        let days = abs(days(element, now: now))
        switch element.countStyle {
        case .number: return "\(days)"
        case .unit: return days == 1 ? L("day") : L("days")
        case .days: return days == 1 ? L("1 day") : L("%lld days", days)
        case .full:
            let seconds = Int(abs(target(element, now: now).timeIntervalSince(now)))
            return L("%lldd %lldh %lldm", seconds / 86400, seconds / 3600 % 24, seconds / 60 % 60)
        }
    }
}
