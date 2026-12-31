#if DEBUG
import AppKit
import SwiftUI

/// Someone impatient: everything very often, very fast and far too much. Only with WIDIKO_HOME.
enum StressTest {
    private static var failed = 0

    private static func check(_ name: String, _ good: Bool, _ detail: String = "") {
        if !good { failed += 1 }
        print(good ? "ok    " : "FAILED", name, detail)
        fflush(stdout)
    }

    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    /// The longest and the usual time a step held up the window, in milliseconds. One hiccup of a busy Mac is no problem, being slow every time is.
    private static var longest = (0.0, 0)
    private static func slowest(_ times: Int, _ body: (Int) -> Void) -> Double {
        let all = (0..<times).map { index in
            let start = now()
            autoreleasepool { body(index); CATransaction.flush() }
            let time = (now() - start) * 1000
            RunLoop.main.run(until: Date().addingTimeInterval(0.004))
            return time
        }
        longest = all.enumerated().max { $0.1 < $1.1 }.map { ($0.1, $0.0) } ?? (0, 0)
        return all.sorted()[min(times - 1, Int(Double(times) * 0.9))]
    }

    private static func memory() -> Double {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return Double(info.phys_footprint) / 1_048_576
    }

    private static func ms(_ value: Double) -> String { String(format: "(nine out of ten within %.0f ms, longest %.0f at step %d)", value, longest.0, longest.1) }

    static func run(_ app: AppDelegate) {
        guard ProcessInfo.processInfo.environment["WIDIKO_HOME"] != nil else { print("Set WIDIKO_HOME first"); exit(1) }
        let store = Store.shared, desktops = Desktops.shared, editor = Editor.shared, live = Live.shared, settings = AppSettings.shared, files = FileManager.default
        var before = 0.0, backing: NSWindow?
        var steps: [(wait: Double, body: () -> Void)] = []
        func step(_ wait: Double, _ body: @escaping () -> Void) { steps.append((wait, body)) }
        step(1) {
            app.openWindow()
            store.change { $0.widgets = [] }
            var time = slowest(10) { _ in editor.addFromGallery(Presets.widget("Battery")) }
            check("one widget added ten times", store.document.widgets.count == 10 && Desktop.present(store.document.widgets).count == 10, ms(time))
            time = slowest(50) { _ in editor.add(Presets.widget("Month calendar")) }
            check("60 widgets on one desktop", store.document.widgets.count == 60 && time < 400, ms(time))
            time = slowest(200) { _ in store.undo() }
            check("undo more often than there is", !store.canUndo, ms(time))
            time = slowest(200) { _ in store.redo() }
            check("and redo", !store.canRedo && store.document.widgets.count == 60, ms(time))
            store.change { $0.widgets = Array($0.widgets.prefix(40)) }
            time = slowest(50) { _ in store.change { $0.showsWidgets.toggle() } }
            check("forty widgets on and off fifty times", store.document.showsWidgets && time < 1000, ms(time))
            time = slowest(20) { _ in Desktop.shared.setArranging(true); Desktop.shared.setArranging(false) }
            check("arranging on and off", !Desktop.shared.isArranging, ms(time))
            time = slowest(200) { _ in if let id = store.document.widgets.last?.id { editor.remove(id); editor.remove(id) } }
            check("everything removed, every button twice", store.document.widgets.isEmpty, ms(time))
        }
        // Turned widgets: every kind, on the desktop at once.
        step(4) {
            let names = ["Clock with date", "Note", "Month calendar", "Clock on moving colours", "Large player", "Moon", "Cat", "Photo", "System", "Habits", "Clock with hands", "Battery"]
            store.change { document in
                document.widgets = names.enumerated().map { index, name in
                    var new = Presets.widget(name)
                    new.scale = 0.7
                    (new.centerX, new.centerY) = (0.14 + Double(index % 4) * 0.24, 0.2 + Double(index / 4) * 0.3)
                    new.rotation = [20, -12, 45, 90, 7, -30, 180, 15, -90, 5, 33, -8][index]
                    return new
                }
            }
            // For a picture: something of our own behind it, so nothing else on the screen is in it.
            if Hook.value("WIDIKO_PICTURES") != nil, let screen = NSScreen.main {
                let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.level = .floating
                window.contentView = NSHostingView(rootView: HStack(spacing: 0) { ForEach(0..<24, id: \.self) { Color(hue: Double($0) / 24, saturation: 0.7, brightness: $0 % 2 == 0 ? 0.9 : 0.5) } }.ignoresSafeArea())
                window.orderFrontRegardless()
                backing = window
                Desktop.shared.setArranging(true)
                Desktop.present(store.document.widgets).forEach { Desktop.shared.panel($0.id)?.orderFrontRegardless() }
            }
        }
        step(1) {
            if let folder = Hook.value("WIDIKO_PICTURES"), let backing {
                let shot = Process()
                shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                shot.arguments = ["-x", folder + "/turned.png"]
                try? shot.run()
                shot.waitUntilExit()
                Desktop.shared.setArranging(false)
                backing.close()
            }
            let ids = store.document.widgets.map(\.id)
            var time = slowest(360) { step in store.changeWidget(ids[0], group: "stress turn") { $0.rotation = Widget.direction(Double(step)) } }
            check("a widget turned all the way round, a degree at a time", store.document.widgets[0].rotation == -1 && time < 40, ms(time))
            time = slowest(120) { step in store.change(group: "stress all") { document in for index in document.widgets.indices { document.widgets[index].rotation = Widget.direction(Double(step * 7 + index * 31)) } } }
            check("twelve widgets turning at once", time < 150, ms(time))
            check("every window goes round its own widget", store.document.widgets.allSatisfy { { window, room in abs(window.midX - room.midX) <= 1 && abs(window.midY - room.midY) <= 1 && abs(window.width - room.width) <= 2 && abs(window.height - room.height) <= 2 }(Desktop.shared.panel($0.id)?.frame ?? .zero, Desktop.frame(of: $0).insetBy(dx: -Desktop.margin, dy: -Desktop.margin)) })
            time = slowest(101) { _ in store.changeWidget(ids[1]) { $0.rotation = QuarterTurn.right.from($0.rotation) } }
            let last = store.document
            for _ in 0..<101 { store.undo() }
            for _ in 0..<101 { store.redo() }
            check("a quarter pressed 101 times, undone and done again", store.document == last, ms(time))
            // The quick look at every movement of the mouse, next to the exact answer.
            if let area = NSScreen.main?.frame {
                let places = stride(from: area.minX, to: area.maxX, by: 9).flatMap { x in stride(from: area.minY, to: area.maxY, by: 9).map { CGPoint(x: x, y: $0) } }
                check("the mouse finds the same widget everywhere", places.allSatisfy { Desktop.shared.widget(at: $0) == Desktop.shared.widget(near: $0) })
            }
            store.change { $0.widgets = [] }
        }
        step(1) {
            let sets = [["Clock with date", "Note", "Battery"], ["Month calendar", "Music", "Moon"], ["System", "Photo", "Cat", "Plant that grows with you"]]
            store.change { $0.widgets = sets[0].map { Presets.widget($0) } }
            desktops.saveCurrent()
            for number in 1..<40 { desktops.add(copy: false); store.change { $0.widgets = (sets[number % 3] + sets[(number + 1) % 3] + sets[0]).map { Presets.widget($0) } } }
            check("forty desktops", desktops.all.count == 40 && Set(desktops.all.map(\.name)).count == 40)
            editor.chooseDesktop()
        }
        step(2) {
            let all = desktops.all.map(\.id), kept = desktops.all.map { desktops.content(of: $0).widgets }
            let time = slowest(200) { desktops.show(all[($0 * 7) % 40]) }
            check("changing desktop 200 times", desktops.currentID == all[(199 * 7) % 40] && desktops.all.map { desktops.content(of: $0).widgets } == kept && time < 400, ms(time))
            let typing = slowest(60) { desktops.rename(all[0], String(repeating: "n", count: $0 + 1)) }
            check("typing a name", typing < 40, ms(typing))
            let days = slowest(100) { desktops.toggleDay($0 % 7 + 1, all[1]); desktops.setStart(all[1], $0) }
            check("days and times a hundred times", desktops.all[1].starts == 99 && days < 30, ms(days))
            desktops.setStart(all[1], nil)
        }
        step(1.5) {
            desktops.saveNow()
            let again = Desktops(folder: AppInfo.support, store: store)
            check("all of it is in the file", again.all == desktops.all && !again.isDamaged)
            let time = slowest(39) { _ in desktops.remove(desktops.all[0].id) }
            desktops.bringBack(); desktops.bringBack()
            check("removing them all quickly, and one back, once", desktops.all.count == 2, ms(time))
            editor.show()
        }
        step(1) {
            store.change { $0.widgets = ["Note", "Habits", "Focus timer", "Files at hand"].map { Presets.widget($0) } }
            let parts = store.document.widgets.flatMap(\.elements)
            func part(_ kind: ElementKind) -> Element { parts.first { $0.kind == kind } ?? Element(kind) }
            let habit = part(.habit), timer = part(.timer), note = part(.note), shelf = part(.files)
            var time = slowest(101) { _ in live.toggle(Live.day(Date()), habit.id) }
            check("a habit ticked 101 times", live.days(habit.id).count == 1, ms(time))
            time = slowest(101) { _ in live.startOrPause(timer) }
            check("a timer started and paused 101 times", live.session(timer.id).ends != nil && Live.left(live.session(timer.id), timer, now: Date()) > timer.minutes * 60 - 5, ms(time))
            live.reset(timer.id)
            let folder = AppInfo.support.appendingPathComponent("many")
            try? files.createDirectory(at: folder, withIntermediateDirectories: true)
            let many = (0..<1500).map { folder.appendingPathComponent("file \($0) " + String(repeating: "long ", count: 30) + ".txt") }
            many.forEach { try? Data("x".utf8).write(to: $0) }
            time = slowest(1) { _ in live.put(many, shelf.id) }
            check("1500 files dropped at once", live.files(shelf.id).count == Live.mostFiles && live.files(shelf.id).last?.path == many.last?.path && time < 200, ms(time))
            live.write(String(repeating: "A long note. ", count: 8_000), note.id)
        }
        step(3) {
            live.saveNow()
            let time = slowest(20) { live.write(String(repeating: "A long note. ", count: 8_000) + "\($0)", store.document.widgets[0].elements.first { $0.kind == .note }!.id) }
            check("a note of a hundred thousand letters", time < 400, ms(time))
            live.write("", store.document.widgets[0].elements.first { $0.kind == .note }!.id)
            // A damaged link to another app, or something that pretends to be one.
            for _ in 0..<500 { DistributedNotificationCenter.default().postNotificationName(.init("io.github.catelixs.velieko.clock.ready"), object: ProcessInfo.processInfo.environment["WIDIKO_PARTNER"], userInfo: ["patch": "nonsense"], deliverImmediately: true) }
        }
        step(2) {
            let looks = UITheme.allCases
            let time = slowest(300) { index in settings.change { $0.uiTheme = looks[index % looks.count]; $0.uiLook = UILook() } }
            check("the look of the window 300 times", settings.values.uiTheme == looks[299 % looks.count] && time < 40, ms(time))
        }
        step(2) {
            let file = AppInfo.support.appendingPathComponent("settings.json")
            check("the last look is kept", (try? JSONDecoder().decode(Preferences.self, from: Data(contentsOf: file)))?.uiTheme == settings.values.uiTheme)
            // Sixty parts in one widget, all chosen and moved together.
            editor.add(Presets.widget("Battery"))
            editor.isEditing = true
            let many = (0..<60).map { (index: Int) -> Element in
                let kind: ElementKind = index % 2 == 0 ? .text : .symbol, x = Double(index % 10) * 12, y = Double(index / 10) * 14
                return Presets.element(kind, x, y, 20, 12) { $0.text = "x" }
            }
            store.changeWidget(editor.widgetID!) { $0.elements = many }
            editor.pickAll()
            let from = editor.starts
            var time = slowest(200) { (step: Int) in editor.move(from, x: Double(step % 40), y: Double(step % 25), group: "stress", within: .infinity) }
            check("sixty parts moved together", editor.chosen.count == 60 && time < 100, ms(time))
            time = slowest(200) { editor.click(editor.widget!.elements[$0 % 60].id, adds: true) }
            check("parts chosen and let go 200 times", time < 150, ms(time))
            for _ in 0..<20 { editor.pickAll(); editor.duplicateElement(); editor.removeElement() }
            check("copied and removed twenty times", editor.widget?.elements.count == 60 && editor.chosen.isEmpty)
            editor.isEditing = false
            // The disk is full, or the folder is not ours.
            try? files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: AppInfo.support.path)
            store.message = nil
            store.change { $0.widgets.removeLast() }
        }
        step(7) {
            check("a disk that is full is told", store.message != nil)
            try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: AppInfo.support.path)
            store.message = nil
        }
        step(7) {
            let saved = try? JSONDecoder().decode(Document.self, from: Data(contentsOf: AppInfo.support.appendingPathComponent("widgets.json")))
            check("and it is saved as soon as there is room", saved?.widgets == store.document.widgets)
            before = memory()
        }
        // Stacks, folders, tasks and looking for settings.
        func shown() -> Int { NSApp.windows.filter { $0 is WidgetPanel && $0.isVisible && $0.alphaValue > 0 }.count }
        step(1) {
            store.change { $0.widgets = (0..<30).map { index in var widget = Presets.widget("Clock with date").copied(); (widget.centerX, widget.centerY) = (0.1 + Double(index % 10) * 0.08, 0.3 + Double(index / 10) * 0.2); return widget } }
            editor.makeStack(Set(store.document.widgets.map(\.id)))
            guard let stack = store.document.widgets[0].stack?.id else { return check("thirty widgets in a stack", false) }
            let time = slowest(300) { _ in Bundles.shared.step(stack, by: 1) }
            check("a stack of thirty turned 300 times", Bundles.top(of: stack, in: store.document.widgets)?.id == store.document.widgets[0].id && time < 60, ms(time))
        }
        // On a busy Mac the windows of a closed folder take up to two seconds to fade away.
        step(3) {
            check("and one of them shows", shown() == 1, "(\(shown()))")
            let ids = store.document.widgets.map(\.id)
            store.change { document in for index in document.widgets.indices { document.widgets[index].stack = nil } }
            editor.putInFolder(Set(ids.prefix(12)))
            guard let tile = store.document.widgets.first(where: \.isFolder)?.id else { return check("twelve widgets in a folder", false) }
            let time = slowest(101) { _ in Bundles.shared.toggle(tile) }
            check("a folder with twelve opened and closed 101 times", Bundles.shared.open.contains(tile) && time < 150, ms(time))
        }
        step(1) {
            check("everything shows once", shown() == 31, "(\(shown()))")
            let list = Element(.todo).id, lines = (0..<1000).map { "taak \($0)" }.joined(separator: "\n")
            let time = slowest(10) { _ in live.addTasks(lines, list) }
            check("a thousand tasks pasted ten times", live.tasks(list).count == TaskItem.most && time < 60, ms(time))
            let first = live.tasks(list)[0].id
            let ticks = slowest(301) { _ in live.toggleTask(first, list, .stays) }
            check("a task ticked 301 times", live.tasks(list)[0].isDone && ticks < 30, ms(ticks))
            live.changeTasks(list) { $0 = [] }
            let looks = slowest(40) { _ in Finder.shared.open(); Finder.shared.query = "kleur"; _ = Finder.shared.results; Finder.shared.close() }
            check("looking for a setting opened and closed forty times", !Finder.shared.isOpen && looks < 150, ms(looks))
            store.change { $0.widgets = [] }
        }
        let rounds = 60
        for index in 0..<rounds {
            step(0.35) {
                NSApp.windows.filter { $0.title == AppInfo.name && $0.styleMask.contains(.titled) }.forEach { $0.close() }
                // Otherwise the Dock keeps an extra icon every time.
                if NSApp.activationPolicy() != .regular { check("still in the Dock right after closing", false) }
                app.openWindow()
                if index % 10 == 9 { print(String(format: "      memory after %d times: %.0f MB", index + 1, memory())) }
                if index == rounds / 2 { before = memory() }
            }
        }
        step(3) {
            check("the window closed and opened sixty times", NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }.count == 1 && memory() - before < 40, String(format: "(%.0f to %.0f MB in the second half)", before, memory()))
        }
        step(4) { NSApp.windows.filter { $0.title == AppInfo.name && $0.styleMask.contains(.titled) }.forEach { $0.close() } }
        step(0) { check("closed: out of the Dock", NSApp.activationPolicy() == .accessory, String(format: "(%.0f MB)", memory())) }
        func next(_ index: Int) {
            guard index < steps.count else {
                print(failed == 0 ? "All good" : "\(failed) failed")
                if failed > 0 { exit(1) }
                return NSApp.terminate(nil)
            }
            steps[index].body()
            DispatchQueue.main.asyncAfter(deadline: .now() + steps[index].wait) { next(index + 1) }
        }
        next(0)
    }
}
#endif
