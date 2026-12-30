#if DEBUG
import AppKit

extension SelfTest {
    static func fronts(_ folder: URL) {
        let usual = Fronts.folder
        Fronts.folder = folder.appendingPathComponent("Fronts")
        defer { Fronts.folder = usual }
        // A dark square on the left, a light one on the right, and a dark dot in the light one. Rows count from the top.
        func picture(_ width: Int = 200, _ height: Int = 100) -> CGImage {
            let context = Fronts.canvas(width, height)!
            context.setFillColor(gray: 0.2, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
            context.setFillColor(gray: 0.8, alpha: 1)
            context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
            context.setFillColor(gray: 0.25, alpha: 1)
            context.fill(CGRect(x: width * 3 / 4, y: height - 20, width: 10, height: 10))
            return context.makeImage()!
        }
        func much(_ mask: CGImage?, _ x: Int, _ y: Int) -> Int {
            guard let mask, let context = Fronts.alpha(mask.width, mask.height) else { return -1 }
            context.draw(mask, in: CGRect(x: 0, y: 0, width: mask.width, height: mask.height))
            return Int(context.data!.assumingMemoryBound(to: UInt8.self)[(mask.height - 1 - y) * mask.width + x])
        }
        let pixels = Fronts.Pixels(picture(), width: 200, height: 100)!
        func chosen(_ tolerance: Double, _ touching: Bool, _ x: Int = 10) -> Int { Fronts.wand(pixels, x: x, y: 10, tolerance: tolerance, touching: touching).filter { $0 == 255 }.count }
        check("the wand takes only what touches", chosen(0.15, true) == 10_000 && chosen(0.15, true, 110) == 9_900)
        check("or that colour everywhere", chosen(0.15, false) == 10_100 && chosen(0.02, false) == 10_000)
        check("with much tolerance everything", chosen(0.9, true) == 20_000 && Fronts.wand(pixels, x: 200, y: 0, tolerance: 0.5, touching: true).allSatisfy { $0 == 0 })
        let left = Fronts.image(Fronts.wand(pixels, x: 155, y: 15, tolerance: 0.02, touching: true), 200, 100)
        check("what the wand takes lies in the right place", much(left, 155, 85) == 255 && much(left, 155, 15) == 0 && much(left, 145, 85) == 0)

        // Its own painting, then the one from Velieko, then what was found.
        let wallpaper = folder.appendingPathComponent("Wall paper é.png")
        try? NSBitmapImageRep(cgImage: picture()).representation(using: .png, properties: [:])?.write(to: wallpaper)
        let settings = folder.appendingPathComponent("Velieko/settings.json"), theirs = folder.appendingPathComponent("Velieko/Fronts")
        try? FileManager.default.createDirectory(at: theirs, withIntermediateDirectories: true)
        check("without Velieko there is no painting", Fronts.veliekoFile(wallpaper, settings: settings) == nil)
        func list(_ name: String) { try? JSONSerialization.data(withJSONObject: ["version": 1, "fronts": [wallpaper.standardizedFileURL.path: name]] as [String: Any]).write(to: theirs.appendingPathComponent("index.json")) }
        list("abc.png")
        check("Velieko's painting is found by its list", Fronts.veliekoFile(wallpaper, settings: settings)?.lastPathComponent == "abc.png" && Fronts.veliekoFile(settings, settings: settings) == nil)
        list("../../secret.png")
        check("a strange name in that list is not opened", Fronts.veliekoFile(wallpaper, settings: settings) == nil)

        let painting = FrontPainting(.picture(wallpaper), screen: CGSize(width: 160, height: 100))!
        check("there is nothing to paint on plain colours", FrontPainting(.colours(["#000000"]), screen: .zero) == nil)
        painting.start(picture(), own: nil, velieko: nil, found: nil)
        check("a new painting is empty and unchanged", painting.isReady && !painting.isChanged && painting.foundNothing && painting.hasEdges && Fronts.isEmpty(painting.result()!))
        if let zoomed = FrontPainting(.picture(wallpaper), screen: CGSize(width: 200, height: 100), fit: WallpaperFit(zoom: 2)) {
            zoomed.start(picture(), own: nil, velieko: nil, found: nil)
            check("zoomed in, a part of the painting is off the screen", zoomed.hasEdges)
        }
        painting.brush = 0.1
        painting.paint(from: CGPoint(x: 40, y: 50), to: CGPoint(x: 40, y: 50), erasing: false)
        painting.paint(from: CGPoint(x: 40, y: 50), to: CGPoint(x: 80, y: 50), erasing: false)
        painting.undo()
        check("no undo in the middle of a stroke", much(painting.result(), 60, 50) == 255)
        painting.endPainting()
        check("a stroke is as wide as the brush", much(painting.result(), 60, 58) == 255 && much(painting.result(), 60, 62) == 0 && painting.origin == .own)
        painting.paint(from: CGPoint(x: 60, y: 50), to: CGPoint(x: 60, y: 50), erasing: true)
        painting.endPainting()
        check("take away", much(painting.result(), 60, 50) == 0 && much(painting.result(), 40, 50) == 255)
        painting.undo()
        check("undo", much(painting.result(), 60, 50) == 255 && painting.canUndo && painting.canRedo)
        painting.undo()
        check("undo goes back to the start", Fronts.isEmpty(painting.result()!) && !painting.canUndo && painting.origin == .found)
        painting.redo()
        painting.redo()
        check("and redo", much(painting.result(), 60, 50) == 0 && much(painting.result(), 40, 50) == 255 && !painting.canRedo)
        check("kept as white and see-through", painting.save() && much(Fronts.own(wallpaper), 40, 50) == 255 && much(Fronts.own(wallpaper), 60, 50) == 0)
        let stamp = Fronts.stamp(wallpaper), sky = WallpaperSky.find(.picture(wallpaper))?.mask.cgImage(forProposedRect: nil, context: nil, hints: nil)
        check("widgets are hidden there, and only there", much(sky, 40, 50) == 0 && much(sky, 150, 50) == 255)
        painting.analyse()
        check("analyse puts back what was found, and undo your own", Fronts.isEmpty(painting.result()!) && painting.origin == .found && { painting.undo(); return much(painting.result(), 40, 50) == 255 && painting.origin == .own }())
        painting.analyse()
        check("then nothing is kept", painting.save() && Fronts.own(wallpaper) == nil && Fronts.stamp(wallpaper) != stamp)
        for step in 0..<40 {
            painting.paint(from: CGPoint(x: step, y: 5), to: CGPoint(x: step, y: 5), erasing: false)
            painting.endPainting()
        }
        var steps = 0
        while painting.canUndo { painting.undo(); steps += 1 }
        check("the last 25 steps can be undone", steps == 25)

        let velieko = Fronts.image([UInt8](repeating: 255, count: 20_000), 200, 100)
        painting.start(picture(), own: nil, velieko: velieko, found: nil)
        check("it goes on from Velieko's painting", painting.origin == .velieko && much(painting.result(), 5, 5) == 255 && painting.save() && Fronts.own(wallpaper) == nil)
        painting.analyse()
        check("back to nothing goes before Velieko's painting", painting.save() && Fronts.own(wallpaper).map(Fronts.isEmpty) == true && WallpaperSky.find(.picture(wallpaper)) == nil)
    }
}

#if DEBUG
/// `--front-test <folder>`: the page to paint what stands in front, with real clicks, on the wallpaper of `WIDIKO_WALLPAPER`.
/// `WIDIKO_OBJECT=0.5,0.4` is a place where an object is, in parts from the lower left corner.
@MainActor enum FrontTest {
    static func run(_ folder: URL) {
        guard ProcessInfo.processInfo.environment["WIDIKO_HOME"] != nil else { print("Set WIDIKO_HOME first"); exit(1) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var failed = 0
        func check(_ name: String, _ good: Bool, _ detail: String = "") {
            if !good { failed += 1 }
            print(good ? "ok    " : "FAILED", name, detail)
            fflush(stdout)
        }
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func wait(until ready: () -> Bool, _ most: Double = 30) -> Double {
            let start = Date()
            while !ready(), Date().timeIntervalSince(start) < most { wait(0.02) }
            return Date().timeIntervalSince(start)
        }
        let store = Store.shared, editor = Editor.shared
        (NSApp.delegate as? AppDelegate)?.openWindow()
        guard let window = NSApp.windows.first(where: { $0.contentView != nil && $0.title == AppInfo.name && $0.styleMask.contains(.titled) }) else { print("no window"); exit(1) }
        window.setContentSize(NSSize(width: 1120, height: 728))
        store.change { $0.widgets = [Presets.widget("Battery"), Presets.widget("Note")].map { var new = $0; (new.centerX, new.centerY, new.scale) = (0.5, 0.45, 2); return new } }
        let id = store.document.widgets[0].id
        editor.widgetID = id
        editor.tab = .widgets
        var took = wait(until: { Wallpaper.shared.searched.contains(NSScreen.screens[0].key) })
        wait(0.5)
        func shoot(_ name: String) { wait(0.4); Snapshots.capture(window.contentView, folder.appendingPathComponent(name + ".png")) }
        shoot("0 button")
        check("a wallpaper can be painted", Wallpaper.shared.canPaint(on: store.document.widgets[0].screen), String(format: "(searched after %.1f s)", took))
        editor.paintFront(for: id)
        guard let painting = editor.front else { print("no page"); exit(1) }
        took = wait(until: { painting.isReady })
        check("the page opens", painting.isReady, String(format: "(%.1f s)", took))
        shoot("1 open")
        took = wait(until: { painting.hasTools })
        check("the tools are ready", painting.hasTools, String(format: "(%.1f s more)", took))
        func find(_ view: NSView?) -> FrontCanvas? { (view as? FrontCanvas) ?? view?.subviews.lazy.compactMap(find).first }
        guard let canvas = find(window.contentView), let picture = painting.picture else { print("no canvas"); exit(1) }
        let size = canvas.bounds.size, k = min(size.width / Double(picture.width), size.height / Double(picture.height)), w = Double(picture.width) * k, h = Double(picture.height) * k
        /// In parts of the whole picture, not zoomed in.
        func event(_ kind: NSEvent.EventType, _ x: Double, _ y: Double, _ keys: NSEvent.ModifierFlags) -> NSEvent {
            let place = canvas.convert(CGPoint(x: (size.width - w) / 2 + x * w, y: (size.height - h) / 2 + y * h), to: nil)
            return NSEvent.mouseEvent(with: kind, location: place, modifierFlags: keys, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        var searches = 0, early = 0
        func click(_ x: Double, _ y: Double, right: Bool = false, _ keys: NSEvent.ModifierFlags = []) {
            window.sendEvent(event(right ? .rightMouseDown : .leftMouseDown, x, y, keys))
            window.sendEvent(event(right ? .rightMouseUp : .leftMouseUp, x, y, keys))
            if painting.isBusy { searches += 1; if painting.canFinish { early += 1 } }
            _ = wait(until: { !painting.isBusy })
        }
        func drag(_ from: CGPoint, _ to: CGPoint) {
            window.sendEvent(event(.leftMouseDown, from.x, from.y, []))
            for step in 1...20 { let part = Double(step) / 20; window.sendEvent(event(.leftMouseDragged, from.x + (to.x - from.x) * part, from.y + (to.y - from.y) * part, [])) }
            window.sendEvent(event(.leftMouseUp, to.x, to.y, []))
        }
        func bytes() -> [UInt8] { painting.mask.map { Array(UnsafeRawBufferPointer(start: $0.data!, count: $0.bytesPerRow * $0.height)) } ?? [] }
        func share() -> Double { let all = bytes(); return Double(all.reduce(0) { $0 + Int($1) }) / Double(max(1, all.count)) / 255 }
        func at(_ x: Double, _ y: Double) -> Int { let mask = painting.mask!; return Int(bytes()[min(mask.height - 1, Int((1 - y) * Double(mask.height))) * mask.width + Int(x * Double(mask.width))]) }
        window.makeKeyAndOrderFront(nil)

        // Brush
        let first = share()
        click(0.85, 0.9)
        check("a click with the brush", at(0.85, 0.9) == 255 && at(0.85, 0.82) == 0 && painting.canUndo, String(format: "(%.3f → %.3f)", first, share()))
        click(0.85, 0.9, [.option])
        check("Option takes away", at(0.85, 0.9) == 0)
        click(0.85, 0.9)
        click(0.85, 0.9, right: true)
        check("and so does the right button", at(0.85, 0.9) == 0)
        painting.erases = true
        click(0.85, 0.9, right: true)
        check("the other way around as well", at(0.85, 0.9) == 255)
        painting.erases = false
        while painting.canUndo { painting.undo() }
        drag(CGPoint(x: 0.2, y: 0.85), CGPoint(x: 0.8, y: 0.85))
        check("a line", (2...8).allSatisfy { at(Double($0) / 10, 0.85) == 255 })
        shoot("2 brush")
        editor.undo()
        check("one undo takes the whole line away", abs(share() - first) < 0.0001 && !painting.canUndo)

        // Zoom
        func circle(_ zoom: Double) -> Double {
            painting.showAll()
            canvas.setZoom(zoom, at: CGPoint(x: size.width / 2 + w * 0.35, y: size.height / 2 + h * 0.35))
            let before = share()
            click(0.85, 0.85)
            let new = share() - before
            painting.undo()
            painting.showAll()
            return new
        }
        let large = circle(1), small = circle(4)
        check("zoomed in, the brush stays as large on the screen", large > 0 && abs(large / small - 16) < 1.5, String(format: "(%.1f times finer)", large / max(small, 1e-9)))
        func key(_ text: String, _ code: UInt16) -> Bool {
            editor.handle(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
        }
        for _ in 0..<9 { _ = key("=", 24) }
        check("⌘+ stops at 800%", painting.zoom == 8)
        shoot("3 zoom")
        check("⌘- and ⌘0", key("-", 27) && painting.zoom < 6 && key("0", 29) && painting.zoom == 1)
        canvas.setZoom(3, at: CGPoint(x: size.width / 2 + w * 0.25, y: size.height / 2))
        canvas.pan(5000, 5000)
        canvas.pan(-20, 0)
        painting.tool = .brush
        click(0.5, 0.5)
        check("after moving far, it moves back at once and paints in view", painting.canUndo)
        painting.undo()
        painting.showAll()

        // Wand
        painting.tool = .wand
        let start = Date()
        click(0.5, 0.92)
        check("the wand", at(0.5, 0.92) == 255 && share() > first, String(format: "(%.0f ms, %.3f → %.3f)", Date().timeIntervalSince(start) * 1000, first, share()))
        shoot("4 wand")
        let near = share()
        painting.undo()
        painting.touching = false
        click(0.5, 0.92)
        check("everywhere is at least as much", share() >= near)
        click(0.5, 0.92, right: true)
        check("the right button takes it away again", at(0.5, 0.92) == 0)
        while painting.canUndo { painting.undo() }

        // Object
        painting.tool = .object
        if let place = ProcessInfo.processInfo.environment["WIDIKO_OBJECT"]?.split(separator: ",").compactMap({ Double($0) }), place.count == 2 {
            click(place[0], place[1], [.option])
            check("Option takes an object away", at(place[0], place[1]) == 0 && painting.note == nil, painting.status)
            click(place[0], place[1])
            check("an object in one click", at(place[0], place[1]) == 255 && painting.origin == .own, String(format: "(%.3f)", share()))
            shoot("5 object")
            click(0.02, 0.97)
            check("no object there: said kindly", painting.note != nil, painting.status)
        } else {
            click(0.5, 0.92)
            check("without an object it says so", painting.note != nil && !painting.canUndo, painting.status)
        }
        shoot("6 no object")
        check("Done waits for the wand and the object", searches > 0 && early == 0 && painting.canFinish, "(\(searches) searches)")

        // Analyse, keep, and what the widget does.
        while painting.canUndo { painting.undo() }
        painting.tool = .brush
        painting.brush = 0.15
        drag(CGPoint(x: 0.3, y: 0.55), CGPoint(x: 0.7, y: 0.55))
        let mine = share()
        painting.analyse()
        check("analyse", abs(share() - first) < 0.0001 && painting.origin == .found)
        painting.undo()
        check("undo brings your painting back", abs(share() - mine) < 0.0001)
        check("Escape does not throw it away", { _ = editor.handle(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!); return editor.front != nil }())
        editor.finishFront()
        wait(1.5)
        check("kept, and the widget stands behind it", editor.front == nil && store.widget(id)?.isBehind == true && Wallpaper.shared.canHide(on: store.document.widgets[0].screen) && Wallpaper.shared.sky(for: store.document.widgets[0]) != nil)
        shoot("7 desktop")
        Snapshots.capture(Desktop.shared.panel(id)?.contentView, folder.appendingPathComponent("8 widget.png"))
        editor.paintFront(for: id)
        if let again = editor.front {
            _ = wait(until: { again.isReady })
            check("opened again, it is still there", again.origin == .own && !again.isChanged)
            shoot("9 again")
            again.analyse()
            window.setContentSize(NSSize(width: 920, height: 640))
            again.tool = .wand
            AppSettings.shared.change { $0.uiAppearance = .light; $0.language = "nl" }
            shoot("10 small")
            window.performClose(nil)
            wait(1.5)
            check("closing the window keeps it too", editor.front == nil && Wallpaper.shared.source(on: NSScreen.screens[0].key)?.url.flatMap(Fronts.own) == nil)
        }
        print(failed == 0 ? "All good" : "\(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
#endif
#endif
