import AppKit

/// Hold Option above a widget on the desktop to take hold of it: the right mouse button, a drag and a double-click then
/// work the same as while arranging. Without the key the desktop stays as it is, so nobody grabs a widget by accident.
///
/// macOS only tells about keys in other apps after a permission. It does tell where the mouse goes, so Widiko
/// looks at the key itself, and only while the mouse is above a widget.
final class Reach {
    static let shared = Reach()
    private var monitor: Any?
    private var timer: Timer?
    private var lastMove = Date.distantPast
    private(set) var held: UUID?

    /// Only while at least one widget can be seen.
    func setActive(_ on: Bool) {
        guard on != (monitor != nil) else { return }
        if on {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.moved() }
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

    private func tick() {
        let point = NSEvent.mouseLocation
        look(at: point, key: NSEvent.modifierFlags.intersection([.option, .command, .shift]) == .option) { Self.isDesktop(at: point) }
        // A mouse that lies still, or is somewhere else: no reason to keep looking.
        if held == nil, Date().timeIntervalSince(lastMove) > 10 || Desktop.shared.widget(at: point) == nil { stop() }
    }

    func look(at point: CGPoint, key: Bool, isDesktop: () -> Bool) {
        // One that was taken away and came back has a new window.
        if let held, Desktop.shared.panel(held)?.isHeld != true { self.held = nil }
        if let held, let panel = Desktop.shared.panel(held) {
            if panel.isBusy { return }
            if key, Desktop.frame(of: panel.widget ?? Widget(name: "")).insetBy(dx: -10, dy: -10).contains(point) { return }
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
