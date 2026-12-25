import AppKit

/// Hold Option above a widget on the desktop to take hold of it: the right mouse button, a drag and a double-click then
/// work the same as while arranging. Without the key the desktop stays as it is, so nobody grabs a widget by accident.
///
/// Hold Shift and click to choose several. They stay chosen until a click somewhere else.
///
/// macOS only tells about keys in other apps after a permission. It does tell where the mouse goes, so Widiko
/// looks at the key itself, and only while the mouse is above a widget.
final class Reach {
    static let shared = Reach()
    private var monitor: Any?
    private var timer: Timer?
    private var lastMove = Date.distantPast
    private(set) var held: UUID?
    /// How long Shift alone has been down, in looks. Someone who types a capital does not mean a widget.
    private var shifts = 0

    /// Only while at least one widget can be seen.
    func setActive(_ on: Bool) {
        guard on != (monitor != nil) else { return }
        if on {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] event in
                guard event.type == .leftMouseDown else { self?.moved(); return }
                let point = NSEvent.mouseLocation
                self?.clicked(at: point, adds: event.modifierFlags.contains(.shift)) { Self.isDesktop(at: point) }
            }
        } else {
            monitor.map(NSEvent.removeMonitor)
            monitor = nil
            stop()
        }
    }

    /// Also called by widgets that can be clicked: the monitor does not hear the mouse above windows of Widiko itself.
    func moved() {
        guard monitor != nil else { return }
        lastMove = Date()
        guard timer == nil, Desktop.shared.widget(at: NSEvent.mouseLocation) != nil else { return }
        // In the default mode: it stands still while a menu is open.
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .default)
        self.timer = timer
    }

    /// A click that a widget did not get: beside them, or quicker than `tick` could take hold of one.
    func clicked(at point: CGPoint, adds: Bool, isDesktop: () -> Bool) {
        guard adds else { return Desktop.shared.letGo() }
        if let id = Desktop.shared.widget(at: point), isDesktop() { Desktop.shared.togglePick(id) }
    }

    /// Option takes hold at once, Shift alone after a moment or while someone is choosing.
    static func takes(_ keys: NSEvent.ModifierFlags, shifts: Int, choosing: Bool) -> Bool {
        let keys = keys.intersection([.option, .command, .shift, .control])
        return keys == .option || keys == [.option, .shift] || keys == .shift && (choosing || shifts >= 3)
    }

    private func tick() {
        let point = NSEvent.mouseLocation
        shifts = NSEvent.modifierFlags.contains(.shift) ? shifts + 1 : 0
        look(at: point, key: Self.takes(NSEvent.modifierFlags, shifts: shifts, choosing: !Desktop.shared.picked.isEmpty)) { Self.isDesktop(at: point) }
        // A mouse that lies still, or is somewhere else: no reason to keep looking.
        if held == nil, Date().timeIntervalSince(lastMove) > 10 || Desktop.shared.widget(at: point) == nil { stop() }
    }

    func look(at point: CGPoint, key: Bool, isDesktop: () -> Bool) {
        // One that was taken away and came back has a new window.
        if let held, Desktop.shared.panel(held)?.isHeld != true { self.held = nil }
        if let held, let panel = Desktop.shared.panel(held) {
            if panel.isBusy { return }
            if key, let widget = panel.widget, Desktop.covers(widget, point, room: Desktop.margin) { return }
        }
        let new = key ? Desktop.shared.widget(at: point) : nil
        hold(new != nil && isDesktop() ? new : nil)
    }

    private func hold(_ id: UUID?) {
        guard id != held else { return }
        held.flatMap(Desktop.shared.panel)?.isHeld = false
        held = id
        id.flatMap(Desktop.shared.panel)?.isHeld = true
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        shifts = 0
        hold(nil)
    }

    /// No window of an app lies there: everything of the desktop is on a level below zero.
    private static func isDesktop(at point: CGPoint) -> Bool {
        let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        guard number > 0, let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(number)) as? [[String: Any]],
              let layer = info.first?[kCGWindowLayer as String] as? Int else { return true }
        return layer < 0
    }
}
