#if DEBUG
import AppKit

/// `--music-test <folder>`: every music widget on the desktop with a player that is not real. Clicks its buttons, looks what moves, and what that costs.
enum MusicTest {
    private static var failed = 0

    private static func check(_ name: String, _ good: Bool, _ detail: String = "") {
        if !good { failed += 1 }
        print(good ? "ok    " : "FAILED", name, detail)
        fflush(stdout)
    }

    private static func processor() -> Double {
        var use = rusage()
        getrusage(RUSAGE_SELF, &use)
        return Double(use.ru_utime.tv_sec + use.ru_stime.tv_sec) + Double(use.ru_utime.tv_usec + use.ru_stime.tv_usec) / 1e6
    }

    static func run(_ folder: URL) {
        guard ProcessInfo.processInfo.environment["WIDIKO_HOME"] != nil else { print("Set WIDIKO_HOME first"); exit(1) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = Store.shared, music = Music.shared, lock = NSLock()
        var asked: [String] = [], answer = ""
        func said() -> [String] { lock.lock(); defer { lock.unlock() }; return asked }
        Music.answers = { lines in
            lock.lock(); defer { lock.unlock() }
            if lines.count == 3 { asked.append(lines[1]); return ("", nil) }
            return (answer, nil)
        }
        func reply(_ state: String, _ place: Int) { lock.lock(); answer = "\(state)\nA long name of a song that does not fit\nSomeone\nAn album\nspotify:track:1\ndetails\n\(place)\n300\n40\ntrue\nfalse"; lock.unlock() }
        reply("playing", 100)
        music.readCover = { _, _ in .picture(Art.sample.image) }
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func play(_ state: String, _ place: Double) {
            reply(state.lowercased(), Int(place))
            music.hear(["Player State": state, "Name": "A long name of a song that does not fit", "Artist": "Someone", "Album": "An album", "Duration": NSNumber(value: 300_000), "Playback Position": NSNumber(value: place)], .spotify)
        }
        let names = Presets.all.filter { $0.category == .music }.map(\.id)
        store.change { document in
            document.widgets = names.enumerated().map { index, name in
                var widget = Presets.widget(name)
                if name == "Large player" { for index in widget.elements.indices { widget.elements[index].coverGlow = 1 } }
                (widget.centerX, widget.centerY) = (0.12 + Double(index % 5) * 0.19, 0.25 + Double(index / 5) * 0.5)
                return widget
            }
        }
        wait(1)
        play("Playing", 100)
        wait(3)
        let widgets = store.document.widgets
        func widget(_ name: String) -> Widget { widgets.first { $0.preset == name }! }
        func shoot(_ name: String, _ moment: String) -> Data {
            let file = folder.appendingPathComponent("\(name) \(moment).png")
            Snapshots.capture(Desktop.shared.panel(widget(name).id)?.contentView, file)
            return (try? Data(contentsOf: file)) ?? Data()
        }
        check("the player told everything", music.states[.spotify] == PlayerState(volume: 40, shuffles: true, repeats: false) && music.clocks[.spotify].map { abs($0.now() - 103) < 2 } == true && music.behind[.spotify] != nil)
        let first = Dictionary(uniqueKeysWithValues: names.map { ($0, shoot($0, "1")) })
        wait(1.3)
        check("a record turns and waves move", ["Turning record", "Sound waves"].allSatisfy { first[$0] != shoot($0, "2") })
        check("a widget without movement stands still", first["Song in a line"] == shoot("Song in a line", "2"))
        var from = processor()
        wait(10)
        let playing = (processor() - from) * 10
        check("ten widgets while a song plays", playing < 12, String(format: "(%.1f%% of one core)", playing))
        play("Paused", 120)
        wait(2)
        let still = shoot("Turning record", "3"), waves = shoot("Sound waves", "3")
        wait(1.3)
        check("paused: everything stands still", still == shoot("Turning record", "4") && waves == shoot("Sound waves", "4") && music.clocks[.spotify]?.now() == 120)
        from = processor()
        wait(10)
        let paused = (processor() - from) * 10
        check("ten widgets while nothing plays", paused < 2, String(format: "(%.1f%% of one core)", paused))

        /// Clicks in the middle of a part, or at a place in it from 0 to 1.
        func click(_ name: String, _ song: SongPart, _ across: Double) {
            let widget = widget(name)
            guard let part = widget.elements.first(where: { $0.song == song }), let panel = Desktop.shared.panel(widget.id), let view = panel.contentView else { return check("there is a \(song)", false) }
            let k = widget.scale, left = (view.bounds.width - widget.width * k) / 2, top = (view.bounds.height - widget.height * k) / 2
            let height = song == .progress && part.showsValue ? part.height * 0.2 : part.height / 2
            let place = NSPoint(x: left + (part.x + part.width * across) * k, y: view.bounds.height - top - (part.y + height) * k)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.sendEvent(event) }
                wait(0.12)
            }
            wait(0.5)
        }
        for (across, wish) in [(0.08, "set shuffling to not shuffling"), (0.29, "previous track"), (0.5, "playpause"), (0.71, "next track"), (0.92, "set repeating to not repeating")] {
            let before = said().count
            click("Large player", .buttons, across)
            check("button: \(wish)", said().count == before + 1 && said().last == wish, said().last ?? "")
        }
        click("Large player", .progress, 0.5)
        check("click on the line of the song", said().last.map { $0.hasPrefix("set player position to 1") } == true, said().last ?? "")
        click("Dreamy player", .volume, 0.5)
        check("click on the volume", said().last.map { $0.hasPrefix("set sound volume to ") } == true, said().last ?? "")
        let before = said().count
        click("Large player", .cover, 0.5)
        check("a click on the cover does nothing", said().count == before)

        // Someone impatient.
        from = processor()
        for index in 0..<300 { play(index % 2 == 0 ? "Playing" : "Paused", Double(index)); if index % 10 == 0 { wait(0.01) } }
        wait(1.5)
        check("three hundred times play and pause", music.clocks[.spotify].map { $0.length == 300 && !$0.isPlaying } == true, String(format: "(%.1f s of work)", processor() - from))
        // Everything split, and back.
        let editor = Editor.shared
        editor.widgetID = widget("Music").id
        editor.splitMusic(widget("Music").elements[0])
        check("split into loose parts", editor.widget?.elements.map(\.song) == [.cover, .title, .artist, .buttons])
        wait(1)
        _ = shoot("Music", "split")
        store.undo()
        check("and undone at once", editor.widget?.elements.count == 1)
        print(failed == 0 ? "All good" : "\(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
#endif
