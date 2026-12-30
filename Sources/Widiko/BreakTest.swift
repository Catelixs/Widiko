#if DEBUG
import AppKit
import SwiftUI

/// `Widiko --break-test [first]`: tries to stop Widiko with what others can give it. Every number in every kind of widget gets
/// a value that makes no sense, through a shared file and through the file with widgets, and is drawn. When Widiko
/// stops halfway, the last line tells at what; the number in front of it plus one goes on after it.
/// `--break-test 2/4` does the second of four parts, so that they can run next to each other.
enum BreakTest {
    static let numbers: [Double] = [0, -1, 1e-300, 1e300, -1e300, 1e19]
    private static var count = 0, first = 0, failures = 0, drawn = 0, part = 0, parts = 1

    static func check(_ name: String, _ ok: Bool) {
        print(ok ? "ok    " : "FAILED", name)
        if !ok { failures += 1 }
    }

    static func run() -> Bool {
        setvbuf(stdout, nil, _IOLBF, 0)
        if let index = CommandLine.arguments.firstIndex(of: "--break-test"), CommandLine.arguments.count > index + 1 {
            let numbers = CommandLine.arguments[index + 1].split(separator: "/").compactMap { Int($0) }
            if numbers.count == 2, numbers[1] > 0, (1...numbers[1]).contains(numbers[0]) { (part, parts) = (numbers[0] - 1, numbers[1]) } else { first = numbers.first ?? 0 }
        }
        _ = NSApplication.shared
        if first == 0, part == 0 { others() }
        for kind in ElementKind.allCases {
            var widget = Widget(name: "x")
            var element = Element(kind)
            (element.width, element.height) = (150, 150)
            widget.elements = [element]
            widget.theme = Theme()
            widget.click = Click(.website, "example.com")
            attack(widget, "\(kind)")
        }
        // Every way a part can look has its own calculations.
        for preset in Presets.all.map(\.id) { attack(Presets.widget(preset), preset, [1e300, 0]) }
        print("drawn:", drawn, "of", count)
        print(failures == 0 ? "All good" : "\(failures) failed")
        return failures == 0
    }

    /// The same widget with one number changed, for every number in it.
    private static func attack(_ widget: Widget, _ name: String, _ values: [Double] = numbers) {
        guard let data = try? JSONEncoder().encode(widget), let json = try? JSONSerialization.jsonObject(with: data) else { return check("read " + name, false) }
        for path in paths(json) {
            for value in values {
                count += 1
                guard count > first, count % parts == part else { continue }
                drawn += 1
                let changed = set(json, path[...], value)
                print(count, name, path.map { "\($0)" }.joined(separator: "."), value)
                autoreleasepool {
                    guard let bytes = try? JSONSerialization.data(withJSONObject: changed), let own = try? JSONDecoder().decode(Widget.self, from: bytes) else { return }
                    draw(own)
                    let file: [String: Any] = ["format": 1, "isWidget": true, "name": "x", "widgets": [changed]]
                    if let plist = try? PropertyListSerialization.data(fromPropertyList: file, format: .binary, options: 0), let shared = try? SharedFile.read(plist).widgets.first { draw(shared) }
                }
            }
        }
    }

    private static func draw(_ widget: Widget) {
        let size = CGSize(width: widget.width * widget.scale, height: widget.height * widget.scale)
        _ = Desktop.frame(of: widget)
        let view = NSHostingView(rootView: WidgetView(widget: widget, theme: Theme(), k: widget.scale, isPlaced: true))
        view.frame = CGRect(origin: .zero, size: CGSize(width: min(size.width, 400), height: min(size.height, 400)))
        view.layoutSubtreeIfNeeded()
        if let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) { view.cacheDisplay(in: view.bounds, to: picture) }
    }

    private static func paths(_ json: Any) -> [[AnyHashable]] {
        if let all = json as? [String: Any] { return all.keys.sorted().flatMap { key in paths(all[key]!).map { [key as AnyHashable] + $0 } } }
        if let all = json as? [Any] { return all.indices.flatMap { index in paths(all[index]).map { [index as AnyHashable] + $0 } } }
        if let number = json as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { return [[]] }
        return []
    }

    private static func set(_ json: Any, _ path: ArraySlice<AnyHashable>, _ value: Double) -> Any {
        guard let key = path.first else { return value }
        if var all = json as? [String: Any], let key = key as? String { all[key] = set(all[key]!, path.dropFirst(), value); return all }
        if var all = json as? [Any], let index = key as? Int { all[index] = set(all[index], path.dropFirst(), value); return all }
        return json
    }

    private static func seconds(_ body: () -> Void) -> Double { let start = Date(); body(); return Date().timeIntervalSince(start) }

    private static func others() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Widiko-Break-\(UUID())", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func refuses(_ data: Data) -> Bool { (try? SharedFile.read(data)) == nil }

        print("a small file that says the same thing millions of times")
        for (widgets, elements, photos) in [(1, 1, 3_000_000), (1, 100_000, 1), (100_000, 1, 1), (300, 300, 300)] {
            let data = bomb(widgets: widgets, elements: elements, photos: photos)
            var file: SharedFile?
            let time = seconds { file = try? SharedFile.read(data) }
            let parts = file?.widgets.reduce(0) { $0 + $1.elements.reduce(1) { $0 + $1.photos.count } } ?? 0
            check("\(widgets) × \(elements) × \(photos), \(data.count / 1024) KB: \(String(format: "%.1f", time)) s, \(parts) kept", time < 2 && parts < 200_000)
        }

        print("saved steps, profiles and reminders with nonsense in them")
        var widget = Presets.widget("Clock")
        let steps = folder.appendingPathComponent("steps.json")
        let good = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(widget))) ?? [:]
        var odd = good as? [String: Any] ?? [:]
        for key in ["scale", "width", "height", "rotation"] { odd[key] = 1e300 }
        let mixed: [String: Any] = [widget.id.uuidString: ["widget": odd, "date": 1e300], "../../x": ["widget": good, "date": 0], UUID().uuidString: "text", UUID().uuidString: ["widget": 5]]
        try? JSONSerialization.data(withJSONObject: mixed).write(to: steps)
        let kept = SavedSteps(folder: folder)
        let old = kept.kept(of: widget)
        check("a step with impossible numbers comes back in a possible size", old.map { $0.scale.isFinite && $0.scale <= $0.scaleRange.upperBound && $0.box.width.isFinite && $0.box.width < 100_000 } ?? true)
        check("only real widgets have a step", kept.all.count <= 1 && kept.isDamaged)
        if let old { draw(old) }
        for text in ["", "[]", "null", "{\"a\":", String(repeating: "[", count: 100_000)] {
            try? Data(text.utf8).write(to: steps)
            check("steps that are \(text.prefix(6)): nothing, and it goes on", SavedSteps(folder: folder).all.isEmpty)
        }
        let time = seconds { for index in 0..<500 { widget.scale = 1 + Double(index % 10) / 100; kept.keep(widget) } }
        check("a step kept 500 times is one step, the last", kept.all[widget.id]?.widget == widget && kept.all.count == 1 && time < 1)
        kept.saveNow()
        check("and it is in the file", SavedSteps(folder: folder).all[widget.id]?.widget == widget)
        for (starts, ends, day, days) in [(-1, 5000, 9, [0, 8]), (1439, 0, 7, [1]), (0, 0, 0, [7]), (720, 720, 3, [3])] {
            let json: [String: Any] = ["id": UUID().uuidString, "name": "x", "widgets": [], "starts": starts, "ends": ends, "endDay": day, "days": days]
            guard let data = try? JSONSerialization.data(withJSONObject: json), let desktop = try? JSONDecoder().decode(SavedDesktop.self, from: data) else { check("a profile is read", false); continue }
            // Every hour of a year, with both nights the clocks change in it.
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            check("profile \(starts)–\(ends) always ends after it began", stride(from: 0, to: 365 * 24, by: 5).allSatisfy { hour in
                let now = start.addingTimeInterval(Double(hour) * 3600)
                guard let begin = desktop.moment(before: now), let end = desktop.end(before: now) else { return true }
                return end > begin && end.timeIntervalSince(begin) < 8.1 * 86400
            })
        }
        let agenda = Agenda.shared, real = agenda.complete
        var done: [String] = []
        agenda.complete = { done.append($0) }
        agenda.pretend((0..<100).map { .init(title: "\($0)", colour: "nonsense", id: "\($0)") })
        for _ in 0..<101 { for id in 0..<100 { agenda.tick("\(id)") } }
        agenda.finishNow()
        agenda.finishNow()
        check("a hundred reminders clicked 101 times are each done once", done.count == 100 && Set(done).count == 100 && agenda.reminders.isEmpty)
        agenda.complete = real

        print("things that are no file")
        let link = folder.appendingPathComponent("link.widiko"), pipe = folder.appendingPathComponent("pipe.widiko"), map = folder.appendingPathComponent("map.widiko")
        try? FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/dev/zero")
        mkfifo(pipe.path, 0o600)
        try? FileManager.default.createDirectory(at: map, withIntermediateDirectories: true)
        for file in [link, pipe, map] {
            let done = DispatchSemaphore(value: 0)
            var isRefused = false
            Thread.detachNewThread { isRefused = (try? SharedFile.read(file)) == nil; done.signal() }
            check(file.lastPathComponent + " is refused right away", done.wait(timeout: .now() + 3) == .success && isRefused)
        }

        print("what other programs say about the song")
        let music = Music.shared
        for value in [1e300, -1e300, Double.infinity, -.infinity, .nan, 0, 1e-300] {
            for key in ["Duration", "Total Time", "Playback Position"] {
                print("song", key, value)
                for name in ["a", "b"] {
                    var facts: [AnyHashable: Any] = ["Player State": "Playing", "Name": name, "Artist": "x", "Duration": 1000, "Playback Position": 5]
                    facts[key] = value
                    music.hear(facts, .spotify)
                    for preset in Presets.all where preset.widget.elements.contains(where: { $0.kind == .music }) { draw(preset.widget) }
                }
            }
        }
        music.hear(["Player State": 5, "Name": Data(), "Duration": "x"], .music)
        check("strange songs", true)

        print("the clock and the weather")
        for key in ["x", "y", "size", "dateX", "dateY", "dateSize", "opacity", "shadow", "thickness"] {
            for value in numbers {
                print("clock", key, value)
                guard let data = try? JSONSerialization.data(withJSONObject: ["isOn": true, key: value]), let clock = try? JSONDecoder().decode(VeliekoClock.self, from: data) else { continue }
                let drawing = VeliekoDrawing(clock: clock, now: Date()), places = drawing.places(in: CGSize(width: 1440, height: 900))
                _ = (drawing.digits(places.height, scale: 1), drawing.date(places.small, scale: 1))
            }
        }
        for value in numbers {
            print("weather", value)
            var weather = Forecast.sample
            (weather.temperature, weather.feels, weather.wind) = (value, value, value)
            weather.offset = Int.max
            for index in weather.days.indices { (weather.days[index].high, weather.days[index].low, weather.days[index].code) = (value, value, Int.min) }
            for part in WeatherPart.allCases { _ = weather.text(part) }
            let answer = "{\"utc_offset_seconds\":0,\"current\":{\"temperature_2m\":1,\"apparent_temperature\":1,\"wind_speed_10m\":1,\"relative_humidity_2m\":\(value),\"weather_code\":1,\"is_day\":1},\"daily\":{\"time\":[\(value)],\"weather_code\":[1],\"temperature_2m_max\":[1],\"temperature_2m_min\":[1],\"precipitation_probability_max\":[\(value)],\"sunrise\":[\(value)],\"sunset\":[1]}}"
            _ = (try? JSONDecoder().decode(Weather.Answer.self, from: Data(answer.utf8)))?.forecast(weather.place, metric: true)
        }
        check("strange weather", true)

        for value in numbers {
            print("timer", value)
            let timer = Element(.timer)
            for session in [Live.Session(ends: Date(timeIntervalSinceReferenceDate: value)), Live.Session(left: value)] { check("time left", (0...36_000).contains(Live.left(session, timer, now: Date()))) }
        }

        print("addresses that look like the right one")
        let bad = ["https://github.com/catelixs/Widiko/releases/download/%2e%2e/%2E%2E/x/Widiko.dmg", "https://github.com.evil.example/catelixs/Widiko/releases/download/v1/Widiko.dmg", "https://github.com@evil.example/catelixs/Widiko/releases/download/v1/Widiko.dmg",
                   "https://evil@github.com/catelixs/Widiko/releases/download/v1/Widiko.dmg", "https://github.com:8443/catelixs/Widiko/releases/download/v1/Widiko.dmg", "http://github.com/catelixs/Widiko/releases/download/v1/Widiko.dmg",
                   "https://github.com/catelixs/Widiko2/releases/download/v1/Widiko.dmg", "https://gıthub.com/catelixs/Widiko/releases/download/v1/Widiko.dmg", "file:///catelixs/Widiko/releases/download/v1/Widiko.dmg", "https://github.com\\@evil.example/catelixs/Widiko/releases/download/v1/x"]
        for text in bad { if let url = URL(string: text) { check("update from " + text, !Updater.isOurs(url)) } }
        for target in ["javascript:alert(1)", "file:///etc/passwd", "https://user@evil.example", "https://github.com:x@evil.example", "FILE://x", "shortcuts://run-shortcut?name=x", "x-apple.systempreferences:", "http:///x", "\u{0}https://a.b", "javascript://a.b/%0aalert(1)"] {
            let click = Click(.website, target)
            check("button to " + target.debugDescription, !click.isSafeToShare || ["http", "https"].contains(click.website?.scheme?.lowercased()))
        }
        for target in ["/Applications/../tmp/x.app", "/Applications/..", "/Applications/a.app/../../../tmp/x.app", "/applications/x.app", "/Applications/x.app/", "/Applications/x.app\u{0}", "/tmp/x.app", "~/Downloads/x.app", "/Applications/x.command"] {
            check("app " + target.debugDescription, !Click(.app, target).isSafeToShare)
        }
        for target in ["~/Downloads/x.command", "~/", "~root", "/", "~/Downloads/../.ssh", "/etc"] { check("folder " + target, !Click(.file, target).isSafeToShare) }

        print("where a moving picture was made")
        for (ending, data) in movingPictures() {
            let file = folder.appendingPathComponent("moving." + ending)
            try? data.write(to: file)
            let name = Images.add(file), kept = name.flatMap(Images.url).flatMap { try? Data(contentsOf: $0) }
            check("\(ending) still moves", name.map(Images.isMoving) == true && name.flatMap(Images.url).flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }.map(CGImageSourceGetCount) == 2)
            check("\(ending) tells nothing else", kept != nil && kept?.range(of: Data("SECRET".utf8)) == nil)
        }

        func part(_ kind: String, _ body: [UInt8]) -> [UInt8] { Array(kind.utf8) + (0..<4).map { UInt8(body.count >> ($0 * 8) & 255) } + body + (body.count % 2 == 1 ? [0] : []) }
        let inside = Array("WEBP".utf8) + part("VP8X", [0x0E] + [UInt8](repeating: 0, count: 9)) + part("ANIM", [1, 2, 3, 4, 5, 6]), hidden = part("EXIF", Array("SECRET!".utf8)) + part("XMP ", Array("SECRET".utf8))
        func whole(_ body: [UInt8]) -> Data { Data(Array("RIFF".utf8) + (0..<4).map { UInt8(body.count >> ($0 * 8) & 255) } + body) }
        var expected = inside
        expected[12] = 0x02
        check("webp tells nothing else", Moving.plain(whole(inside + hidden), "webp") == whole(expected))
        // Half a file, and a file with a wrong byte: no crash.
        for (ending, data) in movingPictures() + [("webp", whole(inside + hidden))] {
            for size in 0..<data.count { _ = Moving.plain(data.prefix(size), ending) }
            for index in data.indices { for value: UInt8 in [0, 0x7F, 0xFF] { var wrong = data; wrong[index] = value; _ = Moving.plain(wrong, ending) } }
        }
        check("damaged moving pictures", true)

        check("of two copies exactly one is the first", AppDelegate.isEarlier(getppid(), than: getpid()) && !AppDelegate.isEarlier(getpid(), than: getppid()) && !AppDelegate.isEarlier(getpid(), than: getpid()))

        print("names of photos that lead somewhere else")
        for name in ["../widgets.json", "..", ".", "/etc/passwd", "a/b"] { check("photo " + name, Images.url(name).map { $0.standardizedFileURL.deletingLastPathComponent().path == AppInfo.support.appendingPathComponent("Images").standardizedFileURL.path } ?? true) }
    }

    /// Two pictures each, with a hidden text.
    private static func movingPictures() -> [(String, Data)] {
        func made(_ type: String, _ group: CFString, _ delay: CFString) -> Data {
            let data = NSMutableData()
            guard let output = CGImageDestinationCreateWithData(data, type as CFString, 2, nil) else { return Data() }
            for colour in [NSColor.red, .blue] {
                guard let context = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                context.setFillColor(colour.cgColor)
                context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
                CGImageDestinationAddImage(output, context.makeImage()!, [group: [delay: 0.2]] as CFDictionary)
            }
            CGImageDestinationFinalize(output)
            return data as Data
        }
        var gif = made("com.compuserve.gif", kCGImagePropertyGIFDictionary, kCGImagePropertyGIFDelayTime), png = made("public.png", kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGDelayTime)
        // A comment before the end of the GIF, one after it, and a text at the end of the PNG.
        gif.removeLast()
        gif.append(contentsOf: [0x21, 0xFE, 6] + Array("SECRET".utf8) + [0, 0x3B] + Array("SECRET".utf8))
        let text = Array("tEXtGPS\0SECRET".utf8), sum = text.reduce(UInt32.max) { sum, byte in (0..<8).reduce(sum ^ UInt32(byte)) { value, _ in value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 } } ^ .max
        func four(_ value: UInt32) -> [UInt8] { (0..<4).reversed().map { UInt8(value >> ($0 * 8) & 255) } }
        png.insert(contentsOf: four(UInt32(text.count - 4)) + text + four(sum), at: png.count - 12)
        return [("gif", gif), ("png", png)]
    }

    /// A binary property list in which every item of a list is the same one, so it is tiny on the disk and enormous when it is read.
    private static func bomb(widgets: Int, elements: Int, photos: Int) -> Data {
        var objects: [Data] = []
        func add(_ data: Data) -> Int { objects.append(data); return objects.count - 1 }
        func ref(_ index: Int) -> [UInt8] { [UInt8(index >> 8 & 255), UInt8(index & 255)] }
        func head(_ kind: UInt8, _ count: Int) -> [UInt8] { count < 15 ? [kind | UInt8(count)] : [kind | 15, 0x12] + (0..<4).reversed().map { UInt8(count >> ($0 * 8) & 255) } }
        func text(_ text: String) -> Int { add(Data(head(0x50, text.utf8.count) + Array(text.utf8))) }
        func list(_ item: Int, _ count: Int) -> Int { add(Data(head(0xA0, count)) + Data((0..<count).flatMap { _ in ref(item) })) }
        func table(_ items: [(String, Int)]) -> Int { let keys = items.map { text($0.0) }; return add(Data(head(0xD0, items.count) + keys.flatMap(ref) + items.flatMap { ref($0.1) })) }
        let photo = list(text("a photo with a name.png"), photos), element = table([("kind", text("image")), ("more", photo), ("image", text("first.png"))])
        let widget = table([("name", text("x")), ("elements", list(element, elements))])
        let top = table([("format", add(Data([0x10, 1]))), ("name", text("x")), ("widgets", list(widget, widgets))])
        var file = Data("bplist00".utf8), places: [Int] = []
        for object in objects { places.append(file.count); file.append(object) }
        let table = file.count
        for place in places { file.append(contentsOf: (0..<4).reversed().map { UInt8(place >> ($0 * 8) & 255) }) }
        func long(_ value: Int) -> [UInt8] { (0..<8).reversed().map { UInt8(value >> ($0 * 8) & 255) } }
        file.append(contentsOf: [0, 0, 0, 0, 0, 0, 4, 2] + long(objects.count) + long(top) + long(table))
        return file
    }
}
#endif
