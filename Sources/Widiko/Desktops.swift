import AppKit
import SwiftUI

/// A complete desktop that was kept: its widgets and their colours.
struct SavedDesktop: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var theme = Theme()
    var followsWallpaper = false
    var letters = ""
    var widgets: [Widget] = []
    /// Appears by itself at this time, in minutes after midnight.
    var starts: Int?
    /// Only on these days: 1 is Sunday, 7 is Saturday. Empty means every day.
    var days: Set<Int> = []
    /// Goes away again at this time, the first one after it appeared; nil is when another one appears.
    var ends: Int?
    /// Only on this day of the week, for one that stays for days.
    var endDay: Int?

    init(name: String) { self.name = name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, id); name = c.value(.name, name); theme = c.value(.theme, theme); followsWallpaper = c.value(.followsWallpaper, followsWallpaper); letters = c.value(.letters, letters).short(60)
        widgets = try c.decode([Lenient<Widget>].self, forKey: .widgets).compactMap(\.value).withOwnNumbers
        starts = c.value(.starts, starts).flatMap { (0..<1440).contains($0) ? $0 : nil }
        days = Self.tidy(c.value(.days, days))
        ends = c.value(.ends, ends).flatMap { (0..<1440).contains($0) ? $0 : nil }
        endDay = c.value(.endDay, endDay).flatMap { (1...7).contains($0) ? $0 : nil }
    }

    mutating func take(from document: Document) { (theme, followsWallpaper, letters, widgets) = (document.theme, document.followsWallpaper, document.letters, document.widgets) }

    /// All seven is the same as every day.
    static func tidy(_ days: Set<Int>) -> Set<Int> {
        let real = days.intersection(1...7)
        return real.count == 7 ? [] : real
    }

    func appears(on day: Int) -> Bool { days.isEmpty || days.contains(day) }

    /// Both want to appear at the same moment.
    func collides(with other: SavedDesktop) -> Bool { starts != nil && starts == other.starts && (1...7).contains { appears(on: $0) && other.appears(on: $0) } }

    /// Every time it appears in the weeks around a moment. Looked up day by day: when the clocks change, half past two may not
    /// exist, and then it appears at three.
    private func moments(around now: Date, _ calendar: Calendar) -> [Date] {
        guard let starts else { return [] }
        return (-8...8).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: now), appears(on: calendar.component(.weekday, from: day)) else { return nil }
            return calendar.date(bySettingHour: starts / 60, minute: starts % 60, second: 0, of: day)
        }
    }

    /// The last time this one had to appear.
    func moment(before now: Date, _ calendar: Calendar = .current) -> Date? { moments(around: now, calendar).filter { $0 <= now }.max() }
    func moment(after now: Date, _ calendar: Calendar = .current) -> Date? { moments(around: now, calendar).filter { $0 > now }.min() }

    /// When it goes away again, after it appeared for the last time.
    func end(before now: Date, _ calendar: Calendar = .current) -> Date? {
        guard let ends, let start = moment(before: now, calendar) else { return nil }
        // Every day another one: then there is no day to wait for.
        return calendar.nextDate(after: start, matching: DateComponents(hour: ends / 60, minute: ends % 60, second: 0, weekday: days.isEmpty ? nil : endDay), matchingPolicy: .nextTime)
    }

    /// Its time has come and has not passed yet.
    func isOn(_ now: Date, _ calendar: Calendar = .current) -> Bool { moment(before: now, calendar) != nil && end(before: now, calendar).map { $0 > now } ?? true }
}

/// The desktops that were kept. The one that is shown now lives in `Store`; it is put back here when another one takes its place,
/// so every change is kept without having to save anything.
final class Desktops: ObservableObject {
    static let shared = Desktops()

    private struct Contents: Codable {
        var desktops: [SavedDesktop] = []
        /// Until when the times were looked at: a choice made by hand stays until the next time.
        var checked: Date?
        var guest: UUID?
        var before: UUID?

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            desktops = try c.decode([Lenient<SavedDesktop>].self, forKey: .desktops).compactMap(\.value)
            checked = c.value(.checked, checked)
            guest = c.value(.guest, guest)
            before = c.value(.before, before)
        }
    }

    @Published private(set) var all: [SavedDesktop] = []
    /// To bring back what was removed by accident.
    @Published private(set) var removed: (desktop: SavedDesktop, index: Int, wasCurrent: Bool)?
    /// Part of the file could not be read: then nothing may be thrown away that it may need.
    private(set) var isDamaged = false
    private let file: URL
    private let store: Store
    private var checked = Date()
    /// The one that appeared by itself, and the one that someone chose before that.
    private var guest: UUID?, before: UUID?
    private var timer: Timer?
    private var observers: [Any] = []

    init(folder: URL = AppInfo.support, store: Store = .shared) {
        file = folder.appendingPathComponent("desktops.json")
        self.store = store
        guard let data = try? Data(contentsOf: file) else { return }
        let skipped = Document.skipped
        if let found = try? JSONDecoder().decode(Contents.self, from: data) { (all, checked, guest, before) = (found.desktops, found.checked ?? Date(), found.guest, found.before) } else { isDamaged = true }
        if Document.skipped > skipped { isDamaged = true }
        if isDamaged, Saver.keepCopy(of: file) { save() }
    }

    private lazy var saver = Saver(file, delay: 0.3, keepsPace: true) { [unowned self] in
        var contents = Contents()
        (contents.desktops, contents.checked, contents.guest, contents.before) = (all, checked, guest, before)
        return try JSONEncoder().encode(contents)
    } onProblem: { [weak self] in self?.store.message = L("Your widgets could not be saved: %@", $0.localizedDescription) }

    /// A moment before the store writes the one that is shown, so what it replaced is never lost.
    private func save() { saver.soon() }
    func saveNow() { saver.finish() }

    /// Everything that is on a desktop somewhere, also on one that is not shown now.
    var widgets: [Widget] { all.flatMap(\.widgets) + (removed?.desktop.widgets ?? []) }

    // MARK: The one that is shown

    var currentID: UUID? { store.document.desktop.flatMap { id in all.contains { $0.id == id } ? id : nil } }

    /// As it is now, also when it is the one that is shown and was changed.
    func content(of desktop: SavedDesktop) -> SavedDesktop {
        guard desktop.id == currentID else { return desktop }
        var new = desktop
        new.take(from: store.document)
        return new
    }

    func freeName(_ wish: String) -> String {
        let names = Set(all.map(\.name)), base = wish.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? L("My profile") : wish
        return names.contains(base) ? (2...).lazy.map { "\(base) \($0)" }.first { !names.contains($0) }! : base
    }

    /// Puts what is shown now in the list.
    func keepCurrent() {
        if let index = all.firstIndex(where: { $0.id == store.document.desktop }) { return all[index].take(from: store.document) }
        guard !store.document.widgets.isEmpty else { return }
        // An earlier step of one that is known already.
        if let same = all.first(where: { $0.widgets == store.document.widgets && $0.theme == store.document.theme }) { return store.belongs(to: same.id, unless: Set(all.map(\.id))) }
        var new = SavedDesktop(name: freeName(""))
        new.take(from: store.document)
        all.append(new)
        // Also in the earlier steps, so undo stays on this desktop.
        store.belongs(to: new.id, unless: Set(all.map(\.id)))
    }

    /// Keeps the desktop for the first time.
    func saveCurrent() {
        keepCurrent()
        save()
    }

    func show(_ id: UUID, byItself: Bool = false) {
        guard id != currentID, all.contains(where: { $0.id == id }) else { return }
        keepCurrent()
        put(id, byItself)
    }

    private func put(_ id: UUID, _ byItself: Bool) {
        guard let new = all.first(where: { $0.id == id }) else { return }
        let body: (inout Document) -> Void = { ($0.theme, $0.followsWallpaper, $0.letters, $0.widgets, $0.desktop) = (new.theme, new.followsWallpaper, new.letters, new.widgets, new.id) }
        // Nobody asked for this one, so there is no step to undo.
        if byItself { store.adapt(body); store.forgetHistory() } else { store.change { body(&$0); $0.showsWidgets = true } }
        checked = max(checked, Date())
        save()
        guard store === Store.shared else { return }
        let editor = Editor.shared
        editor.chooseNothing()
        editor.isEditing = false
        editor.followWallpaper()
    }

    // MARK: The list

    /// A new one that starts as what is shown now, or empty.
    func add(copy: Bool) {
        keepCurrent()
        var new = SavedDesktop(name: freeName(""))
        if copy {
            new.take(from: store.document)
            new.widgets = zip(new.widgets, new.widgets.copiedTogether()).map { old, copy in
                if store === Store.shared { for (a, b) in zip(old.elements, copy.elements) { Live.shared.copy(a.id, to: b.id) } }
                return copy
            }
        } else { (new.theme, new.followsWallpaper, new.letters) = (store.document.theme, store.document.followsWallpaper, store.document.letters) }
        all.append(new)
        show(new.id)
    }

    func add(_ desktop: SavedDesktop) {
        var new = desktop
        new.name = freeName(new.name)
        all.append(new)
        save()
    }

    func rename(_ id: UUID, _ name: String) { change(id) { $0.name = name.short(60) } }

    func setStart(_ id: UUID, _ minutes: Int?) {
        // Counts from now: a time that already passed today does nothing before tomorrow.
        checked = Date()
        change(id) { $0.starts = minutes; if minutes == nil { ($0.ends, $0.endDay) = (nil, nil) } }
        plan()
    }

    /// Until this time, or until another one appears.
    func setEnd(_ id: UUID, _ minutes: Int?, day: Int? = nil) {
        checked = Date()
        change(id) { ($0.ends, $0.endDay) = (minutes, minutes == nil ? nil : day) }
        plan()
    }

    /// Switches one day on or off. The last one stays: a time without days would never come.
    func toggleDay(_ day: Int, _ id: UUID) {
        guard let desktop = all.first(where: { $0.id == id }) else { return }
        let new = (desktop.days.isEmpty ? Set(1...7) : desktop.days).symmetricDifference([day])
        guard !new.isEmpty else { return NSSound.beep() }
        checked = Date()
        change(id) { $0.days = SavedDesktop.tidy(new) }
        plan()
    }

    private func change(_ id: UUID, _ body: (inout SavedDesktop) -> Void) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        body(&all[index])
        save()
    }

    /// When it is the one that is shown, the one next to it takes its place. The last one stays on the desktop, but is not in the list any more.
    func remove(_ id: UUID) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        let isCurrent = id == currentID
        removed = (content(of: all[index]), index, isCurrent)
        all.remove(at: index)
        if isCurrent, !all.isEmpty { put(all[min(index, all.count - 1)].id, false) }
        save()
        plan()
    }

    func bringBack() {
        guard let old = removed else { return }
        removed = nil
        all.insert(old.desktop, at: min(old.index, all.count))
        if old.wasCurrent { show(old.desktop.id) }
        save()
        plan()
    }

    func forgetRemoved() { removed = nil }

    // MARK: By itself

    func start() {
        let wakes = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.check() }
        let others = [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange].map { NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in self?.check() } }
        observers = [wakes] + others
        check()
    }

    /// Which one has to appear, when a time has passed since the last look.
    func due(_ now: Date) -> SavedDesktop? {
        let on = all.filter { $0.isOn(now) }.compactMap { desktop in desktop.moment(before: now).map { (desktop, $0) } }.max { $0.1 < $1.1 }
        if let on, on.1 > checked { return on.0 }
        // The one that is shown is over: back to the one whose time it still is, or else to what someone chose.
        guard let current = all.first(where: { $0.id == currentID }), let end = current.end(before: now), end > checked, end <= now else { return nil }
        return on?.0 ?? all.first { $0.id == before && $0.id != current.id }
    }

    func check(_ now: Date = Date(), isBusy: Bool? = nil) {
        // The clock was put back.
        if checked > now { checked = now }
        if let desktop = due(now) {
            // Not while someone is working on a widget.
            if isBusy ?? Self.isBusy { return wait(until: now.addingTimeInterval(20)) }
            checked = now
            if desktop.id == currentID { save() } else {
                keepCurrent()
                if let currentID, currentID != guest { before = currentID }
                guest = desktop.id == before ? nil : desktop.id
                show(desktop.id, byItself: true)
            }
        }
        plan(now)
    }

    private static var isBusy: Bool {
        Desktop.shared.isArranging || NSEvent.pressedMouseButtons != 0 || Desktop.shared.isWindowOpen && (Editor.shared.isEditing || Editor.shared.isPlanning || Editor.shared.front != nil)
    }

    private func plan(_ now: Date = Date()) {
        timer?.invalidate()
        timer = nil
        if let next = all.flatMap({ [$0.moment(after: now), $0.end(before: now).flatMap { $0 > now ? $0 : nil }] }).compactMap({ $0 }).min() { wait(until: next.addingTimeInterval(0.5)) }
    }

    private func wait(until date: Date) {
        timer?.invalidate()
        let new = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in self?.check() }
        new.tolerance = 1
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }
}

/// The days of the week in words, in the language and the order people are used to.
enum Weekdays {
    static var order: [Int] { (0..<7).map { ($0 + Calendar.current.firstWeekday - 1) % 7 + 1 } }
    private static func of(_ list: [String]?, _ day: Int) -> String { list.flatMap { $0.indices.contains(day - 1) ? $0[day - 1] : nil } ?? "" }
    static func letter(_ day: Int) -> String { of(Formats.formatter("LLLL").veryShortStandaloneWeekdaySymbols, day).uppercased() }
    static func name(_ day: Int) -> String { of(Formats.formatter("LLLL").standaloneWeekdaySymbols, day) }

    /// "ma–vr", or "ma, wo" when they are not next to each other.
    static func short(_ days: Set<Int>) -> String {
        let names = Formats.formatter("LLLL").shortStandaloneWeekdaySymbols, chosen = order.filter(days.contains)
        guard let first = chosen.first, let last = chosen.last else { return L("Every day") }
        let isRow = chosen.count > 2 && (order.firstIndex(of: last) ?? 0) - (order.firstIndex(of: first) ?? 0) == chosen.count - 1
        return isRow ? of(names, first) + "–" + of(names, last) : chosen.map { of(names, $0) }.joined(separator: ", ")
    }

    static func text(_ days: Set<Int>) -> String {
        switch days {
        case []: return L("Every day")
        case [2, 3, 4, 5, 6]: return L("Monday to Friday")
        case [1, 7]: return L("In the weekend")
        default: return order.filter(days.contains).map(name).joined(separator: ", ")
        }
    }
}

// MARK: - In the window

/// A desktop as a picture: the wallpaper with these widgets.
struct DesktopPicture: View {
    let widgets: [Widget]
    let screen: NSScreen?
    let theme: Theme
    let size: CGSize
    var stage = Stage.sample

    var body: some View {
        let area = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900), k = size.width / area.width
        ZStack(alignment: .topLeading) {
            WallpaperPicture(screen: screen?.key ?? "", theme: theme)
            if let screen { VeliekoClockView(screen: screen, k: k) }
            ForEach(widgets) { widget in
                let frame = Desktop.frame(of: widget)
                WidgetView(widget: widget, theme: theme, k: widget.scale * k, stage: stage, isPlaced: true).offset(x: (frame.minX - area.minX) * k, y: (area.maxY - frame.maxY) * k)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading).clipped()
    }
}

/// All desktops that were kept: one click shows another one.
struct DesktopsPage: View {
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor
    @ObservedObject private var desktops = Desktops.shared
    @ObservedObject private var wallpaper = Wallpaper.shared
    @Environment(\.style) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button { Sharing.choose() } label: { Label(L("Open a file…"), systemImage: "square.and.arrow.down") }.help(L("A profile or widget that someone shared with you"))
                if desktops.currentID == nil, !store.document.widgets.isEmpty {
                    Button { desktops.saveCurrent() } label: { Label(L("Keep as a profile"), systemImage: "plus") }.buttonStyle(.familyMain).explained(L("Saves your desktop as it is now, under a name"))
                } else {
                    Button { desktops.add(copy: false) } label: { Label(L("Empty profile"), systemImage: "plus") }.explained(L("Starts with an empty desktop, this one is kept"))
                    if !store.document.widgets.isEmpty { Button { desktops.add(copy: true) } label: { Label(L("Copy of this one"), systemImage: "plus.square.on.square") }.buttonStyle(.familyMain).explained(L("The same widgets again, so you can change them safely")) }
                }
            }
            .frame(height: 26)
            if desktops.all.isEmpty { empty } else { list }
            if let removed = desktops.removed {
                HStack(spacing: 10) {
                    Text(L("“%@” was removed.", removed.desktop.name)).foregroundColor(.quiet).lineLimit(1)
                    Button(L("Bring back")) { desktops.bringBack() }.buttonStyle(.link).explained(L("Puts the removed profile back"))
                }
                .font(.system(size: 12))
            }
        }
        .padding(.horizontal, 20).padding(.top, 6)
        .onDisappear { desktops.forgetRemoved() }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "rectangle.stack").font(.system(size: 30, weight: .light)).foregroundColor(style.accentColor)
            Text(L("A profile is a complete desktop with its own widgets, one for work and one for the weekend. Change between them with one click, or let it happen by itself, at the time and on the days you choose.")).foregroundColor(.quiet).multilineTextAlignment(.center).frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        GeometryReader { space in
            let shape = (editor.screen?.frame.width ?? 16) / max(1, editor.screen?.frame.height ?? 10), columns = max(2, Int((space.size.width + 16) / 316)), wide = (space.size.width - Double(columns - 1) * 16) / Double(columns)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(wide), spacing: 16, alignment: .top), count: columns), alignment: .leading, spacing: 16) {
                    ForEach(desktops.all) { DesktopCard(desktop: $0, content: desktops.content(of: $0), isCurrent: $0.id == desktops.currentID, screen: editor.screen, size: CGSize(width: wide, height: wide / shape)) }
                }
                .padding(.bottom, 8)
            }
        }
    }
}

private struct DesktopCard: View {
    let desktop: SavedDesktop
    let content: SavedDesktop
    let isCurrent: Bool
    let screen: NSScreen?
    let size: CGSize
    @Environment(\.style) private var style
    @Local private var isHovered = false
    @Local private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { Desktops.shared.show(desktop.id) } label: {
                DesktopPicture(widgets: Desktop.present(content.widgets).filter { NSScreen.with(key: $0.screen)?.key == screen?.key }, screen: screen, theme: content.theme, size: size, stage: .picture)
                    .clipShape(style.shape(0.75))
                    .overlay(style.shape(0.75).strokeBorder(isCurrent || isHovered ? style.accentColor : Color.primary.opacity(0.14), lineWidth: isCurrent || isHovered ? 3 : 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { isHovered = $0 }.help(isCurrent ? L("This one is on your desktop") : L("Use this desktop")).accessibilityLabel(desktop.name).accessibilityAddTraits(isCurrent ? .isSelected : [])
            HStack(spacing: 6) {
                if isCurrent { Image(systemName: "checkmark.circle.fill").foregroundColor(style.accentColor) }
                Text(desktop.name).font(.system(size: 13, weight: isCurrent ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 4)
                Button { isOpen = true } label: { Image(systemName: "ellipsis.circle").font(.system(size: 14)).frame(width: 24, height: 22).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help(L("Name, time and sharing")).accessibilityLabel(L("Name, time and sharing"))
                    .popover(isPresented: $isOpen, arrowEdge: .bottom) { DesktopOptions(desktop: desktop, content: content, isOpen: $isOpen).padding(16).frame(width: 290) }
            }
            if let starts = desktop.starts {
                let text = Self.span(desktop, starts)
                Label(text, systemImage: "clock").font(.system(size: 11)).foregroundColor(.quiet).lineLimit(1).help(text)
            }
        }
    }

    /// "vr 20:00 – zo 22:00"
    static func span(_ desktop: SavedDesktop, _ starts: Int) -> String {
        func moment(_ days: Set<Int>, _ minutes: Int) -> String { [days.isEmpty ? nil : Weekdays.short(days), time(minutes)].compactMap { $0 }.joined(separator: " ") }
        let start = moment(desktop.days, starts)
        return desktop.ends.map { start + " – " + moment(desktop.days.isEmpty ? [] : desktop.endDay.map { [$0] } ?? [], $0) } ?? start
    }

    static func time(_ minutes: Int) -> String {
        Formats.formatter("jmm", template: true).string(from: DesktopOptions.date(minutes))
    }
}

/// Its name, when it appears and goes away, and sharing.
struct DesktopOptions: View {
    let desktop: SavedDesktop
    let content: SavedDesktop
    @Binding var isOpen: Bool
    @Environment(\.style) private var style

    static func date(_ minutes: Int) -> Date { Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date() }

    private func clock(_ title: String, _ minutes: Int, _ set: @escaping (Int) -> Void) -> some View {
        DatePicker(title, selection: Binding(get: { Self.date(minutes) }, set: { new in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: new)
            set((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
        }), displayedComponents: .hourAndMinute).labelsHidden().fixedSize()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Row(L("Name")) { TextField(L("Name"), text: Binding(get: { desktop.name }, set: { Desktops.shared.rename(desktop.id, $0) })).textFieldStyle(.roundedBorder).frame(maxWidth: 170) }
            SwitchRow(L("Show by itself"), Binding(get: { desktop.starts != nil }, set: { Desktops.shared.setStart(desktop.id, $0 ? 9 * 60 : nil) }))
            if let starts = desktop.starts {
                Row(L("Starts at")) { clock(L("Starts at"), starts) { Desktops.shared.setStart(desktop.id, $0) } }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        ForEach(Weekdays.order, id: \.self) { day in
                            let isOn = desktop.appears(on: day)
                            Button { Desktops.shared.toggleDay(day, desktop.id) } label: {
                                Text(Weekdays.letter(day)).font(.system(size: 11, weight: .semibold)).foregroundColor(isOn ? Color(nsColor: NSColor(style.accentColor).luminance > 0.55 ? .black : .white) : .secondary)
                                    .frame(width: 29, height: 29).background(Circle().fill(isOn ? style.accentColor : Color.primary.opacity(0.09))).contentShape(Circle())
                            }
                            .buttonStyle(.plain).help(Weekdays.name(day)).accessibilityLabel(Weekdays.name(day)).accessibilityAddTraits(isOn ? .isSelected : [])
                        }
                    }
                    Text(Weekdays.text(desktop.days)).font(.system(size: 11)).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
                }
                SwitchRow(L("Has an end time"), Binding(get: { desktop.ends != nil }, set: { Desktops.shared.setEnd(desktop.id, $0 ? (starts + 8 * 60) % 1440 : nil) }))
                if let ends = desktop.ends {
                    if !desktop.days.isEmpty {
                        Row(L("Ends on")) {
                            Picker(L("Ends on"), selection: Binding(get: { desktop.endDay ?? 0 }, set: { Desktops.shared.setEnd(desktop.id, ends, day: $0 == 0 ? nil : $0) })) {
                                Text(L("The same day")).tag(0)
                                ForEach(Weekdays.order, id: \.self) { Text(Weekdays.name($0)).tag($0) }
                            }
                            .labelsHidden().fixedSize()
                        }
                    }
                    Row(L("Ends at")) { clock(L("Ends at"), ends) { Desktops.shared.setEnd(desktop.id, $0, day: desktop.endDay) } }
                    Note(L("After that, the profile from before comes back."))
                } else { Note(L("Stays until another profile appears, or until you choose one yourself.")) }
                if let other = Desktops.shared.all.first(where: { $0.id != desktop.id && $0.collides(with: desktop) }) {
                    Reason(L("“%@” appears at the same time. Choose another time or other days.", other.name))
                } else if desktop.ends == nil, Desktops.shared.all.filter({ $0.starts != nil }).count < 2 { Reason(L("Give another profile a time as well, or an end time to this one, to change back.")) }
            }
            Divider()
            HStack {
                Button { isOpen = false; DispatchQueue.main.async { Sharing.share(content) } } label: { Label(L("Share…"), systemImage: "square.and.arrow.up") }.explained(L("Makes a file of this profile that others can open"))
                Spacer()
                Button { isOpen = false; Desktops.shared.remove(desktop.id) } label: { Label(L("Remove"), systemImage: "trash") }.explained(L("Removes this profile, you can bring it back right after"))
            }
        }
    }
}
