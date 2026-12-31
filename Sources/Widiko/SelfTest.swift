#if DEBUG
import AppKit
import SwiftUI

/// `Widiko --self-test`: checks the parts that must never go wrong. Works in a temporary folder.
enum SelfTest {
    private static var failures = 0

    static func check(_ name: String, _ ok: Bool) {
        print(ok ? "ok    " : "FAILED", name)
        if !ok { failures += 1 }
    }

    private static func photos(_ folder: URL) {
        var album = Element(.image)
        album.photos = ["a", "", "b", "c", "d", "e"]
        check("an album keeps its order", album.image == "a" && album.more == ["b", "c", "d", "e"] && (0..<7).map { Album.index(album, turn: $0) } == [0, 1, 2, 3, 4, 0, 1] && Album.index(album, turn: -1) == 4)
        album.shuffles = true
        let mixed = (-50..<100).map { Album.index(album, turn: $0) }
        check("mixed photos: all in every round, never twice in a row", zip(mixed, mixed.dropFirst()).allSatisfy { $0 != $1 } && stride(from: 0, to: 150, by: 5).allSatisfy { Set(mixed[$0..<$0 + 5]).count == 5 } && Set(stride(from: 0, to: 150, by: 5).map { Array(mixed[$0..<$0 + 5]) }).count > 10)
        album.interval = 86_400
        let zone = TimeZone(secondsFromGMT: 7200)!, midnight = Date(timeIntervalSinceReferenceDate: 800 * 86_400 - 7200)
        check("a new day, a new photo", Album.turn(album, midnight, zone: zone) == Album.turn(album, midnight.addingTimeInterval(-1), zone: zone) + 1)

        let gif = folder.appendingPathComponent("test.gif")
        func write(_ delays: [Double]) {
            guard let target = CGImageDestinationCreateWithURL(gif as CFURL, "com.compuserve.gif" as CFString, delays.count, nil) else { return }
            for (index, delay) in delays.enumerated() {
                let context = CGContext(data: nil, width: 300, height: 150, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.setFillColor(NSColor(hue: Double(index) / 10, saturation: 1, brightness: 1, alpha: 1).cgColor)
                context.fill(CGRect(x: 0, y: 0, width: 300, height: 150))
                CGImageDestinationAddImage(target, context.makeImage()!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: delay]] as CFDictionary)
            }
            CGImageDestinationFinalize(target)
        }
        write([0.2, 0.5, 0])
        let frames = MovingPicture.Frames.read(gif, 160)
        check("a GIF keeps its pictures and times", frames?.pictures.count == 3 && frames?.pictures[0].width == 160 && frames?.pictures[0].height == 80 && abs((frames?.length ?? 0) - 0.8) < 0.001 && abs((frames?.starts[2] ?? 0) - 0.7) < 0.001)
        check("a broken GIF does no harm", { try? Data("GIF89a nonsense".utf8).write(to: gif); return MovingPicture.Frames.read(gif, 160) == nil && Images.add(gif) == nil }())

        // Copies nobody uses go away; everything else stays.
        let images = folder.appendingPathComponent("Images"), used = UUID().uuidString + ".jpg", kept = UUID().uuidString + ".png", old = UUID().uuidString + ".jpg"
        try? FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        for name in [used, kept, old, "mine.jpg"] { try? Data().write(to: images.appendingPathComponent(name)) }
        try? Data(#"{"image":"\#(used)"}"#.utf8).write(to: folder.appendingPathComponent("widgets.json"))
        let copy = folder.appendingPathComponent("widgets-damaged-1.json")
        try? Data(#"{ half \#(kept)"#.utf8).write(to: copy)
        func left() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: images.path)) ?? []) }
        Images.prune(in: folder)
        check("new photos are never cleaned up", left().count == 4)
        Images.prune(in: folder, olderThan: -1)
        check("only photos that nobody uses are cleaned up", left() == [used, kept, "mine.jpg"])
        try? FileManager.default.removeItem(at: copy)

        let sky = WallpaperSky(mask: NSImage(size: CGSize(width: 2000, height: 1000)))
        let place = sky.place(from: CGRect(x: 600, y: 700, width: 200, height: 100), on: CGRect(x: 500, y: 0, width: 1000, height: 1000), 0.5)
        check("the landscape is in the same place as the wallpaper", place.frame == CGRect(x: -300, y: -100, width: 1000, height: 500))
        fits(sky)
    }

    /// Velieko can zoom in on a wallpaper and move it; then everything here has to look at the same part.
    private static func fits(_ sky: WallpaperSky) {
        let screen = CGRect(x: 500, y: 0, width: 1000, height: 1000), widget = CGRect(x: 600, y: 700, width: 200, height: 100), usual = WallpaperFit()
        func near(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height) < 0.001 }
        check("a wallpaper without zoom fills the screen from its middle", usual.isStandard && near(usual.seen(of: 2, on: 1), CGRect(x: 0.25, y: 0, width: 0.5, height: 1)) && near(usual.frame(of: 2, in: screen), CGRect(x: 0, y: 0, width: 2000, height: 1000)))
        let corner = WallpaperFit(zoom: 2, x: 1, y: 1)
        check("zoomed in on the upper right corner", near(corner.seen(of: 2, on: 1), CGRect(x: 0.75, y: 0.5, width: 0.25, height: 0.5)) && near(corner.frame(of: 2, in: screen), CGRect(x: -2500, y: -1000, width: 4000, height: 2000)))
        // Next to nothing moved gives next to the same place: both ways of counting agree.
        check("the landscape moves along with the wallpaper", near(sky.place(from: widget, on: screen, 0.5, WallpaperFit(zoom: 1, x: 0.5000001)).frame, sky.place(from: widget, on: screen, 0.5).frame)
            && near(sky.place(from: widget, on: screen, 0.5, corner).frame, CGRect(x: -1550, y: -100, width: 2000, height: 1000))
            && near(sky.place(from: widget, on: screen, 0.5, WallpaperFit(zoom: 2, x: 0, y: 0)).frame, CGRect(x: -50, y: -600, width: 2000, height: 1000)))
        check("nothing breaks without a size", usual.seen(of: 0, on: 1).width == 1 && corner.frame(of: 2, in: .zero) == .zero && WallpaperFit(zoom: .nan, x: .infinity, y: -.infinity).isStandard)

        // Left red, right green, and a blue strip along the top.
        let context = Fronts.canvas(400, 200)!
        for (colour, part) in [(NSColor.red, CGRect(x: 0, y: 0, width: 200, height: 200)), (.green, CGRect(x: 200, y: 0, width: 200, height: 200)), (.blue, CGRect(x: 0, y: 150, width: 400, height: 50))] {
            context.setFillColor(colour.cgColor)
            context.fill(part)
        }
        let whole = context.makeImage()!
        /// The strongest colour somewhere, counted from the top left corner.
        func colour(_ image: CGImage, _ x: Int, _ y: Int) -> String {
            let one = Fronts.canvas(1, 1)!
            one.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
            let bytes = one.data!.assumingMemoryBound(to: UInt8.self)
            return bytes[0] > 200 ? "red" : bytes[1] > 200 ? "green" : bytes[2] > 200 ? "blue" : "?"
        }
        let top = corner.cut(whole, for: 1, 1920), bottom = WallpaperFit(zoom: 2, x: 0, y: 0).cut(whole, for: 1, 50)
        check("only the part that is seen is looked at", top.width == 100 && top.height == 100 && colour(top, 50, 10) == "blue" && colour(top, 50, 80) == "green"
            && bottom.width == 50 && bottom.height == 50 && colour(bottom, 25, 5) == "red" && colour(bottom, 25, 45) == "red" && usual.cut(whole, for: 1, 50) === whole)

        func read(_ fits: String, perScreen: Bool = false) -> Velieko? {
            try? JSONDecoder().decode(Velieko.self, from: Data(#"{"target":"both","mode":"video","selectedVideoID":"A","playlist":[{"id":"A","path":"/x/a.mp4"}],"perDisplay":\#(perScreen),"screenAssignments":{"two":"template:foto-forest"},"fits":\#(fits)}"#.utf8))
        }
        let list = #"{"one|A":{"zoom":2,"x":0.1,"y":0.9},"two|A":{"zoom":1.5},"two|template:foto-forest":{"zoom":9,"x":-4,"y":"high"}}"#
        check("Velieko's zoom is found by screen and wallpaper", read(list)?.fit(for: "one") == WallpaperFit(zoom: 2, x: 0.1, y: 0.9) && read(list)?.fit(for: "two") == WallpaperFit(zoom: 1.5) && read(list)?.fit(for: "three").isStandard == true
            && read(list, perScreen: true)?.fit(for: "two") == WallpaperFit(zoom: 3, x: 0))
        check("a damaged zoom does not hide the wallpaper", ["null", "7", #"["a"]"#, #"{"one|A":3}"#, #"{"one|A":null}"#].allSatisfy {
            read($0)?.fit(for: "one").isStandard == true && read($0)?.source(for: "one", resources: URL(fileURLWithPath: "/r")) == .video(URL(fileURLWithPath: "/x/a.mp4"), 0, 0)
        })
    }

    private static func clock() {
        var old = VeliekoClock()
        old.fadesTo = "#112233"
        var new = old
        (new.fadesTo, new.size, new.kind) = (nil, 0.3, "words")
        let patch = VeliekoClock.patch(from: old, to: new)
        check("Velieko hears only what changed", Set(patch.keys) == ["fadesTo", "size", "kind"] && patch["fadesTo"] is NSNull && patch["size"] as? Double == 0.3 && VeliekoClock.patch(from: new, to: new).isEmpty)
        VeliekoClock.language = "en"
        let sunday = Date(timeIntervalSince1970: 1_798_372_800)
        check("Velieko's date is there in every language and form", ["full", "short", "numbers", "weekday"].allSatisfy { form in
            var clock = VeliekoClock()
            clock.dateForm = form
            return ["en", "nl"].allSatisfy { VeliekoClock.language = $0; return VeliekoDrawing.date(clock, sunday).count > 4 }
        } && VeliekoDrawing.words(10, 48, "en") == ["Ten to", "eleven"])
        let screen = CGSize(width: 1600, height: 1000)
        check("Velieko's clock has a place in every form", ["digital", "stacked", "hands", "numbers", "words"].allSatisfy { kind in
            ["above", "below", "own"].allSatisfy { place in
                var clock = VeliekoClock()
                (clock.kind, clock.datePlace, clock.size) = (kind, place, 0.5)
                let whole = clock.whole(in: screen)
                // The largest one with a date is a bit too high, in Velieko as well.
                return CGRect(origin: .zero, size: screen).insetBy(dx: -1, dy: -110).contains(whole) && abs(whole.midX - 800) < 1
            }
        })
    }

    static func run() -> Bool {
        // So the last line is there when a check stops the app.
        setlinebuf(stdout)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("widiko-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        if CommandLine.arguments.contains("letters") { typography(folder); return failures == 0 }
        let file = folder.appendingPathComponent("widgets.json")
        func write(_ text: String) { try? Data(text.utf8).write(to: file) }
        func files(_ part: String) -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.contains(part) }.count }

        let store = Store(folder: folder)
        check("a new folder is a first start", store.isFirstStart)
        let presets = Presets.all.map(\.widget)
        store.change { $0.widgets = presets }
        store.saveNow()
        let again = Store(folder: folder)
        check("everything is the same after saving and loading", again.document == store.document && !again.isFirstStart)

        let id = store.document.widgets[0].id
        for width in [200.0, 210, 220] { store.changeWidget(id, group: "width") { $0.width = width } }
        store.undo()
        check("one slide of a slider is undone in one go", store.widget(id)?.width == presets[0].width)
        store.redo()
        check("redo", store.widget(id)?.width == 220)
        store.undo(); store.undo()
        check("undo back to the beginning", store.document.widgets.isEmpty && !store.canUndo)

        write(#"{"widgets":[{"name":"Old","elements":[{"kind":"time"}],"scale":99,"width":-5}],"later":1}"#)
        let old = Store(folder: folder).document.widgets.first
        check("missing settings get defaults", old?.elements.first?.fontSize == 24 && old?.backdrop == Backdrop())
        check("impossible sizes are corrected", old?.scale == Widget.scales.upperBound && old?.width == 20)

        write("{ half a fi")
        let damaged = Store(folder: folder)
        check("a damaged file is kept and reported", damaged.message != nil && files("damaged") == 1 && !damaged.isFirstStart)
        write(#"{"widgets":[{"name":"A","elements":[{"kind":"time"},{"kind":"hologram"}]},7,{"name":"B","elements":[]}]}"#)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("widgets-damaged-\(Int(Date().timeIntervalSince1970)).json"))
        let partly = Store(folder: folder)
        check("one unknown part does not take the other widgets away", partly.document.widgets.map(\.name) == ["A", "B"] && partly.document.widgets.first?.elements.count == 1 && partly.message != nil && files("damaged") >= 1)
        write(#"{"schema":99,"widgets":[]}"#)
        _ = Store(folder: folder)
        check("a copy of a newer file is kept", files("newer") == 1)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        // 1 February 2027 is a Monday: exactly four full weeks.
        let february = Month(calendar.date(from: DateComponents(year: 2027, month: 2, day: 9))!, calendar: calendar)
        check("February 2027 has four rows", february.weeks.count == 4 && february.weeks[0][0] == 1 && february.weeks[3][6] == 28 && february.today == 9)
        calendar.firstWeekday = 1
        check("weeks starting on Sunday", Month(calendar.date(from: DateComponents(year: 2027, month: 2, day: 9))!, calendar: calendar).weeks[0][1] == 1)

        check("colours survive", NSColor(hex: "#12AB34CD").hex == "#12AB34CD" && NSColor(hex: "#12AB34").hex == "#12AB34FF")
        check("every theme has its own name", Set(Theme.all.map(\.title)).count == Theme.all.count)

        var widget = Widget(name: "")
        if let screen = NSScreen.main {
            widget.screen = screen.key
            let place = CGRect(x: screen.frame.minX + 100, y: screen.frame.minY + 200, width: 170, height: 170)
            Desktop.place(&widget, at: place)
            check("a widget comes back where it was put", Desktop.frame(of: widget) == place)
        }

        var quiet = Preferences()
        (quiet.showsMenuIcon, quiet.checksForUpdates, quiet.knowsBasics, quiet.showsGuests) = (false, false, true, false)
        check("settings of the app are saved", (try? JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(quiet))) == quiet && Preferences().showsMenuIcon)
        let look = try? JSONDecoder().decode(Preferences.self, from: Data(#"{"uiTheme":"space","uiLook":{"corners":99,"letters":"unknown"}}"#.utf8))
        check("a look with odd values is repaired", look?.uiTheme == .space && look?.uiLook.corners == 24 && look?.uiLook.letters == .standard)
        let velieko = try? JSONDecoder().decode(Velieko.self, from: Data(#"{"target":"both","mode":"video","selectedVideoID":"A","playlist":[{"id":"A","path":"/x/a.mp4"}],"perDisplay":true,"screenAssignments":{"two":"template:foto-forest","off":"off"}}"#.utf8))
        let place = URL(fileURLWithPath: "/r")
        check("Velieko's wallpaper is found", velieko?.source(for: "one", resources: place) == .video(URL(fileURLWithPath: "/x/a.mp4"), 0, 0)
            && velieko?.source(for: "two", resources: place) == .picture(place.appendingPathComponent("FreeImages/photo-forest.jpg"))
            && velieko?.source(for: "off", resources: place) == nil)

        func found(_ query: String, _ category: Category? = nil) -> [String] { Search.presets(query, category).map(\.id) }
        check("search finds words in both languages", found("kerst") == ["Days until Christmas"] && found("christmas") == found("kerst") && found("accu") == ["Battery"])
        check("search ignores capitals, accents and order", found("KLÓK foto") == ["Photo with clock"] && found("foto klok") == found("klok foto"))
        check("search with nonsense finds nothing", found("xqzw").isEmpty)
        check("every category has widgets", Category.allCases.allSatisfy { found("", $0).count >= 4 })
        check("every preset is in one category, with its own name", Set(Presets.all.map(\.id)).count == Presets.all.count && Presets.all.filter { $0.category == nil }.count == 1)
        check("ready-made widgets are recognised by their content", Presets.all.allSatisfy { $0.category == nil || Category.of($0.widget).contains($0.category!) })
        for preset in Presets.all {
            for part in preset.widget.elements where part.kind == .symbol && NSImage(systemSymbolName: part.symbol, accessibilityDescription: nil) == nil { check("symbol \(part.symbol)", false) }
            let inside = CGRect(x: 0, y: 0, width: preset.widget.width, height: preset.widget.height)
            if !preset.widget.elements.allSatisfy({ inside.contains($0.frame) }) { check("\(preset.id) stays inside its widget", false) }
        }
        for code in 0...99 where NSImage(systemSymbolName: Forecast.symbol(code), accessibilityDescription: nil) == nil { check("weather symbol \(code)", false) }

        func moment(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
        var count = Element(.countdown)
        count.moment = moment(2020, 12, 25)
        check("days since", Countdown.days(count, now: moment(2020, 12, 27, 13), calendar: calendar) == -2)
        count.yearly = true
        check("days until, every year", Countdown.days(count, now: moment(2026, 12, 21, 23), calendar: calendar) == 4 && Countdown.days(count, now: moment(2026, 12, 26), calendar: calendar) == 364)
        check("zero on the day itself", Countdown.days(count, now: moment(2026, 12, 25, 18), calendar: calendar) == 0)
        count.moment = moment(2020, 12, 25, 9)
        count.countStyle = .full
        func left(_ day: Int, _ hour: Int) -> String { Countdown.text(count, now: moment(2026, 12, day, hour), calendar: calendar) }
        check("on the day itself it counts to the moment, then stays at zero", left(24, 8) == L("%lldd %lldh %lldm", 1, 1, 0) && left(25, 0) == L("%lldd %lldh %lldm", 0, 9, 0) && left(25, 8) == L("%lldd %lldh %lldm", 0, 1, 0) && [9, 10, 23].allSatisfy { left(25, $0) == L("%lldd %lldh %lldm", 0, 0, 0) })
        check("and is zero days all that day", [0, 8, 9, 23].allSatisfy { Countdown.days(count, now: moment(2026, 12, 25, $0), calendar: calendar) == 0 })
        check("half of the year", abs((StatKind.year.passed(moment(2026, 7, 2, 12), calendar: calendar) ?? 0) - 0.5) < 0.001)
        // Known full moon: 21 January 2000 (04:41 GMT); new moon: 12 August 2026 (17:37 GMT, solar eclipse).
        check("the moon", abs(Moon(moment(2000, 1, 21, 5)).phase - 0.5) < 0.03 && Moon(moment(2026, 8, 12, 18)).light < 0.02)

        let answer = #"{"utc_offset_seconds":3600,"current":{"temperature_2m":-0.4,"apparent_temperature":-4,"relative_humidity_2m":88,"weather_code":71,"is_day":0,"wind_speed_10m":12.3},"daily":{"time":[1766275200,1766361600],"weather_code":[71,null],"temperature_2m_max":[1.2,3],"temperature_2m_min":[-3.6,0],"precipitation_probability_max":[null,10],"sunrise":[1766303000,0],"sunset":[1766331000,0]}}"#
        let weather = (try? JSONDecoder().decode(Weather.Answer.self, from: Data(answer.utf8)))?.forecast(Place(name: "Test", latitude: 1, longitude: 2), metric: true)
        check("weather with missing parts", weather?.days.count == 1 && weather?.text(.temperature) == "0°" && weather?.text(.rain) == "–" && weather?.text(.highLow) == "↑1° ↓-4°")

        // Known moments: new moon and eclipse of 8 April 2024 (18:21 GMT), full moon of 28 August 2026 (04:18), first quarter of 18 January 2024 (03:53).
        for (time, phase, before) in [(1_712_600_460.0, 0.0, 0.75), (1_787_890_680.0, 0.5, 0.25), (1_705_549_980.0, 0.25, 0.0)] {
            let moon = Moon(Date(timeIntervalSince1970: time - 3600)), after = Moon(Date(timeIntervalSince1970: time + 3600))
            check("the moon reaches phase \(phase) on the minute", moon.next.phase == phase && abs(moon.next.date.timeIntervalSince1970 - time) < 600 && moon.phase > before && abs(after.phase - phase) < 0.01)
        }
        check("the moon goes on without a jump", (0..<3000).allSatisfy { step in
            let a = Moon(Date(timeIntervalSince1970: 1_798_000_000 + Double(step) * 7200)).phase, b = Moon(Date(timeIntervalSince1970: 1_798_000_000 + Double(step + 1) * 7200)).phase
            return a >= 0 && a < 1 && (b > a ? b - a : b + 1 - a) < 0.005
        })
        func moonLine(_ days: Double) -> String { Moon(Date(timeIntervalSince1970: 1_787_890_680 + days * 86400)).withNext(calendar) }
        check("counts down to the next phase", moonLine(-5) == L("Waxing moon") + "\n" + L("%@ in %lld days", L("Full moon"), 5) && moonLine(-1) == L("Waxing moon") + "\n" + L("%@ tomorrow", L("Full moon")))
        check("on the day itself it has its name, and counts to the one after", [-0.05, 0.05].allSatisfy { moonLine($0).hasPrefix(L("Full moon") + "\n" + L("Last quarter")) } && moonLine(1.2).hasPrefix(L("Waning moon")))
        let sunny = (0..<3).map { i in Forecast.Day(date: Date(timeIntervalSince1970: Double(i) * 86400), code: 0, high: 1, low: 0, rain: nil, sunrise: Date(timeIntervalSince1970: Double(i) * 86400 + 8 * 3600), sunset: Date(timeIntervalSince1970: Double(i) * 86400 + 16 * 3600)) }
        func sun(_ hours: Double) -> SunPath? { SunPath(sunny, now: Date(timeIntervalSince1970: hours * 3600)) }
        check("the sun moves through the day", sun(8)?.progress == 0 && sun(12)?.progress == 0.5 && sun(14)?.words == L("%@ of light left", L("%lldh %lldm", 2, 0)) && sun(15.5)?.words == L("%@ of light left", L("%lld min", 30)))
        check("the moon through the night, also before the first and after the last day", sun(16)?.isDay == false && sun(24)?.progress == 0.5 && sun(4)?.progress == 0.75 && sun(66)?.isDay == false && sun(80) == nil && sun(18)?.from == sunny[0].sunset && sun(18)?.to == sunny[1].sunrise)
        let arc = Presets.widget("Path of the sun")
        var clear = arc
        clear.setSky(false, arc.elements[0].id)
        check("the sky hides the background, without it the words follow the theme", arc.cover(Theme()) != nil && clear.cover(Theme()) == nil && clear.elements.dropFirst().allSatisfy { $0.color == Tint(.text) })
        clear.setSky(true, arc.elements[0].id)
        check("and back", clear == arc)
        check("where the sun does not rise there is no path", SunPath([Forecast.Day(date: Date(), code: 0, high: 1, low: 0, rain: nil, sunrise: nil, sunset: nil)], now: Date()) == nil && SunPath([], now: Date()) == nil)

        for theme in Theme.all {
            check("white text can be read on the colourful style of \(theme.id)", [theme.accent, theme.accent2].allSatisfy { WidgetStyle.contrastWithWhite(NSColor(hex: WidgetStyle.deep($0))) >= 4.4 })
        }
        check("a style can be chosen twice, and glass brings a widget back", Presets.all.map(\.widget).allSatisfy { widget in
            WidgetStyle.allCases.allSatisfy { let once = $0.applied(to: widget, Theme()); return $0.applied(to: once, Theme()) == once }
        } && WidgetStyle.glass.applied(to: WidgetStyle.colour.applied(to: Presets.widget("System"), Theme()), Theme()).backdrop.glass)
        var changed = Presets.widget("Habits")
        changed.elements[1].text = "Piano"; changed.elements[1].x = 99; changed.backdrop.cornerRadius = 3
        let restored = changed.restored()
        check("the original design comes back, with your own words", restored?.backdrop == Presets.widget("Habits").backdrop && restored?.elements[1].x == 20 && restored?.elements[1].text == "Piano" && restored?.elements[1].id == changed.elements[1].id)
        let sizes = Set(Presets.all.filter { $0.widget.backdrop.shape != .none }.map { "\(Int($0.widget.width))x\(Int($0.widget.height))" })
        print("      sizes:", sizes.sorted().joined(separator: " "))

        // Every setting that can be changed has to be saved: change them all, and compare.
        var full = Presets.widget("Month calendar")
        var part = Element(.calendar)
        (part.color3, part.box, part.before, part.after, part.pattern, part.part) = (Tint(.muted), Tint(.accent), "a", "b", "d MMM", .hours)
        (part.boxOpacity, part.boxRadius, part.boxPadding, part.shadowColor, part.handWidth) = (0.5, 3, 7, Tint(.accent2), 2)
        (part.showsWeekdays, part.showsWeekNumbers, part.todayMark, part.weekStart, part.dayCount) = (false, true, .ring, .sunday, 7)
        part.showsNext = true
        (part.showsLow, part.showsRain, part.showsWhen, part.rowSpace, part.focusName, part.breakName) = (false, true, false, 2, "x", "y")
        (part.showsIcon, part.tick, part.swatchSize, part.iconSize, part.labelBeside) = (false, "star.fill", 2, 0.5, true)
        (part.angle, part.shadowSize, part.shadowStrength, part.lineSpacing, part.border, part.borderWidth) = (9, 9, 0.9, 9, Tint(.accent), 9)
        (part.face, part.natural, part.openRing, part.roundEnds, part.trackOpacity, part.segments) = (.hours, true, true, false, 0.9, 9)
        (part.showsValue, part.showsTitle, part.fadesWeekend, part.showsDays, part.showsStreak) = (false, false, true, false, false)
        (part.blur, part.saturation, part.brightness, part.sound, part.goesOn) = (9, 0.9, 0.3, "Ping", true)
        (part.more, part.interval, part.shuffles, part.fades, part.turnsOnClick, part.speed) = (["a.jpg"], 60, true, false, true, 2)
        (part.coverFills, part.coverShade, part.coverColours, part.song, part.coverLook, part.spins) = (true, 0.6, .dark, .waves, .record, false)
        (part.buttonLook, part.buttonSet, part.endIcons, part.showsKnob, part.waveLook, part.waveCount) = (.ring, .five, true, false, .bars, 9)
        (full.isBehind, full.isLifted, full.folder, full.stack) = (true, true, UUID(), Stack())
        full.stack?.every = 30
        full.stack?.showsDots = false
        part.folderLook = .nine
        (full.elements, full.opacity, full.click, full.theme) = ([part], 0.5, Click(.website, "example.com"), Theme.all[2])
        (full.backdrop.corners, full.backdrop.image, full.backdrop.imageBlur, full.backdrop.imageDim) = ([true, false, true, false], "x.jpg", 3, 0.4)
        (full.backdrop.shadowColor, full.backdrop.shape, full.backdrop.angle, full.backdrop.shadowSize, full.backdrop.shadowStrength, full.backdrop.edge) = (Tint(.accent), .cut, 9, 9, 0.9, 0.3)
        let reread = (try? JSONEncoder().encode(full)).flatMap { try? JSONDecoder().decode(Widget.self, from: $0) }
        check("every new setting is saved", reread == full)
        let plain = Mirror(reflecting: Element(.calendar)).children, set = Mirror(reflecting: part).children
        print("      settings of one part:", plain.count, "changed in this test:", zip(plain, set).filter { "\($0.value)" != "\($1.value)" }.count)
        var own = Element(.date)
        (own.dateFormat, own.pattern) = ("custom", "yyyy")
        check("your own notation of a date", ["2027", "٢٠٢٧"].contains(Formats.date(moment(2027, 6, 1), own)))
        check("week numbers", Month(moment(2027, 2, 9), calendar: { var c = calendar; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4; return c }()).weekNumbers == [5, 6, 7, 8])

        photos(folder)
        clock()
        check("versions are compared as numbers", Updater.isNewer("0.10.0", than: "0.9.2") && !Updater.isNewer("0.1.0", than: "0.1.0") && !Updater.isNewer("0.0.9", than: "0.1.0"))
        let ours = "https://github.com/\(AppInfo.repository)/releases/download/v0.2.0/Widiko.dmg"
        func offer(_ url: String, _ digest: String, _ tag: String = "v0.2.0", size: Int = 1000) -> Updater.Release? { Updater.release(from: Data(#"{"tag_name":"\#(tag)","assets":[{"name":"Widiko.dmg","browser_download_url":"\#(url)","digest":"\#(digest)","size":\#(size)}]}"#.utf8)) }
        check("only a complete and safe update is accepted", offer(ours, "sha256:ab")?.version == "0.2.0" && offer(ours.replacingOccurrences(of: "https", with: "http"), "sha256:ab") == nil && offer(ours, "") == nil)
        check("an update only comes from Widiko itself", ["https://x/a.dmg", "https://github.com/other/Widiko/releases/download/v9/Widiko.dmg", "https://github.com.evil.com/catelixs/Widiko/releases/download/a/Widiko.dmg", "https://github.com/catelixs/Widiko/releases/download/../../../../x/Widiko.dmg", "https://a@github.com/catelixs/Widiko/releases/download/a/Widiko.dmg"].allSatisfy { offer($0, "sha256:ab") == nil })
        check("no update that is too large or has a strange number", offer(ours, "sha256:ab", size: 1 << 30) == nil && offer(ours, "sha256:ab", "v9 <b>") == nil && offer(ours, "sha256:ab", "") == nil)
        // Signed by someone else, or by nobody: with the right name it is still not an update.
        let stranger = folder.appendingPathComponent("Stranger.app"), calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app"), sign = Process()
        try? FileManager.default.copyItem(at: calculator, to: stranger)
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--deep", "--sign", "-", "--identifier", AppInfo.bundleID, stranger.path]
        sign.standardError = FileHandle.nullDevice
        try? sign.run()
        sign.waitUntilExit()
        check("an update signed by someone else is refused", sign.terminationStatus == 0 && !Updater.isGenuine(stranger) && !Updater.isGenuine(calculator))
        try? FileManager.default.removeItem(at: stranger)
        let rest = folder.appendingPathComponent("rest", isDirectory: true), files = FileManager.default
        try? files.createDirectory(at: rest.appendingPathComponent("Widiko-Update-1/disk"), withIntermediateDirectories: true)
        for name in ["widiko-\(UUID()).image", "widiko-\(UUID()).gif", "widiko-cover-1", "widgets.json.sb-0b8a9423-2XX5QG", "widgets.json", "widiko-notes.txt", "other.image"] { try? Data("x".utf8).write(to: rest.appendingPathComponent(name)) }
        Updater.tidy(rest)
        let young = (try? files.contentsOfDirectory(atPath: rest.path).count) ?? 0
        Updater.tidy(rest, olderThan: -10)
        check("what stayed behind is cleaned up, and nothing else", young == 8 && Set((try? files.contentsOfDirectory(atPath: rest.path)) ?? []) == ["widgets.json", "widiko-notes.txt", "other.image"])
        try? files.removeItem(at: rest)

        let live = Live(folder: folder)
        let now = Date(), habit = Element(.habit)
        for back in [1, 2, 4] { live.toggle(Live.day(now, back), habit.id) }
        check("days in a row, today still open", Live.streak(live.days(habit.id), now: now) == 2)
        live.toggle(Live.day(now), habit.id)
        let evening = Calendar.current.date(bySettingHour: 23, minute: 30, second: 0, of: now)!
        func dayAfter(_ hours: Double) -> String { Live.day(Live.habitDay(evening.addingTimeInterval(hours * 3600))) }
        check("a habit is open again the next day, also when it was ticked after midnight", dayAfter(0) == dayAfter(1) && dayAfter(1) != dayAfter(8) && dayAfter(8) == dayAfter(24))
        var amsterdam = Calendar(identifier: .gregorian)
        amsterdam.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        // The nights the clocks change in 2027: 28 March and 31 October.
        check("a habit opens at four, also when the clocks change", [(3, 28), (10, 31), (6, 15)].allSatisfy { month, day in
            func on(_ hour: Int, _ minute: Int) -> Int { amsterdam.component(.day, from: Live.habitDay(amsterdam.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!, amsterdam)) }
            return on(3, 59) == day - 1 && on(4, 0) == day && on(23, 59) == day
        })
        check("days in a row with today", Live.streak(live.days(habit.id), now: now) == 3)
        var timer = Element(.timer)
        (timer.minutes, timer.breakMinutes) = (10, 2)
        live.startOrPause(timer, now: now)
        live.startOrPause(timer, now: now.addingTimeInterval(60))
        check("a paused timer keeps its time", Live.left(live.session(timer.id), timer, now: now.addingTimeInterval(500)) == 540)
        live.startOrPause(timer, now: now.addingTimeInterval(600))
        live.finish(now: now.addingTimeInterval(1139))
        check("a timer does not end early", live.session(timer.id).ends != nil)
        live.finish(now: now.addingTimeInterval(3000))
        check("a break follows the work", live.session(timer.id) == Live.Session(isBreak: true) && Live.left(live.session(timer.id), timer, now: now) == 120)
        live.write("één", habit.id)
        live.add("#FF0000FF", habit.id); live.add("#00FF00FF", habit.id); live.add("#FF0000FF", habit.id)
        live.saveNow()
        let later = Live(folder: folder)
        check("notes, habits, timers and colours are kept", later.contents == live.contents && later.note(habit.id) == "één" && later.palette(habit.id) == ["#FF0000FF", "#00FF00FF"])
        later.prune(keeping: [])
        check("what belonged to removed widgets is forgotten", later.contents == Live.Contents())
        var turn = 0.0
        check("the wheel stops at the chosen option", (0..<200).allSatisfy { round in
            let index = round % 7, new = Wheel.angle(index, of: 7, after: turn, spot: 0.15)
            defer { turn = new }
            return new > turn + 1000 && Wheel.index(at: new, of: 7) == index
        })
        check("codes of a colour", CodeStyle.hex.code("#3366CCFF") == "#3366CC" && CodeStyle.rgb.code("#3366CCFF") == "rgb(51, 102, 204)" && CodeStyle.hsl.code("#3366CCFF") == "hsl(220, 60%, 50%)")
        var link = Element(.button)
        func site(_ text: String) -> String? { link.target = text; return link.click.website?.absoluteString }
        check("only real web addresses open", site("example.com") == "https://example.com" && site("http://a.nl/x") == "http://a.nl/x" && site("file:///etc") == nil && site("") == nil)

        // Limits, templates and matching, on every ready-made widget.
        let template1 = OwnLook(of: Template.all[6].look.applied(to: Presets.widget("System")), name: "x")
        var problems: [String] = []
        for preset in Presets.all {
            let widget = preset.widget
            func expect(_ ok: Bool, _ what: String) { if !ok { problems.append("\(preset.id): \(what)") } }
            expect(widget.reference.map { $0.elements.map(\.frame) == widget.elements.map(\.frame) && $0.elements.map(\.fontSize) == widget.elements.map(\.fontSize) } == true, "is its own design")
            expect(widget.resized(width: widget.width * 1.3, height: widget.height * 0.8).resized(width: widget.width, height: widget.height).looksLike(widget), "another size and back")
            for shape in BackdropShape.allCases where shape != widget.backdrop.shape {
                var other = widget
                other.backdrop.shape = shape; other.fitShape()
                expect(other.inset >= 0.55, "\(shape) leaves room")
                other.backdrop.shape = widget.backdrop.shape; other.fitShape()
                expect(other.looksLike(widget), "\(shape) and back \(zip(other.elements, widget.elements).filter { !$0.looksLike($1) }.map { "\($0.frame) \($1.frame) \($0.fontSize) \($1.fontSize)" }.first ?? "")")
            }
            for part in widget.elements where part.kind.usesFont {
                expect(Limits(element: part, widget: widget, standard: part).fontSize.contains(part.fontSize), "letters of \(part.kind)")
            }
            for template in Template.all {
                let once = template.look.applied(to: widget)
                expect(template.look.applied(to: once) == once, "template \(template.id) twice")
            }
            let mine = template1.applied(to: widget)
            expect(template1.applied(to: mine).looksLike(mine), "own template twice")
        }
        problems.prefix(12).forEach { print("      ", $0) }
        check("every ready-made widget survives sizes, shapes and templates", problems.isEmpty)
        for template in Template.all {
            let theme = template.look.theme
            check("template \(template.id) can be read", Widget.contrast(NSColor(hex: theme.text), NSColor(hex: theme.background)) > 7 && Widget.contrast(NSColor(hex: theme.muted), NSColor(hex: theme.background)) > 4
                && WidgetStyle.contrastWithWhite(NSColor(hex: WidgetStyle.companion(theme))) >= 4.4)
        }
        func paint(_ colours: [NSColor]) -> CGImage {
            let context = CGContext(data: nil, width: 160, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            // From bottom to top.
            for (index, colour) in colours.enumerated() {
                context.setFillColor(colour.cgColor)
                context.fill(CGRect(x: 0, y: 100 * index / colours.count, width: 160, height: 100 / colours.count + 1))
            }
            return context.makeImage()!
        }
        let half = WallpaperScene([paint([.black, .white])], aspect: 1.6)!
        check("light and dark parts of a wallpaper", half.isDark(in: CGRect(x: 0.2, y: 0.1, width: 0.3, height: 0.2)) && !half.isDark(in: CGRect(x: 0.2, y: 0.7, width: 0.3, height: 0.2)) && half.hues.isEmpty)
        check("matching colours can always be read", stride(from: 0.0, to: 1, by: 0.05).allSatisfy { hue in
            let scene = WallpaperScene([paint([NSColor(colorSpace: .sRGB, hue: hue, saturation: 0.8, brightness: 0.7, alpha: 1), NSColor(colorSpace: .sRGB, hue: (hue + 0.4).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.9, alpha: 1)])], aspect: 1.6)!
            return [true, false].allSatisfy { dark in
                let theme = scene.theme(dark: dark), paper = NSColor(hex: theme.background)
                return Widget.contrast(NSColor(hex: theme.text), paper) > 9 && [theme.muted, theme.accent, theme.accent2].allSatisfy { Widget.contrast(NSColor(hex: $0), paper) > 4.4 }
            }
        })
        var both = Document()
        both.widgets = ["Note", "System", "Clock with date"].map { Presets.widget($0) }
        both.widgets[1] = WidgetStyle.colour.applied(to: both.widgets[1], Theme())
        let match = both.matched(half.theme(dark: true), everything: true) { _ in half }
        check("a match keeps the yellow note and the colourful style", match.theme.id == Theme.matchID && match.widgets[0] == both.widgets[0] && match.widgets[1].theme?.id == Theme.vividID && match.widgets[1].theme != both.widgets[1].theme)
        let clock = velieko.map { _ in try? JSONDecoder().decode(Velieko.self, from: Data(#"{"clock":{"isOn":true,"x":0.5,"y":0.7,"size":0.2,"datePlace":"own","dateX":0.5,"dateY":0.9,"thickness":44,"kind":7}}"#.utf8)) }??.clock
        let spot = clock?.places(in: CGSize(width: 1600, height: 1000))
        check("Velieko's clock is found", clock?.isOn == true && abs((spot?.digits.midX ?? 0) - 800) < 2 && abs((spot?.digits.midY ?? 0) - 700) < 2 && (200...950).contains(spot?.digits.width ?? 0) && abs((spot?.date?.midY ?? 0) - 900) < 2)
        var crowd: [Widget] = []
        for _ in 0..<6 {
            var new = Presets.widget("System").copied()
            new.screen = NSScreen.main?.key ?? ""
            if let free = Desktop.freePlace(for: new, among: crowd) { Desktop.place(&new, at: free) }
            crowd.append(new)
        }
        check("new widgets do not lie on each other", crowd.indices.allSatisfy { a in crowd.indices.allSatisfy { a == $0 || !Desktop.frame(of: crowd[a]).intersects(Desktop.frame(of: crowd[$0])) } })
        // A screen is unplugged: its widgets get a free place here and nothing is saved about that.
        var lost = ["Note", "Photo", "Clock with date", "Battery"].enumerated().map { index, name -> Widget in
            var new = Presets.widget(name).copied()
            (new.screen, new.centerX, new.centerY, new.scale) = ("unplugged", 0.97, 0.95 - Double(index) * 0.02, index == 0 ? 4 : 1)
            return new
        }
        lost.append({ var twin = crowd[0].copied(); twin.screen = "unplugged"; return twin }())
        let guests = Desktop.findGuests(crowd + lost, before: Guests(), shows: true)
        let homes = crowd.map(Desktop.frame), placed = lost.compactMap { widget -> CGRect? in
            guard let place = guests.places[widget.id] else { return nil }
            var new = widget
            (new.screen, new.centerX, new.centerY, new.scale) = (place.screen, place.x, place.y, place.scale)
            return Desktop.frame(of: new)
        }
        check("widgets of an unplugged screen get a free place", placed.count == 4 && guests.hidden.count == 1 && (homes + placed).indices.allSatisfy { a in
            a < homes.count || (homes + placed).indices.allSatisfy { a == $0 || !(homes + placed)[a].intersects((homes + placed)[$0]) } })
        if let area = NSScreen.screens.first?.visibleFrame.insetBy(dx: -1, dy: -1) { check("and can be seen completely", placed.allSatisfy(area.contains)) }
        check("a copy of what is already here is not shown twice", guests.hidden.contains(lost[4].id))
        check("they do not jump around", Desktop.findGuests(crowd + lost, before: guests, shows: true) == guests)
        check("or they wait until the screen is back", Desktop.findGuests(crowd + lost, before: guests, shows: false).hidden.count == lost.count)
        check("nothing moves when no screen is away", Desktop.findGuests(crowd, before: guests, shows: true) == Guests() && Desktop.findGuests(lost, before: Guests(), shows: true) == Guests())
        let carried = crowd[0].carried(from: CGSize(width: 1440, height: 900), to: CGSize(width: 2880, height: 1800))
        check("a layout keeps its proportions on a larger screen", carried.scale == crowd[0].scale * 2 && carried.centerX == crowd[0].centerX)

        // A whole desktop: black on the left, a restless and changing right side with something important in it.
        func striped(_ phase: Int) -> CGImage {
            let context = CGContext(data: nil, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(NSColor(srgbRed: 0.05, green: 0.07, blue: 0.16, alpha: 1).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 640, height: 400))
            context.setFillColor(NSColor.white.cgColor)
            for step in 0..<8 { context.fill(CGRect(x: 330 + step * 40 + phase * 20, y: 0, width: 20, height: 400)) }
            return context.makeImage()!
        }
        let film = WallpaperScene([striped(0), striped(1)], aspect: 1.6)!, busy = CGRect(x: 0.6, y: 0.2, width: 0.3, height: 0.5), still = CGRect(x: 0.05, y: 0.2, width: 0.3, height: 0.5)
        check("a video is judged at all its moments", film.moments.count == 2 && film.motion(in: busy) > 0.2 && film.motion(in: still) < 0.01 && film.isCalm(in: still) && !film.isCalm(in: busy) && film.contrast(of: "#FFFFFF", in: busy) < 1.2)
        let whole = CGRect(x: 0, y: 0, width: 1600, height: 1000), free = CGRect(x: 0, y: 60, width: 1600, height: 900), its = CGRect(x: 550, y: 600, width: 500, height: 200)
        let planner = Arranger(key: "", frame: whole, visible: free, clock: [its], taken: [], scene: film, focus: nil)
        let plans = Goal.allCases.flatMap { goal in (0..<3).map { planner.ideas(goal, $0) } }
        check("a desktop for every goal and amount", plans.allSatisfy { !$0.isEmpty })
        check("on the calm side first", plans.allSatisfy { $0[0].widgets.allSatisfy { $0.centerX < 0.5 } })
        check("in one piece, clear of each other and of Velieko's clock", plans.joined().allSatisfy { idea in
            let areas = idea.widgets.map { CGRect(x: $0.centerX * 1600 - $0.width * $0.scale / 2, y: $0.centerY * 1000 - $0.height * $0.scale / 2, width: $0.width * $0.scale, height: $0.height * $0.scale) }
            return areas.indices.allSatisfy { a in free.insetBy(dx: -1, dy: -1).contains(areas[a]) && !areas[a].intersects(its) && areas.indices.allSatisfy { $0 == a || !areas[a].intersects(areas[$0]) } }
        })
        check("glass gets thicker until it can be read", !Arranger.canRead(film.theme(dark: true), 0.3, 0...1) && Arranger.canRead(film.theme(dark: true), 0.95, 0...1))
        let kept = Arranger(key: "", frame: whole, visible: free, clock: [], taken: [its], hasClock: true, scene: film, focus: nil).ideas(.glance, 1)
        check("nor next to a clock that stays", !kept.isEmpty && kept.allSatisfy { !$0.widgets.contains { $0.preset == "Clock with date" } })
        let around = Arranger(key: "", frame: whole, visible: free, clock: [], taken: [its], hasClock: true, present: ["Month calendar"], scene: film, focus: nil).ideas(.glance, 1)
        check("what is there already does not come twice", !around.isEmpty && around.allSatisfy { !$0.widgets.contains { $0.preset == "Month calendar" } })
        let assigned = try? JSONDecoder().decode(Velieko.self, from: Data(#"{"target":"both","mode":"video","selectedVideoID":"A","templateID":"aurora","playlist":[{"id":"A","path":"/x/a.mp4"}],"perDisplay":true,"screenAssignments":{"old":"animated","gone":"B"}}"#.utf8))
        check("a wallpaper that was removed, and one from an older Velieko", assigned?.source(for: "gone", resources: place) == .video(URL(fileURLWithPath: "/x/a.mp4"), 0, 0) && assigned?.source(for: "old", resources: place) == .video(place.appendingPathComponent("LiveVideos/aurora.mp4"), 0, 0))
        let blind = Goal.allCases.flatMap { Arranger(key: "", frame: whole, visible: free, clock: [], taken: [], scene: nil, focus: nil).ideas($0, 1) }.flatMap(\.widgets)
        check("no loose letters on a wallpaper that cannot be read", !blind.isEmpty && blind.allSatisfy { $0.backdrop.shape != .none })
        check("a second clock is never added", plans.joined().allSatisfy { !$0.widgets.contains { $0.preset == "Clock with date" } })

        var remembered = both
        (remembered.followsWallpaper, remembered.looks) = (true, [template1])
        check("templates of your own are kept", (try? JSONDecoder().decode(Document.self, from: JSONEncoder().encode(remembered))) == remembered)

        check("every part can be added, once", Set(AddPart.all) == Set(ElementKind.allCases) && AddPart.all.count == ElementKind.allCases.count)

        let first = UUID(), second = UUID()
        check("a test never writes in the real folder", !AppInfo.support.path.hasSuffix("Application Support/Widiko"))
        Live.shared.write("milk", first)
        Live.shared.toggle("2026-01-02", first)
        Live.shared.copy(first, to: second)
        check("a copy of a note has the same text", Live.shared.note(second) == "milk" && Live.shared.days(second) == ["2026-01-02"])

        check("speeds are as precise as they are shown", SystemStats.shown(1234) == 1000 && SystemStats.shown(2_449_000) == 2_400_000 && SystemStats.speed(SystemStats.shown(999_700)) == SystemStats.speed(999_700))
        let photo = folder.appendingPathComponent("large.jpg")
        if let context = CGContext(data: nil, width: 2000, height: 1000, bitsPerComponent: 8, bytesPerRow: 8000, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let image = context.makeImage() {
            try? NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [:])?.write(to: photo)
            let name = Images.add(photo) ?? "", sharp = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
            let small = Images.load(name, filling: CGSize(width: 200, height: 200)), whole = Images.load(name, filling: CGSize(width: 1500, height: 900))
            check("a small widget gets a small photo, still sharp", small.map { $0.size.height >= 200 * sharp && $0.size.width < 1600 } == true && whole.map { ($0.representations.first?.pixelsWide ?? 0) == 2000 } == true)
            if let url = Images.url(name) { try? FileManager.default.removeItem(at: url) }
        }

        let stats = SystemStats.shared
        stats.measure()
        // macOS counts about once a second.
        Thread.sleep(forTimeInterval: 1.2)
        stats.measure()
        if let level = SystemStats.battery() {
            stats.setActive([.cpu, .battery])
            for _ in 0..<3 { stats.measure(adds: false) }
            check("the battery is as fresh as the one of the Mac", abs((stats.values[.battery] ?? 0) - level) < 0.011)
        }
        print("      measured:", stats.values.map { "\($0.key.rawValue) \(Int($0.value * 100))%" }.sorted().joined(separator: ", "))
        check("meters give sensible values", [StatKind.cpu, .memory, .disk].allSatisfy { (0...1).contains(stats.values[$0] ?? -1) })

        // Two seconds apart: full and over again, plugged in again, gone, and back with other numbers.
        stats.setActive([])
        var speeds: [Double] = []
        for (index, ports) in [["en0": 4_294_900_000], ["en0": 1_932_704], ["en0": 1_000_000_000], ["en0": 5000], ["en0": 2_005_000], [:], ["en0": 900_000_000], ["en0": 902_000_000]].enumerated() as EnumeratedSequence<[[String: UInt32]]> {
            stats.count(ports.mapValues { ($0, $0) }, at: Double(index) * 2 + 1)
            speeds.append(index == 0 ? 0 : stats.rates[.download] ?? -1)
        }
        check("a counter that starts over never gives an impossible speed", speeds == [0, 1_000_000, 499_000_000, 0, 1_000_000, 0, 0, 1_000_000] && stats.rates[.upload] == 1_000_000)
        stats.setActive([])

        stats.setActive([.cpu], graphs: [.cpu])
        for _ in 0..<70 { stats.measure() }
        check("a graph keeps the last moments", stats.past[.cpu].map { (1...SystemStats.moments).contains($0.count) && $0.allSatisfy { (0...1).contains($0) } } == true)
        let points = stats.past[.cpu]?.count ?? 0
        var drawn = 0
        let drawings = stats.objectWillChange.sink { _ in drawn += 1 }
        stats.setActive([], graphs: [.cpu])
        stats.measure()
        check("a covered graph goes on without being drawn", stats.past[.cpu]?.count == min(SystemStats.moments, points + 1) && drawn == 0)
        stats.setActive([.cpu], graphs: [.cpu])
        check("and is there again at once", drawn > 0)
        drawings.cancel()
        stats.setActive([], graphs: [])
        check("without a graph nothing is kept", stats.past.isEmpty)
        let hour = 3600.0
        let midnight = Calendar.current.startOfDay(for: now)
        func known(_ hours: Double, from: Double = 0) -> Forecast {
            var new = Forecast.sample
            new.days = new.days.enumerated().map { i, day in
                var day = day
                let date = midnight.addingTimeInterval((Double(i) + from) * 24 * hour)
                (day.date, day.sunrise, day.sunset) = (date, date.addingTimeInterval(7 * hour), date.addingTimeInterval(20 * hour))
                return day
            }
            new.fetched = midnight.addingTimeInterval((12 - hours) * hour)
            return new
        }
        let noon = midnight.addingTimeInterval(12 * hour), late = midnight.addingTimeInterval(23 * hour)
        check("the last known weather stays, also after a night", known(7).shown(noon)?.text(.temperature, now: noon) == "17°" && known(23).shown(noon)?.text(.wind, now: noon) != "–")
        check("and is a night sky after sunset", known(7).shown(late)?.isDay == false && known(7).shown(noon)?.isDay == true)
        let expected = known(50, from: -2).shown(noon)
        check("after a day it is what was expected for today", expected?.text(.temperature, now: noon) == "16°" && expected?.code == 61 && expected?.text(.humidity, now: noon) == "–" && expected?.text(.sunrise, now: noon) != "–")
        check("without today in it there is nothing", known(300, from: -9).shown(noon) == nil)
        check("old weather has a sign", !Forecast.isOld(now - 2 * hour, now: now) && Forecast.isOld(now - 4 * hour, now: now))
        check("a failure tries again soon, but not for ever", (1...5).map(Weather.pause) == [10, 30, 60, 120, nil])
        check("a shared file always has a name that can be seen", Sharing.fileName("") == "Widiko" && Sharing.fileName(" ..a/b:c ") == "a-b-c" && Sharing.fileName("Work 2.0") == "Work 2.0")

        desktops(folder)
        typography(folder)
        steps(folder)
        opening()
        ticking()
        fronts(folder)
        cutouts(folder)
        damage(folder)
        saving(folder)
        sharing(folder)
        backups(folder)
        closeAtHand(folder)
        rearranging()

        for symbol in ElementKind.allCases.map(\.icon) where NSImage(systemSymbolName: symbol, accessibilityDescription: nil) == nil { check("symbol \(symbol)", false) }
        print(failures == 0 ? "All good" : "\(failures) failed")
        return failures == 0
    }
}

/// `Widiko --snapshot <folder>`: pictures of all presets, the desktop widgets and the window, then quits.
enum Snapshots {
    static func write(to folder: URL, window: NSWindow?) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            MainActor.assumeIsolated {
                for (index, preset) in Presets.all.enumerated() {
                    let theme = Theme.all[index % Theme.all.count]
                    let renderer = ImageRenderer(content: WidgetView(widget: preset.widget, theme: theme, k: 1, stage: .sample).padding(30).background(Scene(theme: theme)))
                    renderer.scale = 2
                    save(renderer.nsImage?.tiffRepresentation.flatMap(NSBitmapImageRep.init), folder.appendingPathComponent(String(format: "preset-%02d.png", index)))
                }
            }
            if CommandLine.arguments.contains("--extremes") {
                MainActor.assumeIsolated { extremes(folder) }
                return NSApp.terminate(nil)
            }
            let places = try? JSONSerialization.data(withJSONObject: Desktop.shared.diagnostics, options: [.prettyPrinted, .sortedKeys])
            try? places?.write(to: folder.appendingPathComponent("desktop.json"))
            pages(folder, window)
        }
    }

    /// Every ready-made widget with its settings as far as they go: nothing may fall outside, overlap or disappear.
    static func extremes(of original: Widget) -> [Widget] {
        func shaped(_ shape: BackdropShape, _ radius: Double? = nil) -> Widget {
            var new = original
            new.backdrop.shape = shape
            if let radius { new.backdrop.cornerRadius = radius }
            new.fitShape()
            return new
        }
        func letters(_ large: Bool) -> Widget {
            var new = original
            for index in new.elements.indices where new.elements[index].kind.usesFont {
                let range = Limits(element: original.elements[index], widget: original, standard: original.elements[index]).fontSize
                new.elements[index].fontSize = large ? range.upperBound : range.lowerBound
            }
            return new
        }
        if CommandLine.arguments.contains("--templates") { return Template.all.map { $0.look.applied(to: original) } }
        if CommandLine.arguments.contains("--styles") { return WidgetStyle.allCases.map { $0.applied(to: original, Theme()) } }
        return [original, original.resized(width: original.widthRange.lowerBound, height: original.height), original.resized(width: original.width, height: original.heightRange.upperBound),
                shaped(.hexagon), shaped(.capsule), shaped(.cut, original.cornerRange.upperBound), letters(true)] + (0..<3).map { _ in Surprise.random().applied(to: original) }
    }

    @MainActor private static func extremes(_ folder: URL) {
        for (row, preset) in Presets.all.enumerated() {
            for (column, widget) in extremes(of: preset.widget).enumerated() {
                let theme = Theme(), renderer = ImageRenderer(content: WidgetView(widget: widget, theme: theme, k: 1, stage: .sample).padding(20).background(Scene(theme: widget.theme ?? theme)))
                save(renderer.nsImage?.tiffRepresentation.flatMap(NSBitmapImageRep.init), folder.appendingPathComponent(String(format: "preset-%02d.png", row * 14 + column)))
            }
        }
    }

    /// Goes through the window like someone would, with a picture of every step.
    private static func pages(_ folder: URL, _ window: NSWindow?) {
        let editor = Editor.shared, settings = AppSettings.shared
        func look(_ theme: UITheme, _ appearance: UIAppearance = .dark) { settings.change { $0.uiTheme = theme; $0.uiAppearance = appearance; $0.uiLook = UILook() } }
        var steps: [(String, () -> Void)] = [
            ("0-tour-welcome", { look(.standard); Store.shared.change { $0.widgets = [] }; Tour.shared.start() }),
            ("0-mac", { Tour.shared.beginWithMacWidgets() }),
            ("0-mac-again", { Tour.shared.start() }),
            ("0-tour-plan", { Tour.shared.beginWithPlan() }),
            ("0-tour-plan-2", {}),
            ("0-tour-change", { Planner.shared.use(Planner.shared.page[0]) }),
            ("0-tour-close", { Tour.shared.next() }),
            ("0-tour-done", { Tour.shared.next() }),
            ("0-tour-again", { Tour.shared.start() }),
            ("0-tour-example", { Tour.shared.finish(); Store.shared.change { $0.widgets = [] }; Presets.addStarter() }),
            ("1-desktop", { look(.standard); while Store.shared.canUndo { Store.shared.undo() } }),
            ("1a-nothing-chosen", { editor.widgetID = nil }),
            ("1a-several", { editor.pickWidgets(Set(Store.shared.document.widgets.prefix(3).map(\.id))) }),
            ("1a-match-all", { editor.chooseNothing();  editor.matchAll() }),
            ("1a-match-all-2", { editor.matchAll() }),
            ("1a-match-one", { Store.shared.undo(); Store.shared.undo(); editor.widgetID = Store.shared.document.widgets[0].id; editor.match(editor.widgetID!) }),
            ("1a-match-one-2", { editor.match(editor.widgetID!) }),
            ("1a-template", { editor.widgetID = Store.shared.document.widgets.last!.id; Store.shared.changeWidget(editor.widgetID!) { $0 = Template.all[6].look.applied(to: $0) }; editor.saveLook(of: editor.widget!) }),
            ("1a-aside", { editor.widgetID = Store.shared.document.widgets[0].id; editor.moveAside(editor.widgetID!) }),
            ("1a-screen-away", { Store.shared.changeWidget(Store.shared.document.widgets[0].id) { $0.screen = "unplugged" } }),
            ("1a-screen-stays", { editor.move(editor.widgetID!, to: NSScreen.screens[0].key) }),
            ("1e-plan", { editor.plan() }),
            ("1e-plan-looking", { Planner.shared.goal = .productive }),
            ("1e-plan-productive", {}),
            ("1e-plan-more", { Planner.shared.more() }),
            ("1e-plan-many", { Planner.shared.goal = .glance; Planner.shared.amount = 2 }),
            ("1e-plan-keep", { Planner.shared.amount = 0; Planner.shared.keepsOwn = true }),
            ("1e-plan-used", { Planner.shared.keepsOwn = false; Planner.shared.amount = 1; Planner.shared.use(Planner.shared.page[0]) }),
            ("1e-plan-back", { Store.shared.undo() }),
            ("1f-own-places", { Planner.shared.rearrange() }),
            ("1f-own-places-2", {}),
            ("1f-desktops-none", { editor.isPlanning = false; editor.chooseDesktop() }),
            ("1f-desktops", { Desktops.shared.saveCurrent(); Desktops.shared.add(copy: true); Store.shared.change { $0.widgets.removeLast(); $0.theme = Theme.all[4] }; Desktops.shared.setStart(Desktops.shared.all[0].id, 540) }),
            ("1f-desktops-days", { for day in [1, 7] { Desktops.shared.toggleDay(day, Desktops.shared.all[0].id) }; Desktops.shared.setStart(Desktops.shared.all[1].id, 1200); Desktops.shared.setEnd(Desktops.shared.all[1].id, 1320, day: 1); for day in [1, 3, 5] { Desktops.shared.toggleDay(day, Desktops.shared.all[1].id) } }),
            ("1f-desktops-options", {
                guard let window, let desktop = Desktops.shared.all.last else { return }
                let list = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 290, height: 420), styleMask: [.titled], backing: .buffered, defer: false)
                list.isReleasedWhenClosed = false
                list.contentView = NSHostingView(rootView: DesktopOptions(desktop: desktop, content: desktop, isOpen: .constant(true)).padding(16).frame(width: 290))
                list.orderFront(nil)
                window.addChildWindow(list, ordered: .above)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { capture(list.contentView, folder.appendingPathComponent("1f-desktops-options-list.png")); window.removeChildWindow(list); list.close() }
            }),
            ("1f-desktops-removed", { Desktops.shared.remove(Desktops.shared.all[1].id) }),
            ("1f-fun", { editor.isChoosing = false; editor.tab = .gallery; editor.category = .fun }),
            ("1f-new-widgets", { editor.category = nil; editor.tab = .widgets; Store.shared.change { $0.widgets = ["Song with a soft cover", "Files at hand", "Copied texts", "Plant that grows with you", "Cat", "Three in a row", "Internet over time"].enumerated().map { index, name in var new = Presets.widget(name); (new.centerX, new.centerY) = (0.17 + Double(index % 3) * 0.32, 0.2 + Double(index / 3) * 0.29); return new } } }),
            ("1f-player-edit", { Store.shared.change { $0.widgets = ["Large player", "Turning record"].map { Presets.widget($0) } }; editor.widgetID = Store.shared.document.widgets[0].id; editor.isEditing = true; editor.elementID = editor.widget?.elements[4].id; editor.elementPage = .content }),
            ("1f-versions", { editor.isEditing = false; Store.shared.change { $0.widgets[0].elements = $0.widgets[0].elements.map { var new = $0; new.coverGlow = 1; return new } }; editor.keep(Store.shared.document.widgets[0]) }),
            ("1f-mine", { editor.tab = .gallery; editor.category = .music }),
            ("1f-new-widgets-again", { editor.tab = .widgets; editor.category = nil; for _ in 0..<3 { Store.shared.undo() } }),
            ("1f-music-edit", { editor.widgetID = Store.shared.document.widgets[0].id; editor.isEditing = true; editor.elementID = editor.widget?.elements[0].id; editor.elementPage = .content }),
            ("1f-files-edit", { editor.widgetID = Store.shared.document.widgets[1].id; editor.elementID = editor.widget?.elements[0].id }),
            ("1f-copied-edit", { editor.widgetID = Store.shared.document.widgets[2].id; editor.elementID = editor.widget?.elements[0].id }),
            ("1f-pet-edit", { editor.widgetID = Store.shared.document.widgets[4].id; editor.elementID = editor.widget?.elements[0].id }),
            ("1f-graph-edit", { editor.widgetID = Store.shared.document.widgets[6].id; editor.elementID = editor.widget?.elements[2].id }),
            // Worth a look with NUVIKO_OFFLINE=1.
            ("1g-weather", { editor.isEditing = false; Store.shared.change { $0.widgets = zip(["Weather now", "Weather in the coming days", "Weather now"], [0.25, 0.7, 0.45]).map { name, x in var new = Presets.widget(name); (new.centerX, new.centerY) = (x, 0.4); return new }; $0.widgets[2].centerY = 0.75; $0.widgets[2].backdrop.shape = .hexagon; $0.widgets[2].fitShape() } }),
            ("1g-weather-edit", { editor.widgetID = Store.shared.document.widgets[0].id; editor.isEditing = true; editor.elementID = editor.widget?.elements.first { $0.kind == .weather }?.id; editor.elementPage = .content }),
            ("1f-web-reminders", { editor.isEditing = false; Store.shared.change { $0.widgets = ["Reminders", "Music on the web", "Appointments"].enumerated().map { index, name in var new = Presets.widget(name); (new.centerX, new.centerY, new.scale) = (0.3 + 0.4 * Double(index % 2), 0.25 + 0.4 * Double(index / 2), 1.2); return new } }; editor.widgetID = Store.shared.document.widgets[1].id; Agenda.shared.pretend(Agenda.sampleReminders.enumerated().map { index, item in var new = item; new.id = "\(index)"; return new }) }),
            ("1f-web-reminders-edit", { editor.widgetID = Store.shared.document.widgets[0].id; editor.isEditing = true; editor.elementID = editor.widget?.elements[1].id; editor.elementPage = .content; Agenda.shared.tick("1") }),
            ("1g-updates", { editor.isEditing = false; editor.tab = .settings; if !NuvikoOnline.shared.isOnline { Updates.shared.check() } }),
            ("1g-back", { editor.tab = .widgets; Agenda.shared.pretend([]); Store.shared.undo(); Store.shared.undo() }),
            ("1f-back", { editor.isEditing = false; Store.shared.undo() }),
            ("1b-clock", { Neighbour.shared.change { $0.isOn = true }; editor.chooseClock(); editor.opened = ["velieko", "veliekodate"] }),
            ("1b-clock-changed", { Neighbour.shared.change { $0.size = 0.3; $0.fadesTo = "#FF5CA8"; $0.y = 0.62; $0.kind = "digital" } }),
            ("1b-clock-rounded", { settings.change { $0.uiLook.letters = .rounded } }),
            ("1b-photos", {
                settings.change { $0.uiLook.letters = .standard }
                editor.opened = []
                editor.show()
                editor.add(Presets.widget("Photo album"))
                guard let folder = ProcessInfo.processInfo.environment["WIDIKO_PHOTOS"] else { return }
                Images.add([URL(fileURLWithPath: folder)]) { names in if let id = editor.widgetID { editor.give(names, to: id) } }
            }),
            ("1b-photos-2", {}),
            ("1b-photos-next", { if let photo = editor.widget?.elements.first { Album.shared.next(photo.id) } }),
            ("1b-photos-edit", { editor.isEditing = true; editor.elementID = editor.widget?.elements.first?.id }),
            ("1b-photos-gif", { editor.isEditing = false; if let photo = editor.widget?.elements.first { editor.changeElement(photo.id) { $0.photos = $0.photos.filter(Images.isMoving) } } }),
            ("1b-photos-gif-2", {}),
            ("1b-behind", {
                for _ in 0..<5 { editor.undo() }
                editor.widgetID = Store.shared.document.widgets[0].id
                Store.shared.changeWidget(editor.widgetID!) { $0.isBehind = true; $0.scale = 2; $0.centerY = 0.55 }
            }),
            ("1b-behind-2", {}),
            ("1b-gallery", { editor.undo(); editor.tab = .gallery }),
            ("1b-weather", { editor.category = .weather }),
            ("1b-music", { editor.category = .music }),
            ("1b-handy", { editor.category = .tools }),
            ("1c-search", { editor.category = nil; editor.query = "dagen" }),
            ("1d-nothing", { editor.query = "eenhoorn" }),
            ("2-edit", { editor.tab = .widgets; editor.widgetID = Store.shared.document.widgets.last?.id; editor.isEditing = true; editor.query = "" }),
            ("2a-step", { editor.keepStep() }),
            ("2a-step-surprise", { editor.surprise(editor.widgetID!) }),
            ("2a-step-side", { editor.isEditing = false }),
            ("2a-step-click", { Store.shared.changeWidget(editor.widgetID!) { $0.click = Click(.website, "example.com") } }),
            ("2a-step-back", { editor.isEditing = true; editor.backToStep(editor.widgetID!) }),
            ("2b-add", { editor.isAdding = true }),
            ("2c-text", { editor.isAdding = false; editor.widgetPage = .text }),
            ("2d-more", { editor.widgetPage = .more }),
            ("3-element", { editor.elementID = editor.widget?.elements.first?.id; editor.opened = ["stat"] }),
            ("3a-look", { editor.elementPage = .look; editor.opened = ["colour"] }),
            ("3a-place", { editor.elementPage = .place }),
            ("3a-several", { editor.pickAll() }),
            ("3a-several-place", { editor.opened = []; if let ids = editor.widget?.elements.prefix(2).map(\.id) { editor.pick(Set(ids)) }; editor.changeParts(editor.chosenIDs) { $0.shadow = true } }),
            ("3b-custom", {
                // One widget changed in every way, to see that everything can be combined.
                Store.shared.changeWidget(editor.widgetID!) { widget in
                    widget.backdrop.shape = .cut; widget.backdrop.corners = [true, false, true, false]; widget.backdrop.shadowColor = Tint(.accent2); widget.backdrop.shadowStrength = 0.9
                    widget.elements = [
                        Presets.element(.calendar, 16, 14, 130, 142) { $0.showsWeekNumbers = true; $0.todayMark = .square; $0.weekStart = .sunday; $0.color3 = Tint(.accent2) },
                        Presets.element(.weather, 164, 14, 180, 72) { $0.weather = .forecast; $0.natural = true; $0.dayCount = 7; $0.showsLow = false; $0.showsRain = true },
                        Presets.element(.time, 170, 104, 90, 40) { $0.fontSize = 28; $0.box = Tint(.accent); $0.boxOpacity = 0.9; $0.color = Tint(.background); $0.after = " uur" },
                        Presets.element(.button, 276, 100, 70, 48) { $0.target = "/System/Applications/Calendar.app"; $0.text = "Agenda"; $0.labelBeside = true; $0.fontSize = 12 }
                    ]
                }
                editor.elementID = editor.widget?.elements[2].id; editor.elementPage = .content; editor.opened = ["words"]
            }),
            ("3c-hexagon", { Store.shared.changeWidget(editor.widgetID!) { $0.backdrop.shape = .hexagon; $0.elements.removeLast(3); $0.fitShape() }; editor.elementID = nil; editor.widgetPage = .background; editor.opened = ["backdrop"] }),
            ("3d-moving-style", { editor.add(Presets.widget("Clock on moving colours")); editor.isEditing = true; editor.elementID = nil; editor.widgetPage = .style; editor.opened = [] }),
            ("3d-moving-glass", { Store.shared.changeWidget(editor.widgetID!) { $0 = WidgetStyle.glass.applied(to: $0, Store.shared.document.theme) } }),
            ("3d-moving-outline", { Store.shared.changeWidget(editor.widgetID!) { $0 = WidgetStyle.outline.applied(to: $0, Store.shared.document.theme) } }),
            ("3d-moving-background", { editor.undo(); editor.undo(); editor.widgetPage = .background }),
            ("3d-moving-part", { editor.elementPage = .content; editor.elementID = editor.widget?.elements.first?.id }),
            ("3d-bar", { Store.shared.changeWidget(editor.widgetID!) { $0.elements.append(Presets.element(.stat, 20, 150, 300, 10) { $0.statStyle = .bar }); $0.elements[1].italic = true; $0.elements[2].italic = true }; editor.elementID = editor.widget?.elements.last?.id }),
            ("3d-bar-look", { editor.elementPage = .look; editor.opened = ["font"] }),
            ("3d-photo-background", {
                editor.add(Presets.widget("Photo")); editor.isEditing = true; editor.elementID = nil; editor.widgetPage = .background; editor.opened = []
                guard let folder = ProcessInfo.processInfo.environment["WIDIKO_PHOTOS"] else { return }
                Images.add([URL(fileURLWithPath: folder)]) { names in if let id = editor.widgetID { editor.give([names[0]], to: id) } }
            }),
            ("3d-photo-background-2", {}),
            ("3d-photo-style", { editor.widgetPage = .style }),
            ("4-look", { editor.isEditing = false; editor.tab = .look; look(.space) }),
            ("5-look-own", { settings.change { $0.uiLook.background = .wallpaper; $0.uiLook.accent = UILook.wallpaper; $0.uiLook.letters = .rounded; $0.uiLook.corners = 22 } }),
            ("6-look-light", { look(.sunset, .light) }),
            ("7-settings", { editor.tab = .settings; look(.frost) }),
            ("7-settings-no-icon", { AppSettings.shared.change { $0.showsMenuIcon = false } }),
            ("8-blur", { editor.tab = .widgets; look(.blur) }),
            ("9-aurora", { look(.aurora) }),
            ("9a-small", { look(.standard, .light); window?.setContentSize(NSSize(width: 920 + Sidebar.width, height: 640)) }),
            ("9a-small-plan", { editor.plan(); Planner.shared.goal = .study }),
            ("9a-small-plan-2", {}),
            ("9a-small-edit", { editor.isPlanning = false; editor.widgetID = Store.shared.document.widgets.last?.id; editor.isEditing = true }),
            ("9a-small-gallery", { editor.isEditing = false; editor.tab = .gallery }),
            ("9b-empty", { editor.tab = .widgets; window?.setContentSize(NSSize(width: 1120 + Sidebar.width, height: 728));  look(.standard); Store.shared.change { $0.widgets = [] } })
        ]
        // Several widgets in one place, the list of tasks, the search for settings and the backup.
        let ids = { Store.shared.document.widgets.map(\.id) }, finder = Finder.shared
        func find(_ words: String) { editor.tab = .widgets; finder.open(); finder.query = words }
        let grouped: [(String, () -> Void)] = [
            ("9c-stack", { editor.tab = .widgets; look(.standard); Store.shared.change { $0.widgets = [] }; for name in ["Clock with date", "Weather now", "To-do list", "Month calendar"] { editor.add(Presets.widget(name)) }; editor.isEditing = false; editor.makeStack(Set(ids().prefix(2))) }),
            ("9c-stack-one", { editor.widgetID = ids()[0] }),
            ("9c-folder", { editor.putInFolder(Set(ids().suffix(2))) }),
            ("9c-folder-open", { if let tile = Store.shared.document.widgets.first(where: \.isFolder) { editor.widgetID = tile.id; if !Bundles.shared.open.contains(tile.id) { Bundles.shared.toggle(tile.id) } } }),
            ("9c-todo-edit", { let id = Store.shared.document.widgets.first { $0.elements.contains { $0.kind == .todo } }?.id; editor.widgetID = id; editor.isEditing = true; if let part = editor.widget?.elements.first(where: { $0.kind == .todo }) { Live.shared.addTasks(L("Buy groceries") + "\n" + L("Water the plants"), part.id); editor.elementID = part.id } }),
            ("9c-find", { editor.isEditing = false; find("") }),
            ("9c-find-shadow", { find(L("Shadow")) }),
            ("9c-find-nothing", { find("qqq") }),
            ("9c-find-lock", { find("slot") }),
            ("9c-find-backup", { find("backup") }),
            ("9c-backup", { finder.goToChosen() }),
            ("9c-backup-2", {})
        ]
        let letters: [(String, () -> Void)] = [
            ("9d-greeting", { look(.standard); editor.tab = .widgets; Store.shared.change { $0.widgets = [] }; for name in ["Month calendar", "To-do list", "Greeting"] { editor.add(Presets.widget(name)) }; Planner.shared.rearrange() }),
            ("9d-greeting-more", { editor.isPlanning = false; editor.widgetID = ids().last; editor.opened = ["desktop"] }),
            ("9d-letters-one", { editor.goToLetters(only: true) }),
            ("9d-letters-pixel", { editor.use(Typography.all[1], for: editor.widgetID); Store.shared.changeWidget(editor.widgetID!) { $0.setLineGap(4) } }),
            ("9d-letters-all", { editor.goToLetters(); editor.use(Typography.all[1], for: nil) }),
            ("9d-letters-light", { look(.standard, .light); editor.use(Typography.all[5], for: nil) }),
            ("9d-letters-desktop", { editor.goToDesktop() }),
            ("9d-side-light", { editor.widgetID = ids().last }),
            ("9d-edit-light", { editor.isEditing = true; editor.elementID = editor.widget?.elements.first?.id; editor.elementPage = .look }),
            ("9d-look-light", { editor.isEditing = false; editor.tab = .look }),
            ("9d-look-dark", { look(.standard) }),
            ("9d-settings-light", { look(.standard, .light); editor.tab = .settings }),
            ("9d-settings-theme", { look(.space); editor.tab = .settings }),
            ("9d-side-theme", { look(.sunset); editor.goToDesktop() }),
            ("9d-side-theme-light", { look(.sunset, .light); editor.goToDesktop() }),
            ("9d-gallery-light", { look(.standard, .light); editor.tab = .gallery }),
            ("9d-profiles-light", { editor.chooseDesktop() }),
            ("9d-profiles-two", { Desktops.shared.saveCurrent(); Desktops.shared.add(copy: true); Desktops.shared.setStart(Desktops.shared.all[0].id, 540) }),
            ("9d-several", { editor.goToDesktop(); editor.pickWidgets(Set(ids())) }),
            ("9d-place", { editor.chooseNothing(); editor.widgetID = ids().last; editor.isEditing = true; editor.elementID = editor.widget?.elements.first?.id; editor.elementPage = .place }),
            ("9d-parts", { editor.pickAll() }),
            ("9d-plan", { editor.isEditing = false; window?.setContentSize(NSSize(width: 920 + Sidebar.width, height: 640)); editor.plan(); Planner.shared.goal = .study }),
            ("9d-about", { editor.isPlanning = false; editor.tab = .settings; if let part = Finder.items(on: .app(.settings), of: nil).first(where: { $0.title == L("Fonts that come along") }) { Finder.shared.go(to: part) } })
        ]
        switch ProcessInfo.processInfo.environment["WIDIKO_PAGES"] {
        case "grouped": steps = grouped
        case "letters": steps = letters
        default: steps += grouped + letters
        }
        func next() {
            guard !steps.isEmpty else { return NSApp.terminate(nil) }
            let (name, step) = steps.removeFirst()
            step()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                capture(window?.contentView, folder.appendingPathComponent(name + ".png"))
                // Also on the desktop itself: a GIF that moves, and what is behind the landscape.
                if name.hasPrefix("1b-photos") || name == "1f-versions" || name.hasPrefix("1b-behind") || name.hasPrefix("3d-moving") || name.hasSuffix("-edit") && name.hasPrefix("1f") || name.hasPrefix("9c-stack") || name.hasPrefix("9c-folder") || name.hasPrefix("9c-todo"), let id = editor.widgetID { capture(Desktop.shared.panel(id)?.contentView, folder.appendingPathComponent(name + "-panel.png")) }
                // A list that is open is a window of its own.
                if editor.isAdding { capture(popover?.contentView, folder.appendingPathComponent(name + "-list.png")) }
                next()
            }
        }
        next()
    }

    static var popover: NSWindow? { NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") } }

    /// What is really on the screen. An app may do this with its own windows without permission.
    static func capture(_ view: NSView?, _ file: URL) {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let number = view?.window?.windowNumber,
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        // 8: only this window, 1: without its shadow.
        guard let image = unsafeBitCast(symbol, to: Capture.self)(.null, 8, UInt32(number), 1)?.takeRetainedValue() else { return }
        save(NSBitmapImageRep(cgImage: image), file)
    }

    private static func save(_ image: NSBitmapImageRep?, _ file: URL) {
        try? image?.representation(using: .png, properties: [:])?.write(to: file)
    }
}

/// `Widiko --mouse-test`: clicks and drags in the window, with events that only this app gets.
enum MouseTest {
    /// Always the same plain wallpaper: with a landscape there is one more setting, and then the buttons lie lower.
    static func useOwnWallpaper() {
        guard let home = Hook.value("WIDIKO_HOME"), Hook.value("WIDIKO_WALLPAPER") == nil,
              let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 960, pixelsHigh: 600, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        NSGradient(starting: .systemTeal, ending: .systemIndigo)?.draw(in: NSRect(x: 0, y: 0, width: 960, height: 600), angle: 90)
        NSGraphicsContext.restoreGraphicsState()
        let file = URL(fileURLWithPath: home).appendingPathComponent("test-wallpaper.png")
        try? image.representation(using: .png, properties: [:])?.write(to: file)
        setenv("WIDIKO_WALLPAPER", file.path, 1)
    }

    static func run(in window: NSWindow) {
        guard ProcessInfo.processInfo.environment["WIDIKO_HOME"] != nil else { return print("Set WIDIKO_HOME first") }
        let store = Store.shared, editor = Editor.shared
        window.setContentSize(NSSize(width: 1120 + Sidebar.width, height: 728))
        // Someone may be using the Mac: the window does not have to be in front. Without this, the first click would only bring it there.
        let always: @convention(block) (AnyObject, NSEvent?) -> Bool = { _, _ in true }
        var kind: AnyClass? = window.contentView.flatMap { object_getClass($0) }
        while let one = kind, one != NSResponder.self {
            class_replaceMethod(one, #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(always), "B@:@")
            kind = class_getSuperclass(one)
        }
        // The places below belong to the Dutch texts: buttons are as wide as their words.
        AppSettings.shared.change { $0.language = "nl" }
        setlinebuf(stdout)
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print(ok ? "ok    " : "FAILED", name, ok ? "" : "(app in front: \(NSApp.isActive), window has the keyboard: \(window.isKeyWindow), mouse button down: \(NSEvent.pressedMouseButtons), drags seen: \(drags))")
            if !ok { failures += 1 }
        }
        var drags = 0
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDragged) { drags += 1; return $0 }
        /// Points from the top left corner of the window.
        func post(_ type: NSEvent.EventType, _ x: Double, _ y: Double, _ target: NSWindow? = nil, _ keys: NSEvent.ModifierFlags = []) {
            // Right of the sidebar, unless it is another window; what is in the sidebar itself is left of zero.
            let place = NSPoint(x: target == nil ? x + Sidebar.width : x, y: (target ?? window).frame.height - y), target = target ?? window
            guard let event = NSEvent.mouseEvent(with: type, location: place, modifierFlags: keys, timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: target.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSApp.postEvent(event, atStart: false)
        }
        func click(_ x: Double, _ y: Double, _ target: NSWindow? = nil, _ keys: NSEvent.ModifierFlags = []) { post(.leftMouseDown, x, y, target, keys); post(.leftMouseUp, x, y, target, keys) }
        func sidebar(_ item: Int) { click(100 - Sidebar.width, 102 + Double(item) * 36) }
        func sidebarBelow(_ item: Int) { click(100 - Sidebar.width, window.frame.height - 29 - Double(item) * 36) }
        /// The same places in the widget that fills the page, in points of that widget.
        func inside(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            guard let widget = editor.widget else { return (0, 0) }
            let size = CGSize(width: 774, height: window.frame.height - 156), k = max(0.1, min((size.width - 80) / widget.width, (size.height - 80) / widget.height, 3))
            return (20 + size.width / 2 + (x - widget.width / 2) * k, 58 + size.height / 2 + (y - widget.height / 2) * k)
        }
        func pull(_ x: Double, _ y: Double, _ toX: Double, _ toY: Double, _ keys: NSEvent.ModifierFlags = []) {
            let a = inside(x, y), b = inside(toX, toY)
            drag(a.x, a.y, b.x - a.x, b.y - a.y, keys)
        }
        func drag(_ x: Double, _ y: Double, _ dx: Double, _ dy: Double, _ keys: NSEvent.ModifierFlags = []) {
            post(.leftMouseDown, x, y, nil, keys)
            for step in 1...10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.03) { post(.leftMouseDragged, x + dx * Double(step) / 10, y + dy * Double(step) / 10, nil, keys) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { post(.leftMouseUp, x + dx, y + dy, nil, keys) }
        }
        /// A click in a widget on the desktop itself, in points of its canvas.
        func onDesktop(_ index: Int, _ x: Double, _ y: Double) {
            guard let panel = Desktop.shared.panel(store.document.widgets[index].id) else { return }
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: kind, location: NSPoint(x: x + Desktop.margin, y: panel.frame.height - Desktop.margin - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
                NSApp.postEvent(event, atStart: false)
            }
        }
        /// The settings next to the preview.
        func scroll(_ distance: Double) {
            func all(_ view: NSView) -> [NSScrollView] { [view as? NSScrollView].compactMap { $0 } + view.subviews.flatMap(all) }
            guard let view = window.contentView.map(all)?.first(where: { $0.convert($0.bounds, to: nil).minX > 780 + Sidebar.width && $0.frame.height > 300 }) else { return check("the settings can scroll", false) }
            view.contentView.scroll(to: NSPoint(x: 0, y: min(distance, max(0, (view.documentView?.frame.height ?? 0) - view.contentView.bounds.height))))
            view.reflectScrolledClipView(view.contentView)
        }
        /// In the middle of a turned widget.
        func onDesktopTurned(_ index: Int) {
            guard let panel = Desktop.shared.panel(store.document.widgets[index].id) else { return }
            click(panel.frame.width / 2, panel.frame.height / 2, panel)
        }
        /// The round button at the corner of the first widget in the preview, when it is straight.
        func turner() -> (Double, Double) {
            guard let area = NSScreen.with(key: store.document.widgets[0].screen)?.frame else { return (0, 0) }
            let frame = Desktop.frame(of: store.document.widgets[0]), k = 774.0 / area.width
            return (20 + (frame.minX - area.minX) * k - 3, 58 + (area.maxY - frame.minY) * k + 3)
        }
        /// The middle of a widget in the preview.
        func middle(_ index: Int) -> (Double, Double) {
            guard let area = NSScreen.with(key: store.document.widgets[index].screen)?.frame else { return (0, 0) }
            let frame = Desktop.frame(of: store.document.widgets[index]), k = 774.0 / area.width
            return (20 + (frame.midX - area.minX) * k, 58 + (area.maxY - frame.midY) * k)
        }
        /// The small "i" on the first picture of the list.
        func about() -> (x: Double, y: Double) { (aboutX, aboutY) }
        let aboutX = 147.0, aboutY = 248.0
        /// A button in the small bar above the first widget in the preview.
        func tool(_ index: Int) {
            guard let area = NSScreen.with(key: store.document.widgets[0].screen)?.frame else { return }
            let frame = Desktop.frame(of: store.document.widgets[0]), k = 774.0 / area.width
            click(20 + (frame.midX - area.minX) * k + Double(index - 1) * 28, 58 + (area.maxY - frame.maxY) * k - 24)
        }
        func part(_ widget: Int, _ element: Int = 0) -> Element { store.document.widgets[widget].elements[element] }
        func type(_ text: String, _ target: NSWindow? = nil) {
            for letter in text.map(String.init) {
                for kind in [NSEvent.EventType.keyDown, .keyUp] {
                    guard let event = NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: (target ?? window).windowNumber,
                                                       context: nil, characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: letter == "\r" ? 36 : 0) else { continue }
                    NSApp.postEvent(event, atStart: false)
                }
            }
        }
        var before = store.document, frame = window.frame
        var steps: [(() -> Void, () -> Void)] = [
            ({ sidebarBelow(1) }, { check("click on the tab Look", editor.tab == .look) }),
            ({ sidebar(0) }, { check("click on the tab Desktop", editor.tab == .widgets) }),
            ({ before = store.document; drag(407, 180, 60, 90) }, {
                let old = before.widgets[0], new = store.document.widgets[0]
                check("drag the clock in the preview", new.centerX > old.centerX + 0.05 && new.centerY < old.centerY - 0.1 && editor.widgetID == new.id)
                check("dragging does not move the window", window.frame == frame)
                store.undo()
                check("one undo puts it back", store.document == before)
            }),
            ({ editor.widgetID = nil; drag(407, 180, 60, 90) }, {
                check("drag a widget that was not selected", store.document.widgets[0].centerX > before.widgets[0].centerX + 0.05 && editor.widgetID == before.widgets[0].id)
                store.undo()
            }),
            ({ drag(517, 237, 40, 20) }, {
                let old = before.widgets[0], new = store.document.widgets[0], a = Desktop.frame(of: old), b = Desktop.frame(of: new)
                check("drag the corner of a widget", new.scale > old.scale + 0.05 && abs(a.minX - b.minX) < 2 && abs(a.maxY - b.maxY) < 2)
                store.undo()
            }),
            ({ click(419, 607) }, { check("click on a card selects the widget", editor.widgetID == store.document.widgets[1].id) }),
            ({ click(187, 607) }, { check("the wand opens the page for a whole desktop", editor.isPlanning) }),
            ({ click(105, 88) }, { check("click on a goal", Planner.shared.goal == .productive) }),
            ({ }, { check("ideas for this wallpaper", Planner.shared.page.count == 4) }),
            ({ click(390, 290) }, { check("click on an idea uses it", !editor.isPlanning && store.document.widgets != before.widgets && store.document.widgets.count > 2); store.undo(); check("and undo brings everything back", store.document.widgets == before.widgets) }),
            ({ click(72, 607) }, { check("the plus goes to the ready-made widgets", editor.tab == .gallery) }),
            ({ click(247, 182) }, { check("click on a ready-made widget adds it and shows the desktop", store.document.widgets.count == before.widgets.count + 1 && editor.tab == .widgets && editor.widgetID == store.document.widgets.last?.id); store.undo(); editor.widgetID = store.document.widgets[2].id }),
            ({ click(955, 125) }, { check("Edit widget opens the editor", editor.isEditing); before = store.document }),
            ({ drag(192, 323, 40, 30) }, {
                let old = before.widgets[2].elements[0], new = store.document.widgets[2].elements[0]
                check("drag an element", new.x > old.x + 5 && new.y > old.y + 2 && editor.elementID == new.id)
                store.undo()
                check("one undo puts the element back", store.document == before)
            }),
            ({ let part = store.document.widgets[2].elements[0].frame, corner = inside(part.maxX, part.maxY); drag(corner.x, corner.y, 40, 30) }, {
                let old = before.widgets[2].elements[0], new = store.document.widgets[2].elements[0]
                check("drag the corner of an element", new.width > old.width + 5 && new.height > old.height + 5 && new.x == old.x)
            }),
            ({ click(1037, 106) }, { check("click on the settings of the place", editor.elementPage == .place) }),
            ({ click(104, 656) }, { check("the list of parts opens", editor.isAdding && Snapshots.popover != nil) }),
            ({ click(67, 226, Snapshots.popover) }, { check("add a text", store.document.widgets[2].elements.last?.kind == .text && store.document.widgets[2].elements.count == before.widgets[2].elements.count + 1) }),
            ({ click(252, 656) }, { check("the whole widget is chosen again", editor.elementID == nil && editor.isEditing) }),
            ({
                store.changeWidget(editor.widgetID!) { widget in
                    let (w, h) = (widget.width, widget.height)
                    widget.elements = [(0.1, 0.15), (0.45, 0.3), (0.75, 0.7)].map { Presets.element(.symbol, w * $0.0, h * $0.1, w * 0.15, h * 0.15) }
                }
                before = store.document
            }, {}),
            ({ let w = editor.widget!; pull(w.width * 0.02, w.height * 0.03, w.width * 0.65, w.height * 0.5) }, { check("a box around two parts", editor.chosenIDs == Set(before.widgets[2].elements.prefix(2).map(\.id)) && store.document == before) }),
            ({ let w = editor.widget!; pull(w.width * 0.5, w.height * 0.36, w.width * 0.56, w.height * 0.47) }, {
                let old = before.widgets[2].elements, new = store.document.widgets[2].elements
                check("drag one and the other moves along", new[0].x > old[0].x + 2 && abs((new[0].x - old[0].x) - (new[1].x - old[1].x)) < 0.01 && abs((new[0].y - old[0].y) - (new[1].y - old[1].y)) < 0.01 && new[2] == old[2] && editor.chosen.count == 2)
                store.undo()
                check("one undo puts both back", store.document == before)
            }),
            ({ let w = editor.widget!, place = inside(w.width * 0.82, w.height * 0.77); click(place.x, place.y, nil, .shift) }, { check("Shift and a click adds a part", editor.chosen.count == 3) }),
            ({ let w = editor.widget!, place = inside(w.width * 0.17, w.height * 0.22); click(place.x, place.y, nil, .shift) }, { check("and lets one go", editor.chosenIDs == Set(before.widgets[2].elements.suffix(2).map(\.id))) }),
            ({ let w = editor.widget!; pull(w.width * 0.02, w.height * 0.03, w.width * 0.3, w.height * 0.25, .shift) }, { check("a box with Shift adds too", editor.chosen.count == 3) }),
            ({ let w = editor.widget!, place = inside(w.width * 0.17, w.height * 0.22); click(place.x, place.y) }, { check("a normal click chooses one", editor.chosenIDs == [before.widgets[2].elements[0].id]) }),
            ({ editor.pickAll() }, {}),
            ({ let place = inside(-8, -8); click(place.x, place.y) }, { check("a click next to it chooses nothing", editor.chosen.isEmpty && editor.isEditing && store.document == before); store.undo() }),
            ({ click(1076, 699) }, { check("Done goes back", !editor.isEditing) }),
            ({ editor.widgetID = store.document.widgets[0].id; before = store.document }, { Snapshots.capture(window.contentView, AppInfo.support.appendingPathComponent("zij.png")) }),
            ({ scroll(.infinity) }, {}),
            ({ click(954, 369) }, { check("Match wallpaper gives a look from the wallpaper", store.document.widgets[0].theme?.id == Theme.matchID); before = store.document }),
            ({ scroll(.infinity); click(954, 369) }, { check("Match wallpaper again gives another one", store.document != before && !editor.isEditing); before = store.document }),
            ({ scroll(.infinity); click(954, 405) }, { check("Surprise me", store.document != before && store.document.widgets[0].elements.map(\.frame.midX) != []); store.undo(); before = store.document }),
            // Back to the look from before: after some surprises there is a line more, and then everything below lies lower.
            ({ editor.opened = ["desktop"] }, {}),
            ({ scroll(.infinity) }, { Snapshots.capture(window.contentView, AppInfo.support.appendingPathComponent("zij2.png")) }),
            ({ click(865, 465) }, { check("click on another version changes to it", store.document.widgets[0].id == before.widgets[0].id && store.document.widgets[0].preset == before.widgets[0].versions[0].preset && store.document.widgets[0].centerX == before.widgets[0].centerX); store.undo(); store.undo(); store.undo(); editor.isEditing = true; editor.widgetPage = .background; editor.widgetID = store.document.widgets[2].id }),
            ({ store.changeWidget(editor.widgetID!) { $0.backdrop.shape = .hexagon; $0.fitShape() } }, {}),
            ({ click(866, 155) }, { check("the arrow next to a setting brings it back", editor.widget.map { $0.backdrop.shape == .rounded && $0.inset == 1 } == true); store.undo(); store.undo(); editor.isEditing = false; editor.widgetPage = .style; editor.widgetID = store.document.widgets[0].id; before = store.document }),
            ({ tool(2) }, { check("the bin on the preview removes the widget", store.document.widgets.count == before.widgets.count - 1 && !store.document.widgets.contains { $0.id == before.widgets[0].id }); store.undo(); editor.widgetID = nil }),
            ({ editor.tab = .gallery }, {}),
            ({ click(589, 73) }, { check("click on a category", editor.category == .weather); before = store.document }),
            ({ click(91, 145) }, { check("add a widget from the category", store.document.widgets.count == before.widgets.count + 1 && store.document.widgets.last?.elements.contains { $0.kind == .weather } == true) }),
            ({
                // Never the real reminders.
                Agenda.shared.complete = { _ in }
                store.change { $0.widgets = [Presets.widget("Reminders").copied()] }
                Agenda.shared.pretend(["Een", "Twee"].map { Agenda.Item(title: $0, colour: "", id: $0) })
            }, {}),
            ({ onDesktop(0, 60, 85) }, { check("a click on the words ticks off a reminder", Agenda.shared.ticked == ["Twee"]) }),
            ({ onDesktop(0, 28, 85) }, { check("a click on the circle takes it back", Agenda.shared.ticked.isEmpty && Agenda.shared.reminders.count == 2) }),
            // The line below it takes the keyboard; the made-up answer is no real reminder.
            ({ Agenda.shared.create = { title, _, _ in Agenda.Item(title: title, colour: "", id: title) }; onDesktop(0, 120, 113) }, { type("Drie\r", Desktop.shared.panel(store.document.widgets[0].id)) }),
            ({}, { check("type a reminder on the desktop", Agenda.shared.reminders.last?.title == "Drie") }),
            ({ store.change { $0.widgets = [Presets.widget("To-do list").copied()] } }, {}),
            ({ onDesktop(0, 120, 56) }, { type("Brood\r", Desktop.shared.panel(store.document.widgets[0].id)) }),
            ({ onDesktop(0, 60, 56) }, { check("type a task and tick it off", Live.shared.tasks(store.document.widgets[0].elements[1].id).map(\.isDone) == [true]) }),
            ({ store.change { $0.widgets = ["Note", "Focus timer", "Habits", "Wheel of choices", "Month calendar"].map { Presets.widget($0).copied() } } }, {
                check("widgets to click are above the desktop icons, others below", store.document.widgets.allSatisfy { widget in
                    guard let panel = Desktop.shared.panel(widget.id) else { return false }
                    return panel.ignoresMouseEvents != widget.isInteractive && (panel.level.rawValue > Int(CGWindowLevelForKey(.desktopIconWindow))) == widget.isInteractive
                })
            }),
            ({ onDesktop(1, 90, 90) }, { check("start the timer", Live.shared.session(part(1).id).ends != nil) }),
            ({ onDesktop(1, 90, 90) }, { check("pause the timer", Live.shared.session(part(1).id).left != nil) }),
            ({ onDesktop(2, 30, 60) }, { check("tick a habit", Live.shared.days(part(2, 1).id) == [Live.day(Live.habitDay(Date()))]) }),
            ({ onDesktop(0, 60, 60) }, {
                check("a click in the note takes the keyboard", Desktop.shared.panel(store.document.widgets[0].id)?.firstResponder is NSTextView)
                type("hoi", Desktop.shared.panel(store.document.widgets[0].id))
            }),
            ({ onDesktop(3, 115, 70) }, {}), ({}, {}), ({}, {}), ({}, {}),
            ({}, {
                // To look at: the wheel after a turn, the ticked habit, the paused timer.
                for (index, name) in ["note", "timer", "habits", "wheel"].enumerated() {
                    Snapshots.capture(Desktop.shared.panel(store.document.widgets[index].id)?.contentView, AppInfo.support.appendingPathComponent(name + ".png"))
                }
            }),
            ({}, { check("write a note", Live.shared.note(part(0).id) == "hoi") }),
            ({ store.change { $0.widgets = ["Three in a row", "Cat"].map { Presets.widget($0).copied() } } }, {}),
            ({ onDesktop(0, 86, 96); onDesktop(1, 85, 85) }, {
                for (index, name) in ["game", "pet"].enumerated() { Snapshots.capture(Desktop.shared.panel(store.document.widgets[index].id)?.contentView, AppInfo.support.appendingPathComponent(name + ".png")) }
            }),
            // A stack turns with the wheel and with its dots, a folder opens with a click.
            ({
                store.change { $0.widgets = ["Moon", "Clock with hands", "Battery"].map { Presets.widget($0).copied() }; $0.widgets[0].centerX = 0.3 }
                before = store.document
                editor.widgetID = before.widgets[0].id
                editor.makeStack([before.widgets[0].id, before.widgets[1].id])
            }, {
                let ids = before.widgets.map(\.id), first = Desktop.shared.panel(ids[0])
                check("a stack shows one widget, which hears the mouse", first?.isVisible == true && first?.ignoresMouseEvents == false && first?.dots.isHidden == false && Desktop.shared.panel(ids[1]) == nil)
                if let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -1, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)) { first?.sendEvent(wheel) }
            }),
            ({}, { check("the wheel brings the next one", Desktop.shared.panel(before.widgets[0].id) == nil && Desktop.shared.panel(before.widgets[1].id)?.alphaValue == 1) }),
            ({
                guard let panel = Desktop.shared.panel(before.widgets[1].id) else { return }
                click(panel.dots.frame.midX - 6, panel.frame.height - panel.dots.frame.midY, panel)
            }, { check("a click on a dot brings that one", Desktop.shared.panel(before.widgets[0].id)?.isVisible == true && Desktop.shared.panel(before.widgets[1].id) == nil) }),
            ({ editor.chooseNothing(); editor.putInFolder([before.widgets[2].id]) }, { check("in a closed folder", Desktop.shared.panel(before.widgets[2].id) == nil && store.document.widgets.last?.isFolder == true) }),
            ({ onDesktop(3, 85, 70) }, { check("a click opens the folder", Desktop.shared.panel(before.widgets[2].id)?.isVisible == true) }),
            ({ onDesktop(3, 85, 150) }, { check("a click on its name closes it", Desktop.shared.panel(before.widgets[2].id) == nil) }),
            // Hold Option above a widget on the desktop. The key and the place of the mouse are told by the test.
            ({ store.change { $0.widgets = ["Clock with date", "Cat"].map { Presets.widget($0).copied() }; $0.widgets[0].centerX = 0.3; $0.widgets[1].centerX = 0.7 } }, {
                let reach = Reach.shared, all = store.document.widgets, places = all.map(Desktop.frame).map { CGPoint(x: $0.midX, y: $0.midY) }
                func panel(_ index: Int) -> WidgetPanel? { Desktop.shared.panel(all[index].id) }
                // Also when the window of someone lies in front of them.
                all.indices.forEach { panel($0)?.isPaused = false }
                reach.look(at: places[0], key: false) { true }
                check("without the key the desktop stays as it is", reach.held == nil && panel(0)?.ignoresMouseEvents == true)
                reach.look(at: places[0], key: true) { false }
                check("not through a window that lies in front", reach.held == nil && panel(0)?.ignoresMouseEvents == true)
                reach.look(at: places[1], key: true) { true }
                check("a widget that can be clicked is taken as well", reach.held == all[1].id && panel(1)?.isHeld == true)
                reach.look(at: places[0], key: true) { true }
                check("with Option the widget hears the mouse", reach.held == all[0].id && panel(0)?.ignoresMouseEvents == false && panel(1)?.isHeld == false && (panel(0)?.level.rawValue ?? 0) > Int(CGWindowLevelForKey(.desktopIconWindow)))
                let titles = panel(0)?.gripMenu?.items.map(\.title) ?? []
                check("its menu has everything", [L("Edit…"), L("Duplicate"), L("Change to"), L("Keep as my own widget"), L("Hide"), L("Remove")].allSatisfy(titles.contains))
                Desktop.shared.setArranging(true)
                check("arranging takes over", reach.held == nil && panel(0)?.level == .floating && panel(0)?.ignoresMouseEvents == false)
                Desktop.shared.setArranging(false)
                check("and gives it back", panel(0)?.ignoresMouseEvents == true)
                reach.look(at: places[0], key: true) { true }
                before = store.document
                if let menu = panel(0)?.gripMenu, let index = menu.items.firstIndex(where: { $0.title == L("Hide") }) { menu.performActionForItem(at: index) }
                check("hide it from that menu", store.document.widgets[0].visible == false && panel(0) == nil)
                store.undo()
                all.indices.forEach { panel($0)?.isPaused = false }
                // Taken away and brought back while the key is still down.
                reach.look(at: places[0], key: true) { true }
                check("held again after undo", reach.held == all[0].id && panel(0)?.isHeld == true && panel(0)?.ignoresMouseEvents == false)
                store.change { $0.widgets = [] }
                reach.look(at: places[0], key: true) { true }
                check("nothing left to hold", reach.held == nil)
                store.undo()
                all.indices.forEach { panel($0)?.isPaused = false }
                for step in 0..<1000 { reach.look(at: places[step % 2], key: step % 3 != 0) { true } }
                reach.look(at: .zero, key: false) { true }
                check("back again, and let go", panel(0)?.ignoresMouseEvents == true && reach.held == nil)
            }),
            ({ editor.isEditing = false; Desktop.shared.onEdit?(store.document.widgets[0].id) }, { check("edit from the desktop opens the editor", editor.isEditing && editor.widgetID == store.document.widgets[0].id && window.isVisible); editor.isEditing = false }),
            // Turn it on the desktop itself, with the round button at its corner.
            ({ store.change { $0.widgets = ["Clock with date", "Note"].map { Presets.widget($0).copied() }; $0.widgets[0].centerX = 0.3; $0.widgets[1].centerX = 0.7 }; Desktop.shared.setArranging(true) }, {
                func widget() -> Widget { store.document.widgets[0] }
                /// A place on the widget, from its middle, right and down, however it is turned.
                func spot(_ x: Double, _ y: Double, _ degrees: Double? = nil) -> CGPoint {
                    let frame = Desktop.frame(of: widget()), a = (degrees ?? widget().rotation) * .pi / 180
                    return CGPoint(x: frame.midX + x * cos(a) - y * sin(a), y: frame.midY - x * sin(a) - y * cos(a))
                }
                let panel = Desktop.shared.panel(widget().id), size = widget().size, x = -size.width / 2 - 5, y = size.height / 2 + 5, old = Desktop.frame(of: widget())
                before = store.document
                panel?.pull(spot(x, y), stride(from: 5.0, through: 30, by: 5).map { spot(x, y, $0) })
                check("turn a widget on the desktop", widget().rotation == 30 && abs(Desktop.frame(of: widget()).midX - old.midX) < 1.5 && widget().scale == before.widgets[0].scale)
                // macOS puts windows on whole points.
                let room = Desktop.frame(of: widget()).insetBy(dx: -Desktop.margin, dy: -Desktop.margin)
                check("its window is large enough", panel.map { $0.frame.insetBy(dx: -1, dy: -1).contains(room) && room.insetBy(dx: -1, dy: -1).contains($0.frame) } == true)
                panel?.pull(spot(x, y), [spot(x, y, 200)])
                check("over the top", widget().rotation == -160)
                let scale = widget().scale, still = spot(-size.width / 2, -size.height / 2), corner = spot(size.width / 2, size.height / 2)
                panel?.pull(corner, [spot(size.width / 2 + 40, size.height / 2 + 40)])
                let grown = widget().size, kept = spot(-grown.width / 2, -grown.height / 2)
                check("resize a turned widget", widget().scale > scale && widget().rotation == -160 && hypot(kept.x - still.x, kept.y - still.y) < 2.5)
                let place = Desktop.frame(of: widget())
                panel?.pull(spot(0, 0), [CGPoint(x: spot(0, 0).x + 60, y: spot(0, 0).y - 40)], .command)
                check("move a turned widget", abs(Desktop.frame(of: widget()).midX - place.midX - 60) < 1.5 && abs(Desktop.frame(of: widget()).midY - place.midY + 40) < 1.5)
                for _ in 0..<4 { store.undo() }
                check("every step can be undone", store.document == before)
                if let turns = panel?.gripMenu?.items.first(where: { $0.title == L("Rotate") })?.submenu {
                    turns.performActionForItem(at: 0)
                    check("a quarter from the menu", widget().rotation == 90)
                    turns.performActionForItem(at: 2)
                    check("and straight again", widget().rotation == 0)
                } else { check("the menu can turn", false) }
                Desktop.shared.setArranging(false)
                store.changeWidget(store.document.widgets[1].id) { $0.rotation = 25 }
            }),
            ({ onDesktopTurned(1) }, {
                let panel = Desktop.shared.panel(store.document.widgets[1].id)
                check("a click in a turned note takes the keyboard", panel?.firstResponder is NSTextView)
                type("schuin", panel)
            }),
            ({}, { check("write in a turned note", Live.shared.note(part(1).id) == "schuin"); editor.tab = .widgets; editor.isEditing = false; editor.widgetID = store.document.widgets[0].id }),
            // The same button in the preview.
            ({ before = store.document; let (x, y) = turner(); drag(x, y, 60, 40) }, {
                check("turn a widget in the preview", store.document.widgets[0].rotation != 0 && store.document.widgets[0].scale == before.widgets[0].scale && abs(store.document.widgets[0].centerX - before.widgets[0].centerX) < 0.002)
                Snapshots.capture(window.contentView, AppInfo.support.appendingPathComponent("gedraaid.png"))
                store.undo()
                check("one undo puts it straight", store.document == before)
            }),
            ({ let (x, y) = turner(); click(x, y) }, { check("a click on the button turns nothing", store.document == before) }),
            ({ editor.opened = ["desktop"] }, { scroll(.infinity); Snapshots.capture(window.contentView, AppInfo.support.appendingPathComponent("graden.png")) }),
            ({ click(1065, 271) }, { (window.firstResponder as? NSTextView)?.selectAll(nil); type("270\r") }),
            ({}, { check("type the degrees", store.document.widgets[0].rotation == -90); window.makeFirstResponder(nil) }),
            ({ store.change { $0.widgets = ["Three in a row", "Cat"].map { Presets.widget($0).copied() } } }, {}),
            ({ editor.tab = .widgets; editor.chooseNothing() }, {}),
            ({ sidebar(3) }, { check("the page with desktops opens", editor.isChoosing) }),
            ({ click(1008, 70) }, { Snapshots.capture(window.contentView, AppInfo.support.appendingPathComponent("profielen.png")); check("keep this desktop", Desktops.shared.all.count == 1 && Desktops.shared.currentID != nil) }),
            ({ click(900, 70) }, { check("an empty desktop next to it", Desktops.shared.all.count == 2 && store.document.widgets.isEmpty) }),
            ({ click(200, 200) }, { check("one click changes the desktop", Desktops.shared.currentID == Desktops.shared.all[0].id && store.document.widgets.count == 2) }),
            ({ click(357, 342) }, {
                check("name, time and sharing open", Snapshots.popover != nil)
                Desktops.shared.setStart(Desktops.shared.all[0].id, 540)
                for day in [1, 7] { Desktops.shared.toggleDay(day, Desktops.shared.all[0].id) }
            }),
            ({}, { Snapshots.capture(Snapshots.popover?.contentView, AppInfo.support.appendingPathComponent("options.png")) }),
            // Someone new: a choice first, and the explanation only when there is something on the desktop.
            ({ Snapshots.popover?.close(); editor.isChoosing = false; store.change { $0.widgets = [] }; Tour.shared.start() }, { check("the first card asks how to begin", Tour.shared.asks) }),
            ({ Tour.shared.beginWithGallery() }, { check("choose widgets", Tour.shared.step == nil && Tour.shared.isWaiting && editor.tab == .gallery) }),
            ({ editor.addFromGallery(Presets.widget("Battery")) }, { check("then how to go on, with that widget chosen", Tour.shared.step == .change && editor.widgetID == store.document.widgets.first?.id && !Tour.shared.asks) }),
            ({ Tour.shared.next(); Tour.shared.next() }, { check("two cards and done", Tour.shared.step == nil && !Tour.shared.isWaiting) }),
            ({ store.change { $0.widgets = [] }; Tour.shared.start(); Tour.shared.beginWithPlan() }, { check("a whole desktop, with ideas at once", editor.isPlanning && Planner.shared.goal != nil) }),
            ({}, { check("the ideas are there", !Planner.shared.page.isEmpty); if let idea = Planner.shared.page.first { Planner.shared.use(idea) } }),
            ({}, { check("the same after a whole desktop", Tour.shared.step == .change && editor.widget != nil); Tour.shared.finish() }),
            ({ store.change { $0.widgets = [] }; Tour.shared.start(); Tour.shared.finish(); store.undo() }, { check("skipped is skipped", Tour.shared.step == nil && !Tour.shared.isWaiting) }),
            // Several widgets at once: with Shift in the preview, with a box, and on the desktop itself.
            ({ store.change { $0.widgets = ["Battery", "Moon", "Battery"].enumerated().map { index, name in var new = Presets.widget(name).copied(); new.click = nil; (new.centerX, new.centerY, new.scale) = (0.25 + Double(index) * 0.25, 0.55, 0.8); return new } }; editor.tab = .widgets; editor.chooseNothing() }, {}),
            ({ let (x, y) = middle(0); click(x, y) }, {}),
            ({ let (x, y) = middle(1); click(x, y, nil, .shift) }, {
                check("a click with Shift adds a widget", editor.chosenWidgets.count == 2)
                Snapshots.capture(window.contentView, AppInfo.support.appendingPathComponent("samen.png"))
                before = store.document
            }),
            ({ let (x, y) = middle(1); drag(x, y, 50, 70) }, {
                let a = Desktop.frame(of: store.document.widgets[0]), b = Desktop.frame(of: store.document.widgets[1]), oldA = Desktop.frame(of: before.widgets[0]), oldB = Desktop.frame(of: before.widgets[1])
                check("drag one and both move", abs(a.minX - oldA.minX) > 20 && abs((a.minX - oldA.minX) - (b.minX - oldB.minX)) < 2 && abs((a.minY - oldA.minY) - (b.minY - oldB.minY)) < 2 && store.document.widgets[2] == before.widgets[2])
                store.undo()
                check("one undo puts both back", store.document == before)
            }),
            ({ let (x, y) = middle(2); click(x, y) }, { check("a normal click lets the others go", editor.chosenWidgetIDs == [store.document.widgets[2].id]) }),
            ({ drag(40, 100, 730, 400) }, { check("a box around them", editor.chosenWidgets.count == 3); type("\u{1b}") }),
            ({ editor.pickAllWidgets(); editor.chooseNothing() }, { check("nothing chosen", editor.chosenWidgets.isEmpty) }),
            ({ Desktop.shared.setArranging(true) }, {
                let desktop = Desktop.shared, all = store.document.widgets, places = all.map(Desktop.frame), centres = places.map { CGPoint(x: $0.midX, y: $0.midY) }
                func panel(_ index: Int) -> WidgetPanel? { desktop.panel(all[index].id) }
                before = store.document
                panel(0)?.pull(centres[0], [], .shift)
                panel(1)?.pull(centres[1], [], .shift)
                check("Shift chooses several on the desktop", desktop.picked == [all[0].id, all[1].id] && panel(1)?.isPicked == true && panel(2)?.isPicked == false)
                let titles = panel(0)?.gripMenu?.items.map(\.title) ?? []
                check("and their menu is about all of them", titles.contains(L("In line with each other")) && !titles.contains(L("Edit…")))
                panel(0)?.pull(centres[0], [CGPoint(x: centres[0].x + 20, y: centres[0].y + 10), CGPoint(x: centres[0].x + 44, y: centres[0].y + 61)], .command)
                let now = store.document.widgets.map(Desktop.frame)
                check("they move together there too", (0..<2).allSatisfy { abs(now[$0].minX - places[$0].minX - 44) < 2 && abs(now[$0].minY - places[$0].minY - 61) < 2 } && now[2] == places[2])
                check("and their windows with them", (0..<2).allSatisfy { index in panel(index).map { abs($0.frame.midX - now[index].midX) < 2 && !$0.follows } == true })
                store.undo()
                check("one step back", store.document == before)
                panel(1)?.pull(centres[1], [], .shift)
                check("Shift again leaves one out", desktop.picked == [all[0].id])
                panel(2)?.pull(centres[2], [])
                check("a normal click lets go", desktop.picked.isEmpty)
                panel(0)?.pull(centres[0], [], .shift)
                panel(2)?.pull(centres[2], [], .shift)
                if let menu = panel(0)?.gripMenu, let index = menu.items.firstIndex(where: { $0.title == L("Remove") }) { menu.performActionForItem(at: index) }
                check("remove them together", store.document.widgets.map(\.id) == [all[1].id] && desktop.picked.isEmpty)
                store.undo()
                desktop.togglePick(all[0].id)
                desktop.setArranging(false)
                check("done lets go", desktop.picked.isEmpty && panel(0)?.ignoresMouseEvents == true)
                // Quick clicks: the widget did not hear them, Widiko did.
                let reach = Reach.shared
                all.indices.forEach { panel($0)?.isPaused = false }
                reach.clicked(at: centres[0], adds: true) { true }
                reach.clicked(at: centres[1], adds: true) { true }
                reach.clicked(at: centres[2], adds: true) { false }
                check("quick clicks with Shift, not through a window", desktop.picked == [all[0].id, all[1].id] && panel(0)?.ignoresMouseEvents == false)
                reach.clicked(at: CGPoint(x: 5, y: 5), adds: true) { true }
                check("beside them with Shift changes nothing", desktop.picked.count == 2)
                reach.clicked(at: CGPoint(x: 5, y: 5), adds: false) { true }
                check("a click beside them lets go", desktop.picked.isEmpty && panel(0)?.ignoresMouseEvents == true)
                for step in 0..<500 { reach.clicked(at: centres[step % 3], adds: true) { true } }
                desktop.letGo()
                check("five hundred clicks", all.indices.allSatisfy { panel($0)?.isPicked == false })
            }),
            // What a widget does, and the widgets of macOS.
            ({ editor.tab = .gallery }, { Snapshots.capture(window.contentView, AppInfo.support.appendingPathComponent("lijst.png")) }),
            ({ let place = about(); click(place.x, place.y) }, { check("the small i explains a widget", Snapshots.popover != nil); Snapshots.capture(Snapshots.popover?.contentView, AppInfo.support.appendingPathComponent("uitleg.png")); check("and adds nothing", editor.tab == .gallery) }),
            ({ Snapshots.popover?.close(); editor.replaceMacWidgets() }, { check("the page for the widgets of macOS", editor.isReplacing && editor.tab == .widgets) }),
            ({ click(100, 190); click(300, 190) }, { Snapshots.capture(window.contentView, AppInfo.support.appendingPathComponent("mac.png")); before = store.document }),
            ({ click(1013, 658) }, {
                check("two chosen, two on the desktop", store.document.widgets.count == before.widgets.count + 2 && editor.isReplacing)
                Snapshots.capture(window.contentView, AppInfo.support.appendingPathComponent("mac-verberg.png"))
                editor.isReplacing = false
            }),
            ({ editor.tab = .gallery }, {}),
            ({ click(129, 73); type("moon") }, { check("type in the search field", editor.query == "moon") })
        ]
        // With a Velieko to talk to: only its clock, because its card moves the others along.
        if Neighbour.shared.canEdit, let screen = editor.screen {
            let neighbour = Neighbour.shared, k = 774.0 / screen.frame.width
            var old = VeliekoClock()
            func spot(_ corner: Bool) -> (Double, Double) {
                let whole = neighbour.clock.whole(in: screen.frame.size)
                return (20 + (corner ? whole.maxX * k + 3 : whole.midX * k), 58 + (screen.frame.height - (corner ? whole.minY : whole.midY)) * k + (corner ? 3 : 0))
            }
            steps = [
                ({ store.change { $0.widgets = [] }; neighbour.change { $0 = VeliekoClock(); $0.isOn = true } }, { old = neighbour.clock }),
                ({ click(303, 607) }, { check("click on the card of the clock", editor.isClock) }),
                ({ editor.chooseNothing(); let (x, y) = spot(false); drag(x, y, 90, 60) }, {
                    check("drag Velieko's clock", editor.isClock && neighbour.clock.x > old.x + 0.05 && neighbour.clock.y < old.y - 0.05)
                }),
                ({ let (x, y) = spot(true); drag(x, y, 60, 30) }, { check("make Velieko's clock larger", neighbour.clock.size > old.size + 0.01) }),
                ({}, {}), ({}, {}),
                ({ neighbour.refresh() }, { check("Velieko took it over", neighbour.clock.size > old.size + 0.01 && Velieko.read()?.clock == neighbour.clock); editor.undo(); editor.undo(); check("two steps back", neighbour.clock == old) }),
                ({}, {}), ({}, {}), ({}, { check("also in Velieko", Velieko.read()?.clock == old) })
            ]
        }
        func next(_ index: Int) {
            guard index < steps.count else {
                print(failures == 0 ? "All good" : "\(failures) failed")
                return NSApp.terminate(nil)
            }
            steps[index].0()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { steps[index].1(); next(index + 1) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { frame = window.frame; next(0) }
    }
}
#endif
