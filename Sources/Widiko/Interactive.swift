import AppKit
import SwiftUI

/// What people do with their widgets on the desktop: notes, ticked habits, running timers, picked
/// colours. Kept apart from the design, so undoing a change of a widget never touches a note.
final class Live: ObservableObject {
    static let shared = Live()

    struct Session: Codable, Equatable {
        var isBreak = false
        /// Set while running.
        var ends: Date?
        /// Seconds that are left, while paused.
        var left: Double?
        /// What the element asked for when it was started.
        var sound: String?
        var goesOn: Double?
        var isFresh: Bool { ends == nil && left == nil }
    }

    /// The keys are the ids of the elements.
    struct Contents: Codable, Equatable {
        var notes: [String: String] = [:]
        var habits: [String: Set<String>] = [:]
        var timers: [String: Session] = [:]
        var palettes: [String: [String]] = [:]
        var files: [String: [ShelfItem]] = [:]
        var tasks: [String: [TaskItem]] = [:]

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            notes = c.value(.notes, notes); habits = c.value(.habits, habits)
            timers = c.value(.timers, timers); palettes = c.value(.palettes, palettes); files = c.value(.files, files)
            tasks = c.value(.tasks, [String: [Lenient<TaskItem>]]()).mapValues { Array($0.compactMap(\.value).prefix(TaskItem.most)) }
        }
    }

    /// The notes and the rest could not be read; a copy was kept.
    private(set) var isDamaged = false
    @Published private(set) var contents = Contents() { didSet { if contents != oldValue { saver.soon() } } }
    private let file: URL
    private lazy var saver = Saver(file) { [unowned self] in try JSONEncoder().encode(contents) } onProblem: { Store.shared.message = L("Your widgets could not be saved: %@", $0.localizedDescription) }
    private var alarm: Timer?
    private var sampler: NSColorSampler?

    init(folder: URL = AppInfo.support) {
        file = folder.appendingPathComponent("contents.json")
        guard let data = try? Data(contentsOf: file) else { return }
        if let found = try? JSONDecoder().decode(Contents.self, from: data) { contents = found } else {
            isDamaged = true
            if Saver.keepCopy(of: file) { saver.soon() }
        }
        setAlarm()
    }

    /// Forgets what belonged to widgets that were removed in an earlier session.
    func prune(keeping widgets: [Widget]) {
        let ids = Set(widgets.flatMap(\.elements).map(\.id.uuidString))
        var new = contents
        new.notes = new.notes.filter { ids.contains($0.key) }
        new.habits = new.habits.filter { ids.contains($0.key) }
        new.timers = new.timers.filter { ids.contains($0.key) }
        new.palettes = new.palettes.filter { ids.contains($0.key) }
        new.files = new.files.filter { ids.contains($0.key) }
        new.tasks = new.tasks.filter { ids.contains($0.key) }
        contents = new
        setAlarm()
    }

    func saveNow() { saver.finish() }

    /// A copy of a widget starts with the same note, days and colours. A running timer stays with the original.
    func copy(_ old: UUID, to new: UUID) {
        let (old, new) = (old.uuidString, new.uuidString)
        if let note = contents.notes[old] { contents.notes[new] = note }
        if let days = contents.habits[old] { contents.habits[new] = days }
        if let colours = contents.palettes[old] { contents.palettes[new] = colours }
        if let files = contents.files[old] { contents.files[new] = files }
        if let tasks = contents.tasks[old] { contents.tasks[new] = tasks }
    }

    func changeTasks(_ id: UUID, _ body: (inout [TaskItem]) -> Void) {
        var all = tasks(id)
        body(&all)
        contents.tasks[id.uuidString] = all.isEmpty ? nil : all
    }

    /// Tests wait by themselves.
    var later: (@escaping () -> Void) -> Void = { DispatchQueue.main.asyncAfter(deadline: .now() + Agenda.patience, execute: $0) }

    func setFiles(_ files: [ShelfItem], _ id: UUID) { contents.files[id.uuidString] = files }

    func isSame(_ a: UUID, _ b: UUID) -> Bool {
        note(a) == note(b) && days(a) == days(b) && contents.palettes[a.uuidString] == contents.palettes[b.uuidString] && files(a) == files(b) && tasks(a) == tasks(b) && session(a) == session(b)
    }

    // MARK: Notes

    func note(_ id: UUID) -> String { contents.notes[id.uuidString] ?? "" }
    func write(_ text: String, _ id: UUID) { contents.notes[id.uuidString] = text }

    // MARK: Habits

    private static let dayNames: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func day(_ date: Date, _ back: Int = 0) -> String {
        dayNames.string(from: Calendar.current.date(byAdding: .day, value: -back, to: date) ?? date)
    }

    /// Someone who ticks something off after midnight means the evening before: a new day begins at four.
    static func habitDay(_ now: Date, _ calendar: Calendar = .current) -> Date {
        // Not four hours back: when the clocks change, that is another hour.
        calendar.component(.hour, from: now) < 4 ? calendar.date(byAdding: .day, value: -1, to: now) ?? now : now
    }

    func days(_ id: UUID) -> Set<String> { contents.habits[id.uuidString] ?? [] }
    func toggle(_ day: String, _ id: UUID) { contents.habits[id.uuidString] = days(id).symmetricDifference([day]) }

    /// Days in a row. Today does not break it, because today is not over yet.
    static func streak(_ days: Set<String>, now: Date) -> Int {
        var count = 0, back = days.contains(day(now)) ? 0 : 1
        while days.contains(day(now, back)) { (count, back) = (count + 1, back + 1) }
        return count
    }

    // MARK: Timer

    func session(_ id: UUID) -> Session { contents.timers[id.uuidString] ?? Session() }

    static func length(_ session: Session, _ element: Element) -> Double { (session.isBreak ? element.breakMinutes : element.minutes) * 60 }

    static func left(_ session: Session, _ element: Element, now: Date) -> Double {
        // No timer is longer than ten hours: more than that comes from a damaged file, or from a clock that was wrong.
        min(max(0, session.ends?.timeIntervalSince(now) ?? session.left ?? length(session, element)), 36_000)
    }

    func startOrPause(_ element: Element, now: Date = Date()) {
        var session = session(element.id)
        let left = Self.left(session, element, now: now)
        if session.ends == nil { (session.ends, session.left) = (now.addingTimeInterval(left), nil) } else { (session.ends, session.left) = (nil, left) }
        session.sound = element.sound
        session.goesOn = element.goesOn ? (session.isBreak ? element.minutes : element.breakMinutes) * 60 : nil
        contents.timers[element.id.uuidString] = session
        setAlarm()
    }

    func reset(_ id: UUID) {
        contents.timers[id.uuidString] = nil
        setAlarm()
    }

    /// Work is followed by a break, and the other way around; the next one waits for a click.
    func finish(now: Date = Date()) {
        var sound: String?
        for (id, session) in contents.timers {
            guard let ends = session.ends, ends <= now else { continue }
            // Not for one that ended while the Mac was asleep or switched off.
            let isLate = now.timeIntervalSince(ends) >= 60
            var next = Session(isBreak: !session.isBreak)
            if let seconds = session.goesOn, !isLate, let element = Store.shared.document.widgets.lazy.flatMap(\.elements).first(where: { $0.id.uuidString == id }) {
                (next.ends, next.sound) = (now.addingTimeInterval(seconds), session.sound)
                next.goesOn = (next.isBreak ? element.minutes : element.breakMinutes) * 60
            }
            contents.timers[id] = next
            if !isLate { sound = session.sound ?? "Glass" }
        }
        if let sound, !sound.isEmpty { NSSound(named: sound)?.play() }
        setAlarm()
    }

    private func setAlarm() {
        alarm?.invalidate()
        alarm = nil
        guard let next = contents.timers.values.compactMap(\.ends).min() else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in self?.finish() }
        RunLoop.main.add(timer, forMode: .common)
        alarm = timer
    }

    // MARK: Colours

    func palette(_ id: UUID) -> [String] { contents.palettes[id.uuidString] ?? [] }

    func add(_ hex: String, _ id: UUID) {
        contents.palettes[id.uuidString] = Array(([hex] + palette(id).filter { $0 != hex }).prefix(60))
    }

    func removeColour(_ hex: String, _ id: UUID) { contents.palettes[id.uuidString] = palette(id).filter { $0 != hex } }

    /// The magnifying glass of macOS; it needs no permission.
    func pick(_ id: UUID, _ done: @escaping (String) -> Void) {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] colour in
            self?.sampler = nil
            guard let hex = colour?.hex else { return }
            self?.add(hex, id)
            done(hex)
        }
    }
}

extension CodeStyle {
    func code(_ hex: String) -> String {
        guard let c = NSColor(hex: hex).usingColorSpace(.sRGB) else { return hex }
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        switch self {
        case .hex: return String(hex.prefix(7))
        case .rgb: return "rgb(\(Int((r * 255).rounded())), \(Int((g * 255).rounded())), \(Int((b * 255).rounded())))"
        case .hsl:
            let high = max(r, g, b), low = min(r, g, b), light = (high + low) / 2, range = high - low
            var hue = 0.0, saturation = 0.0
            if range > 0 {
                saturation = range / (1 - abs(2 * light - 1))
                hue = high == r ? ((g - b) / range).truncatingRemainder(dividingBy: 6) : high == g ? (b - r) / range + 2 : (r - g) / range + 4
                if hue < 0 { hue += 6 }
            }
            return "hsl(\(Int((hue * 60).rounded()) % 360), \(Int((saturation * 100).rounded()))%, \(Int((light * 100).rounded()))%)"
        }
    }
}

// MARK: - Buttons

extension Click {
    /// A web address as people type it. Nothing but web pages: a widget may come from someone else.
    var website: URL? {
        let text = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let url = URL(string: text.contains("://") ? text : "https://" + text),
              ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false else { return nil }
        return url
    }

    var path: String { (target as NSString).expandingTildeInPath }

    func perform() {
        var opened = false
        switch action {
        case .matching: break
        case .app, .file:
            opened = !target.isEmpty && FileManager.default.fileExists(atPath: path) && NSWorkspace.shared.open(URL(fileURLWithPath: path))
        case .website:
            opened = website.map { NSWorkspace.shared.open($0) } ?? false
        case .shortcut:
            var parts = URLComponents(string: "shortcuts://run-shortcut")
            parts?.queryItems = [URLQueryItem(name: "name", value: target)]
            if !target.isEmpty, let url = parts?.url { opened = NSWorkspace.shared.open(url) }
        }
        if !opened { NSSound.beep() }
    }
}

extension Element {
    var click: Click { Click(action, target) }

    static func chooseTarget(_ action: ButtonAction) -> String? {
        let panel = NSOpenPanel()
        if action == .app {
            panel.allowedContentTypes = [.application]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
        } else { panel.canChooseDirectories = true }
        guard panel.runModal() == .OK, let path = panel.url?.path else { return nil }
        return (path as NSString).abbreviatingWithTildeInPath
    }

    static func name(ofTarget path: String) -> String {
        let name = FileManager.default.displayName(atPath: (path as NSString).expandingTildeInPath)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}

struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).scaleEffect(configuration.isPressed ? 0.93 : 1).opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// Draws a widget part that can be clicked. `live` is only true on the desktop itself.
struct InteractiveView: View {
    let element: Element
    let color: Color, color2: Color, color3: Color?
    let k: Double
    let stage: Stage
    private var live: Bool { stage == .desktop }
    private var sample: Bool { stage == .sample }

    var body: some View {
        switch element.kind {
        case .button: ActionButton(element: element, color: color, color2: color2, k: k).allowsHitTesting(live)
        case .note: NoteView(live: .shared, element: element, color: color, k: k, edits: live, sample: sample)
        case .timer: TimerView(live: .shared, element: element, color: color, color2: color2, empty: color3 ?? color2, k: k, sample: sample).allowsHitTesting(live)
        case .habit: HabitView(live: .shared, element: element, color: color, color2: color2, empty: color3?.opacity(0.35) ?? color.opacity(0.16), k: k, sample: sample).allowsHitTesting(live)
        case .todo: TasksView(live: .shared, element: element, color: color, color2: color2, k: k, stage: stage).allowsHitTesting(live)
        case .wheel: WheelView(element: element, color: color, color2: color2, color3: color3, k: k).allowsHitTesting(live)
        case .palette: PaletteView(live: .shared, element: element, color: color, color2: color2, k: k, sample: sample).allowsHitTesting(live)
        case .music: MusicView(music: .shared, element: element, color: color, color2: color2, soft: color3 ?? color.opacity(element.coverFills ? 0.85 : 0.65), k: k, stage: stage).allowsHitTesting(live)
        case .files: ShelfView(live: .shared, element: element, color: color, color2: color2, k: k, stage: stage).allowsHitTesting(live)
        case .clipboard: ClipboardView(clipboard: .shared, element: element, color: color, color2: color2, soft: color3 ?? color.opacity(0.65), k: k, sample: sample).allowsHitTesting(live)
        case .pet: PetView(element: element, color: color, color2: color2, k: k, sample: sample).allowsHitTesting(live)
        case .folder: FolderView(store: .shared, bundles: .shared, element: element, color: color, color2: color2, k: k, stage: stage).allowsHitTesting(live)
        case .game: GameView(element: element, color: color, color2: color2, soft: color3 ?? color.opacity(0.65), k: k, sample: sample).allowsHitTesting(live)
        default: EmptyView()
        }
    }
}

private struct ActionButton: View {
    let element: Element
    let color: Color, color2: Color
    let k: Double

    var body: some View {
        Button { element.click.perform() } label: {
            let layout = element.labelBeside ? AnyLayout(HStackLayout(spacing: 8 * k)) : AnyLayout(VStackLayout(spacing: 4 * k))
            layout {
                GeometryReader { space in
                    icon.frame(width: space.size.width * element.iconSize, height: space.size.height * element.iconSize).position(x: space.size.width / 2, y: space.size.height / 2)
                }
                .frame(maxWidth: element.labelBeside && !element.text.isEmpty ? element.height * k : .infinity, maxHeight: .infinity)
                if !element.text.isEmpty {
                    Text(element.uppercase ? element.text.uppercased() : element.text).font(Fonts.font(element, k)).foregroundColor(color).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: element.labelBeside ? .infinity : nil, alignment: .leading)
                }
            }
        }
        .buttonStyle(Pressed()).accessibilityLabel(element.text.isEmpty ? Element.name(ofTarget: element.target) : element.text)
    }

    @ViewBuilder private var icon: some View {
        if element.showsOwnIcon, !element.target.isEmpty, FileManager.default.fileExists(atPath: element.click.path) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: element.click.path)).resizable().interpolation(.high).scaledToFit()
        } else {
            Image(systemName: element.symbol).resizable().scaledToFit().padding(4 * k).foregroundColor(color2)
        }
    }
}

private struct NoteView: View {
    @ObservedObject var live: Live
    let element: Element
    let color: Color
    let k: Double
    let edits: Bool, sample: Bool

    var body: some View {
        let text = sample ? "" : live.note(element.id)
        ZStack(alignment: .topLeading) {
            if text.isEmpty { Text(L("Write something here")).opacity(0.5).padding(.horizontal, 5).allowsHitTesting(false) }
            if edits {
                TextEditor(text: Binding(get: { live.note(element.id) }, set: { live.write($0, element.id) }))
                    .scrollContentBackground(.hidden).scrollIndicators(.never).accessibilityLabel(L("Note"))
            } else { Text(text).padding(.horizontal, 5) }
        }
        .font(Fonts.font(element, k)).foregroundColor(color).multilineTextAlignment(element.align.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
    }
}

private struct TimerView: View {
    @ObservedObject var live: Live
    let element: Element
    let color: Color, color2: Color, empty: Color
    let k: Double
    let sample: Bool

    var body: some View {
        let session = sample ? Live.Session(left: element.minutes * 60 * 0.7) : live.session(element.id)
        if let ends = session.ends {
            // Changes at whole seconds before the end.
            EverySecond(from: ends.addingTimeInterval(-86400)) { ring(session, now: $0) }
        } else { ring(session, now: Date()) }
    }

    private func name(_ session: Live.Session) -> String {
        if session.isBreak { return element.breakName.isEmpty ? L("Break") : element.breakName }
        return element.focusName.isEmpty ? L("Focus") : element.focusName
    }

    private func ring(_ session: Live.Session, now: Date) -> some View {
        let left = Live.left(session, element, now: now), length = max(1, Live.length(session, element)), seconds = Int(left.rounded(.up)), line = element.lineWidth * k
        return ZStack {
            Circle().stroke(empty.opacity(element.trackOpacity), lineWidth: line)
            Circle().trim(from: 0, to: min(1, left / length)).stroke(color2, style: StrokeStyle(lineWidth: line, lineCap: element.roundEnds ? .round : .butt)).rotationEffect(.degrees(-90))
            Button { live.startOrPause(element) } label: {
                VStack(spacing: 2 * k) {
                    if element.showsTitle { Text(name(session)).font(Fonts.font(element, k, size: element.fontSize * 0.42)).opacity(0.7) }
                    Text(String(format: "%d:%02d", seconds / 60, seconds % 60)).font(Fonts.font(element, k)).monospacedDigit()
                    if element.showsIcon { Image(systemName: session.ends == nil ? "play.fill" : "pause.fill").font(.system(size: element.fontSize * 0.42 * k)).foregroundColor(color2) }
                }
                .foregroundColor(color).lineLimit(1).minimumScaleFactor(0.4).padding(line * 1.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(Pressed()).accessibilityLabel(session.ends == nil ? L("Start") : L("Pause"))
        }
        .padding(line / 2)
        .overlay(alignment: .bottomTrailing) {
            if !session.isFresh || session.isBreak {
                Button { live.reset(element.id) } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: element.fontSize * 0.4 * k, weight: .semibold)).foregroundColor(color.opacity(0.7)).padding(3 * k)
                }
                .buttonStyle(Pressed()).accessibilityLabel(L("Start again"))
            }
        }
    }
}

private struct HabitView: View {
    @ObservedObject var live: Live
    let element: Element
    let color: Color, color2: Color, empty: Color
    let k: Double
    let sample: Bool

    var body: some View {
        TimelineView(.everyMinute) { time in
            // Never an older moment, such as when the Mac just woke up.
            let now = Live.habitDay(sample ? time.date : max(time.date, Date()))
            let days = sample ? Set((0..<7).filter { ($0 + element.text.count) % 5 != 3 || $0 == 0 }.map { Live.day(now, $0) }) : live.days(element.id)
            let done = days.contains(Live.day(now)), streak = Live.streak(days, now: now), size = element.fontSize * k
            HStack(spacing: size * 0.5) {
                Button { live.toggle(Live.day(now), element.id) } label: {
                    Image(systemName: element.tickSymbol(done)).font(.system(size: size * 1.35)).foregroundColor(done ? color2 : color.opacity(0.5))
                }
                .buttonStyle(Pressed()).accessibilityLabel(element.text).accessibilityAddTraits(done ? .isSelected : [])
                Text(element.uppercase ? element.text.uppercased() : element.text).font(Fonts.font(element, k)).foregroundColor(color).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                if element.showsDays {
                    HStack(spacing: size * 0.22) {
                        ForEach((0..<7).reversed(), id: \.self) { back in
                            Circle().fill(days.contains(Live.day(now, back)) ? color2 : empty).frame(width: size * 0.55, height: size * 0.55)
                        }
                    }
                }
                if element.showsStreak { Text("\(streak)").font(Fonts.font(element, k, bolder: true)).monospacedDigit().foregroundColor(streak > 0 ? color2 : color.opacity(0.4))
                    .frame(minWidth: size * 1.1, alignment: .trailing).accessibilityLabel(L("%lld days in a row", streak)) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

enum Wheel {
    static func options(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Several turns further than `old`, ending with this option below the pointer. `spot` is where in the slice, 0 to 1.
    static func angle(_ index: Int, of count: Int, after old: Double, spot: Double = 0.5) -> Double {
        let wish = 360 - (Double(index) + spot) * 360 / Double(count)
        return (old / 360).rounded(.down) * 360 + 5 * 360 + wish
    }

    static func index(at angle: Double, of count: Int) -> Int {
        let place = (360 - angle.truncatingRemainder(dividingBy: 360)).truncatingRemainder(dividingBy: 360)
        return min(count - 1, Int(place / 360 * Double(count)))
    }
}

private struct WheelView: View {
    let element: Element
    let color: Color, color2: Color, color3: Color?
    let k: Double
    @Local private var angle = 0.0
    @Local private var result: String?
    @Local private var isTurning = false

    var body: some View {
        let options = Wheel.options(element.text)
        GeometryReader { space in
            let side = min(space.size.width, space.size.height)
            ZStack {
                Button { spin(options) } label: { wheel(options).frame(width: side * 0.94, height: side * 0.94).rotationEffect(.degrees(angle)).contentShape(Circle()) }
                    .buttonStyle(.plain).accessibilityLabel(L("Turn the wheel"))
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: side * 0.1)).foregroundColor(color).shadow(radius: 2 * k)
                    .position(x: space.size.width / 2, y: space.size.height / 2 - side * 0.46).allowsHitTesting(false)
                if let result {
                    Text(result).font(Fonts.font(element, k, size: element.fontSize * 1.4, bolder: true)).foregroundColor(.white).lineLimit(2).minimumScaleFactor(0.5).multilineTextAlignment(.center)
                        .padding(.horizontal, 14 * k).padding(.vertical, 7 * k).background(RoundedRectangle(cornerRadius: 14 * k).fill(Color.black.opacity(0.8)))
                        .frame(maxWidth: side * 0.9).allowsHitTesting(false)
                }
            }
            .frame(width: space.size.width, height: space.size.height)
        }
    }

    private func wheel(_ options: [String]) -> some View {
        Canvas { context, size in
            let radius = size.width / 2, center = CGPoint(x: radius, y: radius)
            guard !options.isEmpty else { return context.fill(Path(ellipseIn: CGRect(origin: .zero, size: size)), with: .color(color2.opacity(0.3))) }
            let slice = 2 * Double.pi / Double(options.count)
            for (index, option) in options.enumerated() {
                let start = Double(index) * slice - .pi / 2
                var path = Path()
                path.move(to: center)
                path.addArc(center: center, radius: radius, startAngle: .radians(start), endAngle: .radians(start + slice), clockwise: false)
                // The last one never gets the colour of the first one next to it.
                let shade = options.count % 2 == 1 && index == options.count - 1 ? 0.55 : index % 2 == 0 ? 0.9 : 0.3
                if let color3 {
                    context.fill(path, with: .color(index % 2 == 1 ? color3 : color2.opacity(options.count % 2 == 1 && index == options.count - 1 ? 0.6 : 1)))
                } else { context.fill(path, with: .color(color2.opacity(shade))) }
                context.stroke(path, with: .color(.black.opacity(0.18)), lineWidth: max(1, radius * 0.008))
                var turned = context
                turned.translateBy(x: center.x, y: center.y)
                turned.rotate(by: .radians(start + slice / 2))
                // White on a white part: then black, and the other way around.
                let part = index % 2 == 1 ? color3 : color2, isLost = part.map { Widget.contrast(NSColor($0), NSColor(color)) < 1.6 } ?? false
                let text = turned.resolve(Text(option).font(Fonts.font(element, k)).foregroundColor(isLost ? NSColor(color).luminance > 0.5 ? .black : .white : color))
                let wide = text.measure(in: CGSize(width: 10_000, height: 1000)), room = radius * 0.68
                turned.translateBy(x: radius * 0.92, y: 0)
                let fit = min(1, room / max(1, wide.width))
                turned.scaleBy(x: fit, y: fit)
                turned.draw(text, at: .zero, anchor: .trailing)
            }
            context.fill(Path(ellipseIn: CGRect(x: center.x - radius * 0.1, y: center.y - radius * 0.1, width: radius * 0.2, height: radius * 0.2)), with: .color(color))
        }
    }

    private func spin(_ options: [String]) {
        guard !options.isEmpty, !isTurning else { return }
        let index = Int.random(in: 0..<options.count)
        (result, isTurning) = (nil, true)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? nil : .timingCurve(0.12, 0.7, 0.15, 1, duration: 3.2)) { angle = Wheel.angle(index, of: options.count, after: angle, spot: .random(in: 0.15...0.85)) }
        DispatchQueue.main.asyncAfter(deadline: .now() + (still ? 0 : 3.3)) { (result, isTurning) = (options[index], false) }
    }
}

private struct PaletteView: View {
    @ObservedObject var live: Live
    let element: Element
    let color: Color, color2: Color
    let k: Double
    let sample: Bool
    @Local private var chosen: String?
    @Local private var isCopied = false

    var body: some View {
        let all = sample ? ["#EF476FFF", "#F78C6BFF", "#FFD166FF", "#83D483FF", "#06D6A0FF", "#0CB0A9FF", "#118AB2FF", "#5B6FD6FF", "#8E7DBEFF", "#C77DBAFF", "#F2A7B8FF", "#F4E3C1FF", "#B08968FF", "#7F8C8DFF"] : live.palette(element.id)
        let size = element.fontSize * k, latest = chosen.flatMap { all.contains($0) ? $0 : nil } ?? all.first
        VStack(alignment: .leading, spacing: size * 0.6) {
            HStack(spacing: size * 0.6) {
                Button { live.pick(element.id) { copy($0) } } label: {
                    Image(systemName: "eyedropper").font(.system(size: size, weight: .semibold)).foregroundColor(Color(nsColor: NSColor(color2).luminance > 0.55 ? .black : .white))
                        .frame(width: size * 2, height: size * 2).background(Circle().fill(color2))
                }
                .buttonStyle(Pressed()).accessibilityLabel(L("Pick a colour"))
                Text(isCopied ? L("Copied") : latest.map(element.code.code) ?? L("Pick a colour")).font(Fonts.font(element, k)).foregroundColor(color).lineLimit(1).minimumScaleFactor(0.5)
            }
            GeometryReader { space in
                let box = size * 2 * element.swatchSize, round = element.ellipse ? 0.5 : 0.28, gap = size * 0.45
                let columns = max(1, Int((space.size.width + gap) / (box + gap))), rows = max(1, Int((space.size.height + gap) / (box + gap)))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(box), spacing: gap), count: columns), alignment: .leading, spacing: gap) {
                    ForEach(Array(all.prefix(columns * rows)), id: \.self) { hex in
                        Button { copy(hex) } label: {
                            RoundedRectangle(cornerRadius: box * round, style: .continuous).fill(Color(hex: hex))
                                .overlay(RoundedRectangle(cornerRadius: box * round, style: .continuous).strokeBorder(color.opacity(0.25), lineWidth: 1)).frame(width: box, height: box)
                        }
                        .buttonStyle(Pressed()).accessibilityLabel(element.code.code(hex))
                        .contextMenu {
                            ForEach(CodeStyle.allCases, id: \.self) { style in Button(L("Copy %@", style.code(hex))) { copy(hex, style) } }
                            Divider()
                            Button(L("Remove")) { live.removeColour(hex, element.id) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func copy(_ hex: String, _ style: CodeStyle? = nil) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString((style ?? element.code).code(hex), forType: .string)
        (chosen, isCopied) = (hex, true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { isCopied = false }
    }
}

// MARK: - Moving colours

/// Core Animation moves the colours, so Widiko itself has nothing to do while they move.
struct MovingGradient: NSViewRepresentable {
    let colours: [Color]
    let seconds: Double
    let radius: Double
    let ellipse: Bool

    final class GradientView: NSView {
        private let gradient = CAGradientLayer(), shape = CAShapeLayer()
        private var state: ([NSColor], Double)?
        var radius = 0.0, ellipse = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.addSublayer(gradient)
            gradient.mask = shape
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gradient.frame = bounds
            shape.frame = bounds
            let r = min(radius, bounds.width / 2, bounds.height / 2)
            shape.path = ellipse ? CGPath(ellipseIn: bounds, transform: nil) : Path(roundedRect: bounds, cornerRadius: r, style: .continuous).cgPath
            CATransaction.commit()
        }

        func show(_ colours: [NSColor], _ seconds: Double) {
            if let state, state.0 == colours, state.1 == seconds { return }
            state = (colours, seconds)
            gradient.removeAllAnimations()
            let (a, b) = (colours[0], colours[1]), middle = a.blended(withFraction: 0.5, of: b) ?? a
            gradient.colors = [a, middle, b].map(\.cgColor)
            gradient.startPoint = CGPoint(x: 0, y: 1)
            gradient.endPoint = CGPoint(x: 1, y: 0)
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            func move(_ key: String, _ values: [Any], _ time: Double) {
                let animation = CAKeyframeAnimation(keyPath: key)
                animation.values = values
                animation.duration = max(1, time)
                animation.calculationMode = .linear
                animation.repeatCount = .infinity
                animation.isRemovedOnCompletion = false
                // Slow colours look just as good with few pictures per second.
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 5, maximum: 10, preferred: 10)
                gradient.add(animation, forKey: key)
            }
            move("colors", [[a, middle, b], [b, a, middle], [middle, b, a], [a, middle, b]].map { $0.map(\.cgColor) }, seconds)
            let corners = [CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 1)]
            move("startPoint", corners.map { NSValue(point: $0) }, seconds * 1.7)
            move("endPoint", corners.map { NSValue(point: CGPoint(x: 1 - $0.x, y: 1 - $0.y)) }, seconds * 1.7)
        }
    }

    func makeNSView(context: Context) -> GradientView { GradientView() }

    func updateNSView(_ view: GradientView, context: Context) {
        (view.radius, view.ellipse) = (radius, ellipse)
        view.needsLayout = true
        view.show(colours.map { NSColor($0).usingColorSpace(.sRGB) ?? .black }, seconds)
    }
}
