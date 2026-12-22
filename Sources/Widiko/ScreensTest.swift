#if DEBUG
import AppKit

/// Needs a second screen, real or virtual, which has to be unplugged and connected again when this asks for it.
enum ScreensTest {
    private static var failed = 0

    private static func check(_ name: String, _ good: Bool) {
        if !good { failed += 1 }
        print(good ? "ok    " : "FAILED", name)
        fflush(stdout)
    }

    private static func ask(_ word: String, screens: Int, then next: @escaping () -> Void) {
        print(word)
        fflush(stdout)
        var tries = 0
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { timer in
            tries += 1
            if NSScreen.screens.count == screens {
                timer.invalidate()
                DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: next)
            } else if tries > 60 {
                check("the screens changed", false)
                exit(1)
            }
        }
    }

    static func run() {
        guard ProcessInfo.processInfo.environment["WIDIKO_HOME"] != nil, NSScreen.screens.count == 2 else {
            print("This test needs WIDIKO_HOME and two screens")
            exit(1)
        }
        let store = Store.shared, editor = Editor.shared, first = NSScreen.screens[0], second = NSScreen.screens[1], other = second.key, main = first.key, secondFrame = second.frame
        func frames() -> [UUID: CGRect] {
            Dictionary(uniqueKeysWithValues: store.document.widgets.compactMap { widget in Desktop.shared.panel(widget.id).map { (widget.id, $0.frame.insetBy(dx: Desktop.margin, dy: Desktop.margin)) } })
        }
        func apart(_ frames: [CGRect]) -> Bool { frames.indices.allSatisfy { a in frames.indices.allSatisfy { a == $0 || !frames[a].intersects(frames[$0]) } } }
        store.change { $0.widgets = [] }
        editor.screenKey = main
        for name in ["System", "Note", "Clock with date"] { editor.add(Presets.widget(name)) }
        let moved = store.document.widgets[1].id
        editor.move(moved, to: other)
        check("a widget moves to the other screen", secondFrame.contains(frames()[moved] ?? .zero) && editor.screen?.key == other)
        store.undo()
        check("and back with undo", first.frame.contains(frames()[moved] ?? .zero))
        store.change { $0.widgets.removeAll { $0.id == moved } }
        editor.copyLayout(from: main, to: other)
        check("a layout is copied", store.document.widgets.count == 4 && frames().values.filter(secondFrame.contains).count == 2 && apart(Array(frames().values)))
        editor.screenKey = other
        for name in ["Note", "Battery", "Moon"] { editor.add(Presets.widget(name)) }
        let before = frames(), document = store.document
        check("new widgets go to the chosen screen", before.values.filter(secondFrame.contains).count == 5 && apart(Array(before.values)))
        ask("UNPLUG", screens: 1) {
            let now = frames(), area = NSScreen.screens[0].frame
            check("three widgets come along, two copies wait", now.count == 5 && now.values.allSatisfy(area.contains) && apart(Array(now.values)))
            check("the others did not move", document.widgets.filter { $0.screen == main }.allSatisfy { now[$0.id] == before[$0.id] })
            check("nothing is saved about it", store.document == document)
            ask("CONNECT", screens: 2) {
                check("the same screen has the same key", NSScreen.isConnected(other))
                check("everything is back at its own place", store.document == document && Desktop.shared.guests == Guests() && frames() == before)
                ask("UNPLUG", screens: 1) {
                    let guest = document.widgets[4].id
                    editor.move(guest, to: main)
                    check("a widget can stay here", store.widget(guest)?.screen == main && apart(Array(frames().values)))
                    print(failed == 0 ? "All good" : "\(failed) failed")
                    exit(failed == 0 ? 0 : 1)
                }
            }
        }
    }
}
#endif
