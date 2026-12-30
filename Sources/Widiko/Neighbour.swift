import AppKit
import Combine
import SwiftUI

/// Keeps an eye on Velieko, so both apps fit together: its wallpaper and its clock. Widiko only reads Velieko's
/// settings; when something has to change there, it asks Velieko to do that itself.
final class Neighbour: ObservableObject {
    static let shared = Neighbour()

    @Published private(set) var isRunning = false
    @Published private(set) var clock = VeliekoClock()
    /// The screens Velieko has a wallpaper on.
    @Published private(set) var screens: Set<String> = []
    private var watcher: DispatchSourceFileSystemObject?, cutouts: (folder: URL, watcher: DispatchSourceFileSystemObject)?
    private var pending: DispatchWorkItem?
    private var subscriptions = Set<AnyCancellable>()

    /// Velieko lets its clock be changed from here. Older versions do not answer.
    @Published private(set) var canEdit = false
    private static let ask = Notification.Name("io.github.catelixs.velieko.clock.ask"), ready = Notification.Name("io.github.catelixs.velieko.clock.ready"), change = Notification.Name("io.github.catelixs.velieko.clock.change")
    /// Tests talk to a Velieko of their own, never to the one that is really in use.
    private static let partner = Hook.value("WIDIKO_PARTNER")
    private static let isAlone = Hook.value("WIDIKO_HOME") != nil && partner == nil

    /// The clock as Velieko has it.
    private var sent = VeliekoClock()
    private var undoStack: [VeliekoClock] = [], redoStack: [VeliekoClock] = []
    private var lastGroup: String?, lastChange = Date.distantPast
    private var nextMessage: DispatchWorkItem?, lastMessage: DispatchWorkItem?

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.publisher(for: name).filter { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Velieko.bundleID }
                .sink { [weak self] _ in self?.changed(after: 1); DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.askAgain() } }.store(in: &subscriptions)
        }
        // macOS does not tell when its own wallpaper changes; these are good moments to look.
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification] {
            workspace.publisher(for: name).sink { [weak self] _ in self?.changed(after: 1) }.store(in: &subscriptions)
        }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in self?.changed(after: 1) }.store(in: &subscriptions)
        Store.shared.$document.debounce(for: .seconds(1), scheduler: DispatchQueue.main).sink { [weak self] in self?.tell($0) }.store(in: &subscriptions)
        Desktop.shared.$guests.dropFirst().debounce(for: .seconds(1), scheduler: DispatchQueue.main).sink { [weak self] _ in self?.tell(Store.shared.document) }.store(in: &subscriptions)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(veliekoIsReady), name: Self.ready, object: Self.partner, suspensionBehavior: .deliverImmediately)
        refresh()
        post(Self.ask)
    }

    @objc private func veliekoIsReady() {
        if !canEdit { canEdit = true }
        if isRestarting { isRestarting = false }
        changed(after: 0.3)
    }

    /// Whether this Velieko can change its clock from here; asked again when the window opens.
    func askAgain() { post(Self.ask) }

    private func post(_ name: Notification.Name, _ info: [String: String]? = nil) {
        guard !Self.isAlone else { return }
        DistributedNotificationCenter.default().postNotificationName(name, object: Self.partner, userInfo: info, deliverImmediately: true)
    }

    private func changed(after seconds: Double) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func refresh() {
        watch()
        let velieko = Velieko.current
        if let velieko { VeliekoClock.language = (velieko.language == "nl" || velieko.language == "en" ? velieko.language! : Locale.preferredLanguages.first ?? "en").hasPrefix("nl") ? "nl" : "en" }
        if velieko != nil { watchCutouts() }
        let running = velieko != nil, shown = Set(NSScreen.screens.map(\.key).filter { velieko?.source(for: $0, resources: AppInfo.support) != nil })
        let new = velieko?.clock ?? VeliekoClock()
        if running != isRunning { isRunning = running }
        if !running, canEdit { canEdit = false }
        if !running, !isRestarting, Editor.shared.isClock { Editor.shared.isClock = false }
        if shown != screens { screens = shown }
        // What is being changed here is newer than the file.
        if isBusy { changed(after: 1) } else {
            sent = new
            if new != clock { clock = new }
        }
        // Without the window there is only something to do when the colours follow.
        if Wallpaper.shared.isOpen || Store.shared.document.followsWallpaper || Store.shared.document.widgets.contains(where: { $0.isBehind && $0.visible }) { Wallpaper.shared.refresh() }
    }

    /// Velieko replaces its file with every change, so the folder is what to look at.
    private func watch() {
        guard watcher == nil else { return }
        let descriptor = open(Velieko.file.deletingLastPathComponent().path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            if source?.data.isDisjoint(with: [.delete, .rename]) == false {
                source?.cancel()
                self?.watcher = nil
            }
            self?.changed(after: 0.5)
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
    }

    /// Velieko finds out what is in front when it needs it, often later than Widiko does. macOS may take the folder away,
    /// so until it is there the one above it is watched.
    private func watchCutouts() {
        guard let wish = Cutouts.folder else { return }
        var folder = wish
        for _ in 0..<2 where !FileManager.default.fileExists(atPath: folder.path) { folder.deleteLastPathComponent() }
        guard cutouts?.folder != folder else { return }
        cutouts?.watcher.cancel()
        cutouts = nil
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            guard let self else { return }
            if source?.data.isDisjoint(with: [.delete, .rename]) == false {
                source?.cancel()
                self.cutouts = nil
                return self.changed(after: 0.5)
            }
            // Other things in the folders above say nothing.
            if folder == wish || FileManager.default.fileExists(atPath: folder == wish.deletingLastPathComponent() ? wish.path : wish.deletingLastPathComponent().path) { self.changed(after: 0.5) }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        cutouts = (folder, source)
    }

    // MARK: Its clock

    /// Where Velieko's clock is on a screen, in the coordinates of the desktop.
    func clockAreas(on screen: NSScreen) -> [CGRect] {
        guard clock.isOn, screens.contains(screen.key) else { return [] }
        let places = clock.places(in: screen.frame.size)
        // Many letters have empty space around them: only what can be seen counts.
        let key = Seen(clock: clock, size: screen.frame.size, minute: Int(Date().timeIntervalSince1970 / 60))
        if seen?.key != key {
            let drawing = VeliekoDrawing(clock: clock, now: Date()), digits = places.digits.insetBy(dx: -places.edge, dy: -places.edge)
            seen = (key, [Self.ink(drawing.digits(places.height, scale: 0.5), in: digits)] + (places.date.map { [Self.ink(drawing.date(places.small, scale: 0.5), in: $0)] } ?? []))
        }
        let all = seen?.areas ?? []
        return all.map { $0.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY) }
    }

    private struct Seen: Equatable { let clock: VeliekoClock, size: CGSize, minute: Int }
    private var seen: (key: Seen, areas: [CGRect])?

    /// The part of `area` where the picture is not empty.
    static func ink(_ image: NSImage?, in area: CGRect) -> CGRect {
        guard let picture = image?.cgImage(forProposedRect: nil, context: nil, hints: nil), let context = Fronts.alpha(picture.width, picture.height) else { return area }
        let wide = picture.width, high = picture.height
        context.draw(picture, in: CGRect(x: 0, y: 0, width: wide, height: high))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return area }
        var (left, right, top, bottom) = (wide, -1, high, -1)
        for y in 0..<high { for x in 0..<wide where bytes[y * wide + x] > 40 { left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y) } }
        guard right >= left else { return area }
        let kx = area.width / Double(wide), ky = area.height / Double(high)
        return CGRect(x: area.minX + Double(left) * kx, y: area.maxY - Double(bottom + 1) * ky, width: Double(right - left + 1) * kx, height: Double(bottom - top + 1) * ky)
    }

    func isOverClock(_ widget: Widget) -> Bool {
        guard widget.visible, let widget = Desktop.present(widget), let screen = NSScreen.with(key: widget.screen) else { return false }
        let frame = Desktop.frame(of: widget)
        return clockAreas(on: screen).contains {
            let shared = $0.intersection(frame)
            guard !shared.isNull, shared.width > 6, shared.height > 6 else { return false }
            // Next to a turned widget there are empty corners.
            return widget.rotation == 0 || (0...100).contains { Desktop.covers(widget, CGPoint(x: shared.minX + shared.width * Double($0 % 10) / 9, y: shared.minY + shared.height * Double($0 / 10) / 10)) }
        }
    }

    /// Two clocks on one screen.
    func isDouble(_ widget: Widget) -> Bool {
        widget.visible && widget.elements.contains { $0.kind == .time || $0.kind == .analogClock } && NSScreen.with(key: widget.screen).map { !clockAreas(on: $0).isEmpty } == true
    }

    /// Asks Velieko to turn its clock off. An older Velieko cannot: then its window opens.
    func askToHideClock() {
        if canEdit { return change { $0.isOn = false } }
        Store.shared.message = L("This version of Velieko has to do it itself: turn the clock off there.")
        openVelieko()
    }

    /// The app was replaced after the one that is running was opened.
    var hasNewerVelieko: Bool {
        guard let app = Velieko.app, let started = app.launchDate, let file = app.executableURL ?? app.bundleURL,
              let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
        return changed > started
    }
    @Published private(set) var isRestarting = false

    /// Asks Velieko to quit, and opens it again when it is gone.
    func restartVelieko() {
        guard !isRestarting, let app = Velieko.app, let place = app.bundleURL else { return }
        isRestarting = true
        app.terminate()
        func wait(_ tries: Int) {
            guard app.isTerminated else {
                if tries > 0 { return DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { wait(tries - 1) } }
                isRestarting = false
                Store.shared.message = L("Velieko did not quit. Quit it yourself and open it again.")
                return
            }
            let quietly = NSWorkspace.OpenConfiguration()
            quietly.activates = false
            quietly.arguments = ["--background"]
            NSWorkspace.shared.openApplication(at: place, configuration: quietly)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.isRestarting = false }
        }
        wait(40)
    }

    func openVelieko() {
        guard let url = Velieko.app?.bundleURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Changing its clock

    private var isBusy: Bool { lastMessage != nil || Date().timeIntervalSince(lastChange) < 1.5 }

    /// Works like a change of a widget: the same `group` shortly after each other is undone in one go.
    func change(_ group: String? = nil, within seconds: TimeInterval = 1, _ body: (inout VeliekoClock) -> Void) {
        var new = clock
        body(&new)
        guard canEdit, new != clock else { return }
        if group == nil || group != lastGroup || Date().timeIntervalSince(lastChange) >= seconds {
            undoStack.append(clock)
            if undoStack.count > 100 { undoStack.removeFirst() }
        }
        redoStack.removeAll()
        lastGroup = group
        apply(new)
    }

    var canUndo: Bool { canEdit && !undoStack.isEmpty }
    var canRedo: Bool { canEdit && !redoStack.isEmpty }
    func undo() { if canUndo { redoStack.append(clock); lastGroup = nil; apply(undoStack.removeLast()) } }
    func redo() { if canRedo { undoStack.append(clock); lastGroup = nil; apply(redoStack.removeLast()) } }

    /// Shown here at once. Velieko hears about it a few times a second, and saves it when the changing stops.
    private func apply(_ new: VeliekoClock) {
        clock = new
        lastChange = Date()
        if nextMessage == nil {
            let next = DispatchWorkItem { [weak self] in self?.nextMessage = nil; self?.send(isLast: false) }
            nextMessage = next
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.07, execute: next)
        }
        lastMessage?.cancel()
        let last = DispatchWorkItem { [weak self] in self?.finish() }
        lastMessage = last
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: last)
    }

    /// Also when Widiko quits, so nothing gets lost.
    func finish() {
        guard lastMessage != nil else { return }
        lastMessage?.cancel(); nextMessage?.cancel()
        (lastMessage, nextMessage) = (nil, nil)
        send(isLast: true)
        // Then look at what Velieko made of it.
        changed(after: 1.6)
    }

    private func send(isLast: Bool) {
        let patch = VeliekoClock.patch(from: sent, to: clock)
        guard isLast || !patch.isEmpty, let data = try? JSONSerialization.data(withJSONObject: patch), let text = String(data: data, encoding: .utf8) else { return }
        sent = clock
        post(Self.change, ["patch": text, "isLast": isLast ? "1" : "0"])
    }

    /// Another look by chance; place, size and what it shows stay.
    func surprise() {
        let colours = ["#FFFFFF", "#FFD43B", "#FF9F2E", "#FF5CA8", "#7DB4FF", "#7BE0A6"], colour = colours.randomElement()!
        change {
            $0.kind = ["digital", "stacked", "hands", "numbers", "words"].filter { [old = $0.kind] in $0 != old }.randomElement()!
            ($0.letters, $0.family) = (["standard", "rounded", "serif", "mono"].randomElement()!, nil)
            $0.thickness = Int.random(in: 1...8)
            ($0.colour, $0.dateColour) = (colour, nil)
            $0.fadesTo = Bool.random() ? colours.filter { $0 != colour }.randomElement() : nil
            $0.isOutlined = $0.thickness > 4 && Int.random(in: 0..<4) == 0
            $0.glows = Int.random(in: 0..<3) == 0
            $0.shadow = $0.glows ? 0.8 : 0.28
        }
    }

    /// The colours of your widgets, as long as they can be read there; every next click shows another one.
    func match(on screen: NSScreen?) {
        guard let screen, let scene = Wallpaper.shared.scene(for: screen.key) else { return NSSound.beep() }
        let size = screen.frame.size, digits = clock.places(in: size).digits
        let area = CGRect(x: digits.minX / size.width, y: digits.minY / size.height, width: digits.width / size.width, height: digits.height / size.height)
        let theme = Store.shared.document.theme, own = scene.theme(dark: scene.isDark(in: area))
        var colours: [String] = []
        for hex in [theme.accent, theme.accent2, theme.text, own.accent, own.text, "#FFFFFF", "#1B1B1F"].map({ String($0.prefix(7)).uppercased() }) where !colours.contains(hex) && scene.contrast(of: hex, in: area) > 2.6 { colours.append(hex) }
        guard !colours.isEmpty else { return NSSound.beep() }
        let next = colours[((colours.firstIndex(of: clock.colour.uppercased()) ?? -1) + 1) % colours.count]
        change { ($0.colour, $0.fadesTo, $0.dateColour) = (next, nil, nil) }
    }

    // MARK: Telling Velieko

    /// Only where widgets are, so Velieko can put its clock next to them. Nothing about what is in them.
    private var told: Data?
    private func tell(_ document: Document) {
        var screens: [String: [[Double]]] = [:]
        for widget in document.showsWidgets ? Desktop.present(document.widgets) : [] {
            guard let key = NSScreen.with(key: widget.screen)?.key else { continue }
            let area = Desktop.area(of: widget)
            guard !area.isNull else { continue }
            let numbers: [Double] = [area.minX, area.minY, area.width, area.height]
            screens[key, default: []].append(numbers.map { (value: Double) in (value * 10_000).rounded() / 10_000 })
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["version": 1, "screens": screens] as [String: Any], options: [.sortedKeys]), data != told else { return }
        told = data
        try? data.write(to: AppInfo.support.appendingPathComponent("desktop.json"), options: .atomic)
    }
}

extension Desktop {
    /// The free place closest to where the widget is now: not on another widget or on Velieko's clock.
    static func freePlace(for widget: Widget, among others: [Widget]) -> CGRect? {
        guard let screen = NSScreen.with(key: widget.screen) else { return nil }
        let frame = frame(of: widget), area = screen.visibleFrame.insetBy(dx: 20, dy: 20), gap = 16.0
        let taken = present(others).filter { $0.id != widget.id }.map(Self.frame) + Neighbour.shared.clockAreas(on: screen)
        func isFree(_ place: CGRect) -> Bool { taken.allSatisfy { !$0.insetBy(dx: -gap + 0.5, dy: -gap + 0.5).intersects(place) } }
        if isFree(frame) { return frame }
        guard frame.width <= area.width, frame.height <= area.height else { return nil }
        // Next to something, in line with it, or on a grid.
        var xs = Array(stride(from: area.minX, through: area.maxX - frame.width, by: 40)) + [frame.minX, area.maxX - frame.width]
        var ys = Array(stride(from: area.minY, through: area.maxY - frame.height, by: 40)) + [frame.minY, area.maxY - frame.height]
        for other in taken {
            xs += [other.maxX + gap, other.minX - gap - frame.width, other.minX, other.midX - frame.width / 2]
            ys += [other.maxY + gap, other.minY - gap - frame.height, other.maxY - frame.height, other.midY - frame.height / 2]
        }
        // Many widgets in line give the same places over and over.
        xs = Set(xs.filter { $0 >= area.minX - 0.5 && $0 + frame.width <= area.maxX + 0.5 }).sorted { abs($0 - frame.minX) < abs($1 - frame.minX) }
        ys = Set(ys.filter { $0 >= area.minY - 0.5 && $0 + frame.height <= area.maxY + 0.5 }).sorted { abs($0 - frame.minY) < abs($1 - frame.minY) }
        // The closest first, so most places never have to be looked at.
        var best: (place: CGRect, away: Double)?
        for x in xs {
            let aside = abs(x - frame.minX)
            if let best, aside >= best.away { break }
            for y in ys {
                let away = hypot(aside, y - frame.minY)
                if let best, away >= best.away { break }
                let place = CGRect(x: x, y: y, width: frame.width, height: frame.height)
                if isFree(place) { best = (place, away); break }
            }
        }
        return best?.place
    }
}

extension Editor {
    /// Out of the way of Velieko's clock and the other widgets.
    func moveAside(_ id: UUID) {
        guard let widget = Store.shared.widget(id).flatMap(Desktop.present), let place = Desktop.freePlace(for: widget, among: Store.shared.document.widgets) else { return NSSound.beep() }
        Store.shared.changeWidget(id) { $0.scale = widget.scale; Desktop.place(&$0, at: place) }
    }
}

/// Only there when this widget and Velieko's clock are in each other's way.
struct VeliekoNotice: View {
    let widget: Widget
    @ObservedObject private var neighbour = Neighbour.shared
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.style) private var style

    var body: some View {
        let over = neighbour.isOverClock(widget)
        if !settings.values.quiet.contains(widget.id.uuidString), over || neighbour.isDouble(widget) {
            VStack(alignment: .leading, spacing: 8) {
                Label(over ? L("This widget is on top of Velieko's clock.") : L("Velieko shows a clock too."), systemImage: "clock.badge.exclamationmark").font(.system(size: 12, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    if over { Button(L("Move aside")) { Editor.shared.moveAside(widget.id) } }
                    Button(L("Hide Velieko's clock")) { neighbour.askToHideClock() }
                    if !over { Button(L("Edit it")) { Editor.shared.chooseClock() } }
                }
                .controlSize(.small)
            }
            .padding(10).padding(.trailing, 16).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) { CloseButton(what: widget.id.uuidString).padding(6) }
            .background(style.shape(0.6).fill(style.accentColor.opacity(0.16)))
        }
    }
}

/// Puts a notice away for good.
struct CloseButton: View {
    let what: String
    var body: some View {
        Button { AppSettings.shared.change { $0.quiet.insert(what) } } label: {
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundColor(.secondary).frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(L("Do not show this again")).accessibilityLabel(L("Do not show this again"))
    }
}
