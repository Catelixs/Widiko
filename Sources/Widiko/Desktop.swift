import AppKit
import Combine
import SwiftUI

extension NSScreen {
    /// Stays the same when screens are unplugged or change places. Velieko uses the same key.
    var key: String {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return "" }
        return CFUUIDCreateString(nil, uuid) as String
    }

    static func with(key: String) -> NSScreen? { screens.first { $0.key == key } ?? screens.first }
}

/// Shows every widget in a small window of its own, just above the wallpaper
/// (and above Velieko) and below the desktop icons.
final class Desktop: ObservableObject {
    static let shared = Desktop()

    /// While arranging, widgets float above everything and can be dragged.
    @Published private(set) var isArranging = false
    /// The widgets of an unplugged screen, see `Screens.swift`.
    @Published private(set) var guests = Guests()
    /// The connected screens; the window redraws when they change.
    @Published private(set) var screens = NSScreen.screens.map(\.key)
    var onEdit: ((UUID) -> Void)?
    var onArrangingEnded: (() -> Void)?

    private var panels: [UUID: WidgetPanel] = [:]
    /// Chosen on the desktop itself, with Shift. The window has its own choice.
    private(set) var picked: Set<UUID> = [] { didSet { if picked != oldValue { for (id, panel) in panels { panel.isPicked = picked.contains(id) } } } }
    private var bar: NSPanel?
    /// From the lowest to the highest.
    private(set) var stacked: [UUID] = []
    private var needsStack = false
    private var changes: CGVector?
    private var subscriptions = Set<AnyCancellable>()
    private(set) var screenSleeps = false
    /// The preview in the window shows the widgets as well.
    var isWindowOpen = false { didSet { if isWindowOpen != oldValue { updateStats(Store.shared.document) } } }

    /// Room around the widget for its shadow and the selection.
    static let margin = 24.0

    func start() {
        // The new value: `$document` reports before the store itself changes.
        Store.shared.$document.sink { [weak self] in self?.show($0) }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                self?.show(Store.shared.document)
                self?.screens = NSScreen.screens.map(\.key)
            }.store(in: &subscriptions)
        AppSettings.shared.$values.map(\.showsGuests).removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.show(Store.shared.document) }.store(in: &subscriptions)
        let wallpaper = Wallpaper.shared
        wallpaper.$skies.map { _ in }.merge(with: wallpaper.$leaning.map { _ in }, wallpaper.$fits.map { _ in }).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.show(Store.shared.document) }.store(in: &subscriptions)
        // Completely behind other windows: nobody sees the meters and the seconds.
        NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification).sink { [weak self] note in
            guard let panel = note.object as? WidgetPanel else { return }
            panel.isPaused = panel.isCovered
            self?.updateStats(Store.shared.document)
        }.store(in: &subscriptions)
        let workspace = NSWorkspace.shared.notificationCenter
        for (name, sleeps) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            workspace.publisher(for: name).sink { [weak self] _ in
                self?.screenSleeps = sleeps
                // Another time or day by now.
                if !sleeps { self?.redraw() }
                self?.updateStats(Store.shared.document)
            }.store(in: &subscriptions)
        }
        for name in [NSNotification.Name.NSSystemTimeZoneDidChange, NSLocale.currentLocaleDidChangeNotification, .NSSystemClockDidChange, .NSCalendarDayChanged] {
            NotificationCenter.default.publisher(for: name).receive(on: DispatchQueue.main).sink { [weak self] _ in
                Formats.reset()
                self?.redraw()
            }.store(in: &subscriptions)
        }
    }

    /// Another one of a stack, or a folder that opens: they appear and disappear calmly.
    func refresh(from way: CGVector) {
        changes = way
        show(Store.shared.document)
        changes = nil
    }

    private func show(_ document: Document) {
        let new = Self.findGuests(document.widgets, before: guests, shows: AppSettings.shared.values.showsGuests)
        if new != guests { guests = new }
        let shown = document.showsWidgets || isArranging ? Self.present(document.widgets) : []
        for (id, panel) in panels where !shown.contains(where: { $0.id == id }) {
            if let changes { panel.vanish(to: changes) } else { panel.orderOut(nil) }
            panels[id] = nil
        }
        picked.formIntersection(shown.map(\.id))
        let raised = Layers.raised(shown)
        for widget in shown {
            let isNew = panels[widget.id] == nil, panel = panels[widget.id] ?? WidgetPanel(desktop: self)
            panels[widget.id] = panel
            panel.isRaised = raised.contains(widget.id)
            panel.dots.show(widget, in: document.widgets)
            panel.show(widget, document.theme, arranging: isArranging)
            if isNew, let changes { panel.appear(from: changes) }
        }
        let order = Layers.order(shown).map(\.id)
        if order != stacked { stacked = order; stack() }
        updateStats(document)
    }

    /// Puts the windows on top of each other in the right order. macOS changes it at a click, and when a window gets another level.
    func stack() {
        needsStack = false
        // One on its own has no order.
        guard stacked.count > 1 else { return }
        for id in stacked { panels[id]?.orderFrontRegardless() }
    }

    func stackSoon() {
        guard !needsStack else { return }
        needsStack = true
        DispatchQueue.main.async { [weak self] in if self?.needsStack == true { self?.stack() } }
    }

    func redraw() { panels.values.forEach { $0.redraw() } }

    private func updateStats(_ document: Document) {
        Bundles.shared.plan(document, sleeps: screenSleeps)
        let parts = screenSleeps || !document.showsWidgets ? [] : Self.present(document.widgets).flatMap(\.elements)
        // The window shows them all, also what is hidden or behind it.
        let seen = screenSleeps ? [] : document.widgets.filter { isWindowOpen || document.showsWidgets && $0.visible && panels[$0.id]?.isCovered == false }.flatMap(\.elements)
        SystemStats.shared.setActive(Set(seen.filter { $0.kind == .stat && !$0.stat.isClock && $0.stat != .uptime }.map(\.stat)), graphs: Set(parts.filter { $0.kind == .stat && $0.drawn == .graph }.map(\.stat)))
        // Also while they are covered: a song or a text would be missed.
        let all = document.showsWidgets ? document.widgets.filter(\.visible).flatMap(\.elements) : []
        Music.shared.setActive(all.contains { $0.kind == .music }, covers: all.contains(where: \.wantsCover), details: all.contains(where: \.wantsDetails))
        Clipboard.shared.setActive(all.contains { $0.kind == .clipboard }, sleeps: screenSleeps)
        Weather.shared.setActive(!screenSleeps && all.contains { $0.kind == .weather })
        Reach.shared.setActive(!screenSleeps && !isArranging && document.showsWidgets && panels.values.contains { !$0.isPaused })
        Agenda.shared.setActive(screenSleeps ? [] : Set(all.filter { $0.kind == .agenda }.map { $0.reminders ? .reminder : .event }))
    }

    func setArranging(_ on: Bool) {
        guard on != isArranging else { return }
        isArranging = on
        letGo()
        show(Store.shared.document)
        if on { showBar() } else {
            bar?.orderOut(nil)
            bar = nil
            onArrangingEnded?()
        }
    }

    private func showBar() {
        guard let screen = NSScreen.main else { return }
        let view = NSHostingView(rootView: ArrangeBar { [weak self] in self?.setArranging(false) })
        let size = view.fittingSize
        let area = screen.visibleFrame
        let panel = NSPanel(contentRect: NSRect(x: area.midX - size.width / 2, y: area.maxY - size.height - 16, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces]
        panel.orderFrontRegardless()
        bar = panel
    }

    // MARK: Places

    /// The rectangle of the widget itself on the desktop, without its margin. Around all of it when it is turned.
    static func frame(of widget: Widget) -> CGRect {
        let area = NSScreen.with(key: widget.screen)?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let (width, height) = (widget.box.width, widget.box.height)
        return CGRect(x: (area.minX + area.width * widget.centerX - width / 2).rounded(),
                      y: (area.minY + area.height * widget.centerY - height / 2).rounded(), width: width, height: height)
    }

    /// Remembers where the widget was put down.
    static func place(_ widget: inout Widget, at frame: CGRect) {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.with(key: widget.screen) else { return }
        widget.screen = screen.key
        // Never completely out of reach.
        widget.centerX = min(max((center.x - screen.frame.minX) / screen.frame.width, 0.01), 0.99)
        widget.centerY = min(max((center.y - screen.frame.minY) / screen.frame.height, 0.01), 0.99)
    }

    /// The new place and size when the bottom right corner is dragged; the top left corner stays. `dy` counts down.
    static func resized(_ widget: Widget, _ start: CGRect, _ scale: Double, dx: Double, dy: Double) -> (CGRect, Double) {
        // Along the sides of the widget itself, which may be turned.
        let a = widget.rotation * .pi / 180, c = widget.rotation == 0 ? 1 : cos(a), s = widget.rotation == 0 ? 0 : sin(a)
        let along = dx * c + dy * s, down = dy * c - dx * s, wide = widget.width * scale, high = widget.height * scale
        let wish = scale * max((wide + along) / wide, (high + down) / high)
        let new = min(max(wish, widget.scaleRange.lowerBound), widget.scaleRange.upperBound)
        let more = CGSize(width: (widget.width * new - wide) / 2, height: (widget.height * new - high) / 2)
        let box = Widget.box(CGSize(width: widget.width * new, height: widget.height * new), widget.rotation)
        let x = start.midX + more.width * c - more.height * s, y = start.midY - more.width * s - more.height * c
        return (CGRect(x: x - box.width / 2, y: y - box.height / 2, width: box.width, height: box.height), new)
    }

    /// Moves a dragged widget a little, so it lines up with the screen or another widget,
    /// and tells with which lines.
    func snap(_ frame: CGRect, moving id: UUID, reach: Double = 8) -> (frame: CGRect, x: Double?, y: Double?) { snap(frame, moving: [id], reach: reach) }

    func snap(_ frame: CGRect, moving ids: Set<UUID>, reach: Double = 8) -> (frame: CGRect, x: Double?, y: Double?) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }) else { return (frame, nil, nil) }
        let area = screen.visibleFrame.insetBy(dx: 20, dy: 20), gap = 16.0
        let others = Self.present(Store.shared.document.widgets).filter { !ids.contains($0.id) }.map(Self.frame).filter { $0.intersects(screen.frame) }

        func nearest(_ mine: [Double], _ lines: [(Int, Double)]) -> (shift: Double, line: Double)? {
            lines.map { ($0.1 - mine[$0.0], $0.1) }.filter { abs($0.0) <= reach }.min { abs($0.0) < abs($1.0) }
        }
        // 0: left or bottom, 1: middle, 2: right or top.
        var x: [(Int, Double)] = [(0, area.minX), (1, screen.frame.midX), (2, area.maxX)]
        var y: [(Int, Double)] = [(0, area.minY), (1, screen.frame.midY), (2, area.maxY)]
        for other in others {
            x += [(0, other.minX), (1, other.midX), (2, other.maxX), (0, other.maxX + gap), (2, other.minX - gap)]
            y += [(0, other.minY), (1, other.midY), (2, other.maxY), (0, other.maxY + gap), (2, other.minY - gap)]
        }
        let byX = nearest([frame.minX, frame.midX, frame.maxX], x), byY = nearest([frame.minY, frame.midY, frame.maxY], y)
        return (frame.offsetBy(dx: byX?.shift ?? 0, dy: byY?.shift ?? 0), byX?.line, byY?.line)
    }

    func panel(_ id: UUID) -> WidgetPanel? { panels[id] }

    // MARK: Several at once

    func togglePick(_ id: UUID) { if panels[id] != nil { picked.formSymmetricDifference([id]) } }
    func letGo() { if !picked.isEmpty { picked = [] } }
    /// Together with others.
    func isInGroup(_ id: UUID) -> Bool { picked.count > 1 && picked.contains(id) }

    /// The widget that is seen at this place; those that can be clicked lie above the others.
    func widget(at point: CGPoint) -> UUID? {
        // Asked at every movement of the mouse: first whether a window lies there at all, which costs next to nothing.
        guard panels.values.contains(where: { !$0.isPaused && ($0.isBusy || $0.frame.contains(point)) }) else { return nil }
        return widget(near: point)
    }

    /// The exact answer, turned widgets included.
    func widget(near point: CGPoint) -> UUID? {
        Layers.order(Self.present(Store.shared.document.widgets)).last { panels[$0.id]?.isPaused == false && Self.covers($0, point) }?.id
    }

    var diagnostics: [[String: Any]] {
        panels.values.map { ["name": $0.widget?.name ?? "", "frame": NSStringFromRect($0.frame), "level": $0.level.rawValue, "visible": $0.isVisible] }
    }
}

private struct ArrangeBar: View {
    let done: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Drag to move, a corner to resize or rotate, double-click to edit")).font(.callout).foregroundColor(.white)
                Text(L("Click with Shift to choose several. Next time you can also hold Option (⌥) above a widget.")).font(.caption).foregroundColor(.white.opacity(0.75))
            }
            Button(L("Done"), action: done).buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.8)))
        .fixedSize()
    }
}

/// Tells `Reach` that the mouse is above a widget that can be clicked.
private final class PanelView: NSView {
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { Reach.shared.moved() }
    override func mouseMoved(with event: NSEvent) { Reach.shared.moved() }
}

/// Reacts to the first click, also while another app is in front.
private final class ClickHostingView: NSHostingView<WidgetView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class WidgetPanel: NSPanel {
    private(set) var widget: Widget?
    /// Nothing of it can be seen, because other windows are in front of it.
    var isCovered: Bool { !occlusionState.contains(.visible) }
    /// Only after macOS told so: a new window counts as covered until it is on the screen.
    var isPaused = false { didSet { if isPaused != oldValue { redraw() } } }
    /// Option is held above it, see `Reach.swift`.
    var isHeld = false { didSet { if isHeld != oldValue, let widget { show(widget, theme, arranging: Desktop.shared.isArranging) } } }
    /// Chosen with Shift, see `Desktop.picked`.
    var isPicked = false { didSet { if isPicked != oldValue, let widget { show(widget, theme, arranging: Desktop.shared.isArranging); grip.needsDisplay = true } } }
    private var isGripped: Bool { isHeld || isPicked }
    /// Can be clicked, or lies on top of one that can.
    var isRaised = false
    /// Another one is dragged, and this one goes along.
    var follows = false
    var isBusy: Bool { grip.isBusy || follows }
    /// The menu of the right mouse button.
    var gripMenu: NSMenu? { grip.makeMenu() }
    #if DEBUG
    func pull(_ from: NSPoint, _ to: [NSPoint], _ keys: NSEvent.ModifierFlags = []) { grip.pull(from, to, keys) }
    #endif
    private var theme = Theme()
    private var sky: SkyMask?
    private let hosting: NSHostingView<WidgetView>
    private let grip: GripView
    let dots = DotsView()

    init(desktop: Desktop) {
        hosting = ClickHostingView(rootView: WidgetView(widget: Widget(name: ""), theme: Theme(), k: 1))
        grip = GripView(desktop: desktop)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // Only what you type in takes the keyboard, and Widiko does not come to the front for it.
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hosting.sizingOptions = []
        let content = PanelView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        content.addSubview(hosting)
        content.addSubview(dots)
        content.addSubview(grip)
        grip.autoresizingMask = [.width, .height]
        grip.frame = content.bounds
        contentView = content
        grip.panel = self
    }

    override var canBecomeKey: Bool { widget?.elements.contains(where: \.takesKeys) == true && !ignoresMouseEvents }

    override func sendEvent(_ event: NSEvent) {
        // Escape: done writing.
        if event.type == .keyDown, event.keyCode == 53 {
            makeFirstResponder(nil)
            return resignKey()
        }
        // A widget that can be clicked hears the mouse itself. While someone writes in a note, Shift chooses text.
        if event.type == .leftMouseDown, grip.isHidden, !isKeyWindow, let widget {
            guard !event.modifierFlags.contains(.shift) else { return Desktop.shared.togglePick(widget.id) }
            Desktop.shared.letGo()
        }
        if event.type == .scrollWheel, grip.isHidden, let stack = widget?.stack, !scrolls(event) {
            return Bundles.shared.scroll(stack.id, x: event.scrollingDeltaX, y: event.scrollingDeltaY, starts: event.phase == .began || event.phase == .mayBegin,
                                         ends: event.phase == .ended || event.phase == .cancelled, glides: !event.momentumPhase.isEmpty, isPrecise: event.hasPreciseScrollingDeltas)
        }
        if event.type == .leftMouseDown || event.type == .leftMouseUp { Desktop.shared.stackSoon() }
        super.sendEvent(event)
    }

    /// A long note or list below the mouse keeps the wheel for itself.
    private func scrolls(_ event: NSEvent) -> Bool {
        guard let list = contentView?.hitTest(event.locationInWindow)?.enclosingScrollView, let inside = list.documentView else { return false }
        return inside.frame.height > list.contentView.bounds.height + 1
    }

    private var isCalm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func appear(from way: CGVector) {
        let place = frame
        alphaValue = 0
        if !isCalm { setFrameOrigin(NSPoint(x: place.minX + way.dx, y: place.minY + way.dy)) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            animator().alphaValue = 1
            if !isCalm { animator().setFrame(place, display: true) }
        } completionHandler: { [weak self] in
            // It may have been moved in the meantime.
            if let self, let widget = self.widget, !self.isBusy { self.put(Desktop.frame(of: widget)) }
        }
    }

    func vanish(to way: CGVector) {
        ignoresMouseEvents = true
        if isKeyWindow { resignKey() }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            animator().alphaValue = 0
            if !isCalm { animator().setFrame(frame.offsetBy(dx: -way.dx, dy: -way.dy), display: true) }
        } completionHandler: { self.orderOut(nil) }
    }

    /// The menus belong to the widgets themselves; here these keys are for the text of the note.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let text = firstResponder as? NSTextView, event.modifierFlags.contains(.command), let key = event.charactersIgnoringModifiers?.lowercased() else { return super.performKeyEquivalent(with: event) }
        switch key {
        case "x": text.cut(nil)
        case "c": text.copy(nil)
        case "v": text.pasteAsPlainText(nil)
        case "a": text.selectAll(nil)
        case "z": if event.modifierFlags.contains(.shift) { text.undoManager?.redo() } else { text.undoManager?.undo() }
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    // Widgets may hang partly over the edge of the screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    func show(_ new: Widget, _ theme: Theme, arranging: Bool) {
        // While it is being moved it is on top of everything.
        let sky = arranging ? nil : Wallpaper.shared.sky(for: new)
        if new != widget || theme != self.theme || sky != self.sky {
            widget = new
            self.sky = sky
            self.theme = theme
            redraw()
            // A square that turns keeps its size, but its corners are elsewhere.
            if arranging || isGripped { invalidateCursorRects(for: grip) }
        }
        let place = Desktop.frame(of: new)
        if !isBusy { put(place) }
        // The desktop icons lie in one large window that takes every click below it, so a widget
        // that can be clicked has to be above them.
        let height = arranging ? .floating : NSWindow.Level(Int(CGWindowLevelForKey(isRaised || new.isInteractive || isGripped ? .desktopIconWindow : .desktopWindow)) + 1)
        if level != height {
            level = height
            Desktop.shared.stackSoon()
        }
        ignoresMouseEvents = !arranging && !isGripped && !new.isInteractive
        grip.isHidden = !arranging && !isGripped
        if !isVisible {
            orderFrontRegardless()
            // Behind another window from the start: then macOS has nothing to tell.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in if let self, self.isVisible { self.isPaused = self.isCovered } }
        }
    }

    func redraw() {
        guard let widget else { return }
        hosting.rootView = WidgetView(widget: widget, theme: theme, k: widget.scale, sky: sky, isCovered: isPaused, isPlaced: true)
    }

    /// Shows the size and the turn while dragging a corner, before it is saved.
    func preview(_ new: Widget, _ place: CGRect) {
        hosting.rootView = WidgetView(widget: new, theme: theme, k: new.scale, isPlaced: true)
        put(place)
    }

    func put(_ place: CGRect) {
        let frame = place.insetBy(dx: -Desktop.margin, dy: -Desktop.margin)
        if frame != self.frame { setFrame(frame, display: true) }
        let inner = CGRect(x: Desktop.margin, y: Desktop.margin, width: place.width, height: place.height)
        if hosting.frame != inner { hosting.frame = inner }
        dots.put(below: inner)
        grip.needsDisplay = true
    }
}

/// Lies over a widget while arranging, or while Option is held above it: shows its edge and handles the mouse.
private final class GripView: NSView {
    private enum Hold { case move, resize, turn }
    private unowned let desktop: Desktop
    weak var panel: WidgetPanel?
    private var start: (mouse: NSPoint, frame: CGRect, widget: Widget, hold: Hold)?
    private var last: (frame: CGRect, widget: Widget)?
    /// All chosen widgets, when one of them is dragged: from where, and where to.
    private var together: (start: Cluster, now: Cluster?)?
    /// Clicked with Shift while it was chosen: left out when it was not a drag.
    private var leaves = false
    private var isPicked: Bool { panel?.isPicked == true }
    private var isInGroup: Bool { panel?.widget.map { desktop.isInGroup($0.id) } == true }
    var isBusy: Bool { start != nil }

    init(desktop: Desktop) {
        self.desktop = desktop
        super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var widget: Widget? { last?.widget ?? panel?.widget }
    /// Around the middle of this view, upright.
    private var edge: CGRect { let size = widget?.size ?? .zero; return CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height).insetBy(dx: -3, dy: -3) }
    private var corner: CGRect { CGRect(x: edge.maxX - 8, y: edge.minY - 8, width: 16, height: 16) }
    private var turner: CGRect { CGRect(x: edge.minX - 13, y: edge.minY - 13, width: 20, height: 20) }
    /// From there to this view. The mouse counts up, so clockwise is less.
    private var turned: CGAffineTransform { CGAffineTransform(translationX: bounds.midX, y: bounds.midY).rotated(by: -(widget?.rotation ?? 0) * .pi / 180) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.concatenate(turned)
        // Nearly invisible, but it makes the whole widget react to the mouse.
        NSColor.black.withAlphaComponent(0.02).setFill()
        edge.fill()
        let line = NSBezierPath(roundedRect: edge, xRadius: 6, yRadius: 6)
        line.lineWidth = isPicked ? 3 : 1.5
        NSColor.controlAccentColor.setStroke()
        if isPicked {
            NSColor.controlAccentColor.withAlphaComponent(0.2).setFill()
            line.fill()
        }
        line.stroke()
        if widget?.isLocked == true {
            NSColor.controlAccentColor.setFill()
            NSBezierPath(ovalIn: corner.insetBy(dx: -1, dy: -1)).fill()
            Self.lock?.draw(in: corner.insetBy(dx: 4, dy: 3))
            return context.restoreGState()
        }
        // Together they can only be moved.
        guard !isInGroup else { return context.restoreGState() }
        let dot = NSBezierPath(ovalIn: corner.insetBy(dx: 2, dy: 2))
        NSColor.white.setFill()
        dot.fill()
        dot.stroke()
        let round = NSBezierPath(ovalIn: turner.insetBy(dx: 1, dy: 1))
        NSColor.controlAccentColor.setFill()
        round.fill()
        NSColor.white.setStroke()
        round.lineWidth = 1.5
        round.stroke()
        Self.arrows?.draw(in: turner.insetBy(dx: 4.5, dy: 4.5))
        context.restoreGState()
        if start?.hold == .turn, let widget {
            let text = NSAttributedString(string: Degrees.text(widget.rotation), attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white]), size = text.size()
            let pill = CGRect(x: bounds.midX - size.width / 2 - 9, y: bounds.midY - size.height / 2 - 4, width: size.width + 18, height: size.height + 8)
            NSColor.black.withAlphaComponent(0.8).setFill()
            NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
            text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
        }
    }

    private static let arrows = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9, weight: .bold).applying(.init(paletteColors: [.white])))

    private static let lock = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 10, weight: .bold).applying(.init(paletteColors: [.white])))

    override func resetCursorRects() {
        guard widget?.isLocked != true else { return addCursorRect(bounds, cursor: .arrow) }
        addCursorRect(bounds.insetBy(dx: Desktop.margin - 3, dy: Desktop.margin - 3), cursor: .openHand)
        // Cursors only know upright rectangles.
        addCursorRect(corner.applying(turned), cursor: .crosshair)
        addCursorRect(turner.applying(turned), cursor: .pointingHand)
    }

    private func hold(at place: NSPoint) -> Hold {
        if isInGroup || widget?.isLocked == true { return .move }
        let point = place.applying(turned.inverted())
        if turner.insetBy(dx: -3, dy: -3).contains(point) { return .turn }
        return corner.insetBy(dx: -6, dy: -6).contains(point) ? .resize : .move
    }

    override func mouseDown(with event: NSEvent) {
        guard let widget = panel?.widget else { return }
        let hold = hold(at: convert(event.locationInWindow, from: nil))
        let adds = event.modifierFlags.contains(.shift)
        (last, together, leaves) = (nil, nil, false)
        if event.clickCount == 2, !adds {
            start = nil
            desktop.letGo()
            if hold == .turn { Store.shared.changeWidget(widget.id) { $0.rotation = 0 } } else { desktop.onEdit?(widget.id) }
            return
        }
        if hold == .move { choose(widget.id, adds: adds) }
        // Clicking chooses it, dragging does nothing.
        if widget.isLocked { return start = nil }
        start = (NSEvent.mouseLocation, Desktop.frame(of: widget), widget, hold)
    }

    private var added = false

    /// A click with Shift chooses one more, without it only a chosen one keeps the others.
    private func choose(_ id: UUID, adds: Bool) {
        // As it was when the button went down: Shift may be let go first.
        added = adds
        if adds { if desktop.picked.contains(id) { leaves = true } else { desktop.togglePick(id) } } else if !desktop.picked.contains(id) { desktop.letGo() }
        if desktop.isInGroup(id) { together = (Cluster(desktop.picked), nil) }
        // An open folder takes along what came out of it.
        if together == nil, panel?.widget?.isFolder == true, Bundles.shared.open.contains(id) { together = (Cluster(Bundles.whole([id], in: Store.shared.document.widgets)), nil) }
    }

    override func mouseDragged(with event: NSEvent) { drag(to: NSEvent.mouseLocation, event.modifierFlags) }

    func drag(to mouse: NSPoint, _ keys: NSEvent.ModifierFlags) {
        guard let start, let panel else { return }
        let dx = mouse.x - start.mouse.x, dy = mouse.y - start.mouse.y
        var new = start.widget
        switch start.hold {
        case .resize:
            let (frame, scale) = Desktop.resized(new, start.frame, new.scale, dx: dx, dy: -dy)
            new.scale = scale
            last = (frame, new)
            panel.preview(new, frame)
        case .turn:
            let middle = CGPoint(x: start.frame.midX, y: start.frame.midY)
            // Counting up instead of down makes it the other way around.
            new.rotation = Widget.turned(new.rotation, by: Desktop.angle(start.mouse, around: middle) - Desktop.angle(mouse, around: middle), keys: keys)
            let box = new.box, frame = CGRect(x: middle.x - box.width / 2, y: middle.y - box.height / 2, width: box.width, height: box.height)
            last = (frame, new)
            panel.preview(new, frame)
        case .move where together != nil:
            guard let from = together?.start else { return }
            var new = from.moved(dx, dy)
            if !keys.contains(.command) {
                let whole = new.whole, snapped = desktop.snap(whole, moving: Set(from.places.keys)).frame
                new = new.moved(snapped.minX - whole.minX, snapped.minY - whole.minY)
            }
            together?.now = new
            for (id, place) in new.places {
                desktop.panel(id)?.follows = true
                desktop.panel(id)?.put(place)
            }
        case .move:
            let moved = start.frame.offsetBy(dx: dx, dy: dy)
            // Hold Command to place it freely.
            let frame = keys.contains(.command) ? moved : desktop.snap(moved, moving: new.id).frame
            last = (frame, new)
            panel.put(frame)
        }
    }

    override func mouseUp(with event: NSEvent) { drop() }

    #if DEBUG
    /// A drag from one place on the screen to another; the real mouse stays where it is.
    func pull(_ from: NSPoint, _ to: [NSPoint], _ keys: NSEvent.ModifierFlags) {
        guard let window, let widget = panel?.widget else { return }
        (last, together, leaves) = (nil, nil, false)
        if hold(at: convert(window.convertPoint(fromScreen: from), from: nil)) == .move { choose(widget.id, adds: keys.contains(.shift)) }
        start = widget.isLocked ? nil : (from, Desktop.frame(of: widget), widget, hold(at: convert(window.convertPoint(fromScreen: from), from: nil)))
        to.forEach { drag(to: $0, keys) }
        drop()
    }
    #endif

    private func drop() {
        let moved = start?.hold == .move
        start = nil
        if let together {
            self.together = nil
            if let now = together.now {
                now.places.keys.forEach { desktop.panel($0)?.follows = false }
                now.store()
                for widget in Desktop.present(Store.shared.document.widgets) where now.places[widget.id] != nil { desktop.panel(widget.id)?.put(Desktop.frame(of: widget)) }
                return
            }
            // Only a click: that one, or without that one.
            if !leaves, !added { return desktop.letGo() }
        }
        if leaves, last == nil, let id = panel?.widget?.id { return desktop.togglePick(id) }
        guard let last, let id = panel?.widget?.id else { return }
        self.last = nil
        Store.shared.changeWidget(id) {
            ($0.scale, $0.rotation) = (last.widget.scale, last.widget.rotation)
            Desktop.place(&$0, at: last.frame)
        }
        // At the edge of the screen its place may not have changed, while the window did move.
        if let panel, let widget = Store.shared.widget(id) { panel.put(Desktop.frame(of: widget)) }
        // While its corner was dragged it had no foreground of the wallpaper.
        panel?.redraw()
        window?.invalidateCursorRects(for: self)
        if moved { Editor.shared.dropped(id) }
    }

    override func menu(for event: NSEvent) -> NSMenu? { makeMenu() }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        if isInGroup {
            let ways = NSMenu()
            ways.autoenablesItems = false
            for (index, way) in LineUp.allCases.enumerated() {
                let item = NSMenuItem(title: way.title, action: #selector(lineUp), keyEquivalent: "")
                (item.target, item.tag, item.isEnabled) = (self, index, !way.needsThree || desktop.picked.count > 2)
                ways.addItem(item)
            }
            let lines = NSMenuItem(title: L("In line with each other"), action: nil, keyEquivalent: "")
            lines.submenu = ways
            menu.addItem(lines)
            add(L("Duplicate"), #selector(duplicate))
            add(L("Hide"), #selector(hide))
            add(L("Make a stack"), #selector(makeStack))
            add(L("Put in a folder"), #selector(putInFolder))
            add(areLocked ? L("Unlock") : L("Lock in place"), #selector(lockOrNot))
            menu.addItem(.separator())
            add(L("Remove"), #selector(remove))
            return menu
        }
        add(L("Edit…"), #selector(edit))
        add(L("Duplicate"), #selector(duplicate))
        let turns = NSMenu()
        for (index, turn) in QuarterTurn.allCases.enumerated() {
            let item = NSMenuItem(title: turn.title, action: #selector(quarter), keyEquivalent: "")
            (item.target, item.tag) = (self, index)
            turns.addItem(item)
        }
        let turning = NSMenuItem(title: L("Rotate"), action: nil, keyEquivalent: "")
        turning.submenu = turns
        if panel?.widget?.isLocked != true { menu.addItem(turning) }
        add(panel?.widget?.isLocked == true ? L("Unlock") : L("Lock in place"), #selector(lockOrNot))
        if let id = panel?.widget?.id {
            for (title, action, up) in [(L("Bring forward"), #selector(forward), true), (L("Send backward"), #selector(backward), false)] {
                // Grey when there is nothing to pass.
                let item = NSMenuItem(title: title, action: Layers.neighbour(of: id, up: up, in: Store.shared.document.widgets) == nil ? nil : action, keyEquivalent: "")
                item.target = self
                menu.addItem(item)
            }
        }
        if panel?.widget?.folder != nil { add(L("Take out of the folder"), #selector(leaveFolder)) }
        if panel?.widget?.stack != nil { add(L("Take out of the stack"), #selector(leaveStack)) }
        let versions = panel?.widget?.versions ?? []
        if !versions.isEmpty {
            let list = NSMenu()
            for version in versions {
                let item = NSMenuItem(title: version.name, action: #selector(exchange), keyEquivalent: "")
                (item.target, item.representedObject) = (self, version)
                list.addItem(item)
            }
            let item = NSMenuItem(title: L("Change to"), action: nil, keyEquivalent: "")
            item.submenu = list
            menu.addItem(item)
        }
        add(L("Keep as my own widget"), #selector(keep))
        add(L("Hide"), #selector(hide))
        let here = panel?.widget.flatMap { NSScreen.with(key: $0.screen)?.key }, others = NSScreen.choices.filter { $0.key != here }
        if !others.isEmpty {
            let screens = NSMenu()
            for screen in others {
                let item = NSMenuItem(title: screen.name, action: #selector(moveToScreen), keyEquivalent: "")
                (item.target, item.representedObject) = (self, screen.key)
                screens.addItem(item)
            }
            let item = NSMenuItem(title: L("Move to screen"), action: nil, keyEquivalent: "")
            item.submenu = screens
            menu.addItem(item)
        }
        menu.addItem(.separator())
        add(L("Remove"), #selector(remove))
        return menu
    }

    @objc private func lineUp(_ item: NSMenuItem) { LineUp.allCases[item.tag].use(desktop.picked) }
    private var areLocked: Bool { Store.shared.document.widgets.allSatisfy { !desktop.picked.contains($0.id) || $0.isLocked } }
    @objc private func lockOrNot() { if isInGroup { Editor.shared.lock(desktop.picked, !areLocked) } else if let widget = panel?.widget { Editor.shared.lock([widget.id], !widget.isLocked) } }
    @objc private func makeStack() { Editor.shared.makeStack(desktop.picked) }
    @objc private func putInFolder() { Editor.shared.putInFolder(desktop.picked) }
    @objc private func leaveFolder() { if let id = panel?.widget?.id { Editor.shared.leaveFolder(id) } }
    @objc private func leaveStack() { if let id = panel?.widget?.id { Editor.shared.leaveStack(id) } }
    @objc private func forward() { if let id = panel?.widget?.id { Layers.move(id, up: true) } }
    @objc private func backward() { if let id = panel?.widget?.id { Layers.move(id, up: false) } }
    @objc private func edit() { if let id = panel?.widget?.id { desktop.onEdit?(id) } }
    @objc private func moveToScreen(_ item: NSMenuItem) { if let id = panel?.widget?.id, let key = item.representedObject as? String { Editor.shared.move(id, to: key) } }
    @objc private func exchange(_ item: NSMenuItem) { if let id = panel?.widget?.id, let other = item.representedObject as? Widget { Editor.shared.exchange(id, for: other) } }
    @objc private func quarter(_ item: NSMenuItem) { if let id = panel?.widget?.id { Store.shared.changeWidget(id) { $0.rotation = QuarterTurn.allCases[item.tag].from($0.rotation) } } }
    @objc private func keep() { if let widget = panel?.widget { Editor.shared.keep(widget) } }
    @objc private func hide() { if isInGroup { Store.shared.changeWidgets(desktop.picked) { $0.visible = false } } else if let id = panel?.widget?.id { Store.shared.changeWidget(id) { $0.visible = false } } }
    @objc private func duplicate() { if isInGroup { Editor.shared.duplicate(desktop.picked) } else if let id = panel?.widget?.id { Editor.shared.duplicate(id) } }
    @objc private func remove() { if isInGroup { Editor.shared.remove(desktop.picked) } else if let id = panel?.widget?.id { Editor.shared.remove(id) } }
}
