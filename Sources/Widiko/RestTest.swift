#if DEBUG
import AppKit

/// `--rest-test`: seconds stand still behind another window, and go on as soon as they can be seen again. Only with WIDIKO_HOME.
@MainActor enum RestTest {
    static func run() {
        guard Hook.value("WIDIKO_HOME") != nil else { print("Set WIDIKO_HOME first"); exit(2) }
        var failed = 0
        func check(_ name: String, _ good: Bool) { print(good ? "ok    " : "FAILED", name); if !good { failed += 1 } }
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        Store.shared.change { $0.widgets = ["Clock with seconds", "Clock with hands"].map { Presets.widget($0) }; $0.widgets[1].centerX = 0.25 }
        // Above the windows that happen to be open.
        Desktop.shared.setArranging(true)
        wait(2)
        let panels = Store.shared.document.widgets.compactMap { Desktop.shared.panel($0.id) }
        func pictures() -> [Data?] {
            panels.map { panel in
                guard let view = panel.contentView, let map = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
                view.cacheDisplay(in: view.bounds, to: map)
                return map.tiffRepresentation
            }
        }
        func moves() -> [Bool] { let before = pictures(); wait(2.3); return zip(before, pictures()).map { $0 != $1 } }
        check("both are there and can be seen", panels.count == 2 && panels.allSatisfy { !$0.isCovered && !$0.isPaused })
        check("they tick", moves() == [true, true])
        for round in 1...3 {
            let covers = panels.map { panel -> NSWindow in
                let cover = NSWindow(contentRect: panel.frame.insetBy(dx: -40, dy: -40), styleMask: [.borderless], backing: .buffered, defer: false)
                (cover.isReleasedWhenClosed, cover.backgroundColor, cover.isOpaque, cover.level) = (false, .black, true, .statusBar)
                cover.orderFrontRegardless()
                return cover
            }
            wait(1.5)
            check("behind another window they rest, \(round)", panels.allSatisfy { $0.isCovered && $0.isPaused } && moves() == [false, false])
            covers.forEach { $0.orderOut(nil) }
            wait(1.2)
            check("they go on when they can be seen again, \(round)", panels.allSatisfy { !$0.isCovered && !$0.isPaused } && moves() == [true, true])
        }
        print(failed == 0 ? "All good" : "\(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
#endif
