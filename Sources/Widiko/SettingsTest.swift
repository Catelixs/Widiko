import SwiftUI

/// `Widiko --settings-test` (with `WIDIKO_HOME`): uses every control of every part of every ready-made widget, and looks whether
/// the picture changes. A setting that does nothing has to be grey with a reason, and a grey one may not do anything.
enum Probe {
    struct Control {
        let title: String
        let isEnabled: Bool
        /// Different ways to change it.
        let uses: [() -> Void]
    }

    #if DEBUG
    /// Only filled during the test: the controls that are on the screen now.
    static var found: [Control]?
    #endif

    static func note(_ title: String, _ isEnabled: Bool, _ uses: @autoclosure () -> [() -> Void]) {
        #if DEBUG
        if found != nil { found?.append(Control(title: title, isEnabled: isEnabled, uses: uses())) }
        #endif
    }
}

#if DEBUG
@MainActor enum SettingsTest {
    /// These do something that a picture cannot show: a sound, a moment, a movement, or glass.
    private static let elsewhere: Set<String> = Set(["Seconds per round", "Sound", "Go on by itself", "Every year", "Next photo after", "Mixed order", "Fade over", "Click for the next photo", "Speed of the GIF",
                                                     "Copy as", "Colours of its own", "Glass", "Behind mountains or people", "When you click", "Click", "Lock in place", "Minutes of break", "Name", "Player", "Turns while it plays", "Light around the widget"].map { L($0) })

    static func run() {
        let store = Store.shared, editor = Editor.shared
        let names = photos()
        var tests = Presets.all.map { ($0.id, $0.widget) }
        for kind in ElementKind.allCases {
            var widget = Widget(name: "")
            (widget.width, widget.height) = (356, 356)
            widget.elements = [Presets.fresh(kind, in: widget)]
            tests.append(("+ \(kind)", widget))
        }
        func variant(_ name: String, _ preset: String, _ change: (inout Widget) -> Void) {
            var widget = Presets.widget(preset)
            change(&widget)
            tests.append((name, widget))
        }
        for style in WidgetStyle.allCases { for preset in ["Moving colours", "Photo", "Month calendar"] { variant("\(preset), \(style)", preset) { $0 = style.applied(to: $0, Theme()) } } }
        for shape in BackdropShape.allCases { variant("Month calendar, \(shape)", "Month calendar") { $0.backdrop.shape = shape; $0.backdrop.gradient = true; $0.backdrop.borderWidth = 2; $0.fitShape() } }
        for part in SongPart.allCases where part != .all {
            for colours in part == .title || part == .buttons ? CoverColours.allCases : [.off] {
                variant("Loose \(part), \(colours)", "Music") { ($0.elements[0].song, $0.elements[0].coverColours) = (part, colours); $0.elements[0].fontSize = 18; $0.elements[0].lineWidth = 4 }
            }
        }
        for place in CoverPlace.allCases { variant("Music, \(place)", "Music") { $0.elements[0].coverPlace = place } }
        variant("Month calendar, solid", "Month calendar") { $0.backdrop.opacity = 1 }
        variant("Month calendar, clear", "Month calendar") { $0.backdrop.opacity = 0 }
        variant("Month calendar, photo", "Month calendar") { $0.backdrop.image = names.first ?? "" }

        var dead: [String: [String]] = [:], wrong: [String: [String]] = [:], count = 0
        // Every widget in a turn of its own: only then SwiftUI cleans up its views.
        func next() {
            guard !tests.isEmpty else { return finish() }
            let (name, original) = tests.removeFirst()
            DispatchQueue.main.async { autoreleasepool { use(name, original) }; next() }
        }
        func use(_ name: String, _ original: Widget) {
            var widget = original.copied()
            for index in widget.elements.indices {
                if widget.elements[index].kind == .image, let photo = names.first { widget.elements[index].photos = [photo] }
                if widget.elements[index].kind == .palette { Live.shared.add("#EF476FFF", widget.elements[index].id) }
            }
            store.change { $0.widgets = [widget] }
            editor.widgetID = widget.id
            var before = picture(widget)
            func test(_ place: String) { autoreleasepool { testPage(place) } }
            func testPage(_ place: String) {
                Probe.found = []
                let view = NSHostingView(rootView: Inspector(store: store, editor: editor).frame(width: 330))
                view.frame = CGRect(x: 0, y: 0, width: 330, height: 4000)
                view.layoutSubtreeIfNeeded()
                let controls = Probe.found ?? []
                Probe.found = nil
                // A view can be drawn more than once.
                var seen: Set<String> = []
                for control in controls.reversed() where !elsewhere.contains(control.title) && seen.insert(control.title).inserted {
                    count += 1
                    // A second hand moved, or an icon arrived.
                    let now = picture(widget)
                    before = now
                    var changes = false
                    let limit = control.isEnabled ? 4 : 14
                    for use in control.uses where !changes {
                        use()
                        changes = store.widget(widget.id).map { differ(picture($0), before, limit) } ?? true
                        store.change { $0.widgets = [widget] }
                        // Not the setting, but the second hand.
                        if changes, !control.isEnabled, differ(picture(widget), before, limit) { changes = false; break }
                    }
                    // At some hours, 12 and 24 hours look the same.
                    // A dark shadow on a dark widget, and the first colour of an own colour, look nearly the same: the settings below them do show.
                    let isFaint = control.title == L("Shadow") || control.title.hasPrefix(L("Own colour"))
                    if !changes, control.isEnabled, !isFaint, !(place == "time content" && control.title == L("Notation")) { dead["\(place) > \(control.title)", default: []].append(name) }
                    // This one is grey because it would not fit, not because nothing would happen.
                    if changes, !control.isEnabled, control.title != L("Text next to the icon") { wrong["\(place) > \(control.title)", default: []].append(name) }
                }
            }
            editor.opened = ["words", "colour", "calendar", "stat", "image", "timer", "symbol", "font", "backdrop"]
            editor.elementID = nil
            for page in WidgetPage.allCases {
                editor.widgetPage = page
                test("widget \(page)")
            }
            if widget.elements.count > 1 {
                editor.pickAll()
                test("several parts")
            }
            for element in widget.elements {
                editor.elementID = element.id
                for page in ElementPage.allCases {
                    editor.elementPage = page
                    test("\(element.kind) \(page)")
                }
            }
        }
        func finish() {
        print("\(count) settings used in \(total) widgets")
        for (title, all) in [("DOES NOTHING", dead), ("GREY BUT WORKS", wrong)] {
            for (key, names) in all.sorted(by: { $0.key < $1.key }) { print(title, key, "(\(names.count)):", names.prefix(4).joined(separator: "; ")) }
        }
        print(dead.isEmpty && wrong.isEmpty ? "All good" : "\(dead.count + wrong.count) problems")
        exit(dead.isEmpty && wrong.isEmpty ? 0 : 1)
        }
        let total = tests.count
        next()
    }

    /// A photo with a lot of detail, so every change shows.
    private static func photos() -> [String] {
        let renderer = ImageRenderer(content: SampleLandscape().frame(width: 500, height: 300))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("widiko-photo-\(UUID()).jpg")
        guard let image = renderer.nsImage?.tiffRepresentation.flatMap(NSBitmapImageRep.init)?.representation(using: .jpeg, properties: [:]) else { return [] }
        try? image.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        return Images.add(file).map { [$0] } ?? []
    }

    /// More than a soft pixel along a corner.
    private static func differ(_ a: Data, _ b: Data, _ limit: Int) -> Bool {
        guard a.count == b.count else { return true }
        var count = 0
        a.withUnsafeBytes { a in b.withUnsafeBytes { b in
            for i in 0..<a.count where abs(Int(a[i]) - Int(b[i])) > limit { count += 1 }
        } }
        return count > 60
    }

    private static func picture(_ widget: Widget) -> Data { autoreleasepool { draw(widget) } }

    private static func draw(_ widget: Widget) -> Data {
        // Behind the cover of a song is the background for when nothing plays: both have to be right.
        guard widget.elements.contains(where: { $0.coverFills || $0.coverColours != .off }) else { return drawn(widget) }
        Art.hidesSample = true
        defer { Art.hidesSample = false }
        let without = drawn(widget)
        Art.hidesSample = false
        return drawn(widget) + without
    }

    private static func drawn(_ widget: Widget) -> Data {
        // With room for shadows, on a background with colours: opacity has to show.
        let renderer = ImageRenderer(content: WidgetView(widget: widget, theme: Store.shared.document.theme, k: widget.scale, stage: .sample, isPlaced: true).padding(20).background(Scene(theme: Theme.all[5])))
        guard let image = renderer.cgImage, let data = image.dataProvider?.data else { return Data() }
        return data as Data
    }
}
#endif
