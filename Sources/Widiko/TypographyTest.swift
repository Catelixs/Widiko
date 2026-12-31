#if DEBUG
import AppKit
import SwiftUI

/// The letters of the widgets, the room between their texts, the explanations and the colours of the window.
extension SelfTest {
    static func typography(_ folder: URL) {
        letters(folder)
        gaps()
        hints()
        readable()
        translated()
    }

    /// Reads the code itself: a text without a Dutch one would be English in the middle of a Dutch window.
    private static func translated() {
        let code = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let files = ((try? FileManager.default.contentsOfDirectory(at: code, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "swift" && !$0.lastPathComponent.contains("Test") && $0.lastPathComponent != "Localization.swift" }
        let pattern = try! NSRegularExpression(pattern: #"\bL\("((?:[^"\\]|\\.)*)""#)
        var count = 0, lost: Set<String> = []
        for text in files.compactMap({ try? String(contentsOf: $0, encoding: .utf8) }) {
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let english = Range(match.range(at: 1), in: text).map { text[$0].replacingOccurrences(of: #"\""#, with: "\"").replacingOccurrences(of: #"\n"#, with: "\n") } ?? ""
                count += 1
                if Translations.dutch[english] == nil { lost.insert(english) }
            }
        }
        lost.formUnion(Typography.all.map(\.id).filter { Translations.dutch[$0] == nil })
        check("every text has a Dutch one (\(count)) \(lost.sorted())", count > 900 && lost.isEmpty)
    }

    private static func letters(_ folder: URL) {
        let own = Typography.all.map(\.font).filter { !$0.isEmpty && !Fonts.designs.contains($0) }
        check("the fonts that come along are there: \(own)", own.count == 6 && own.allSatisfy { Fonts.families.contains($0) })
        let needed = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:.,-éèëïöü%".utf16)
        let lost = own.filter { family in
            guard let font = NSFont(name: family, size: 20) ?? NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 20) else { return true }
            var glyphs = [CGGlyph](repeating: 0, count: needed.count)
            return !CTFontGetGlyphsForCharacters(font, needed, &glyphs, needed.count)
        }
        check("they have all letters of English and Dutch \(lost)", lost.isEmpty)
        let licences = Fonts.folder.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? []
        check("every font has its licence next to it", licences.filter { $0.hasSuffix(".ttf") }.count == 6 && licences.filter { $0.hasSuffix("OFL.txt") }.count == 6)

        for letters in Typography.all where letters != .designed {
            let wrong = Presets.all.filter { preset in
                let old = preset.widget, new = letters.applied(to: old)
                let same = zip(old.elements, new.elements).allSatisfy { $0.fontSize == $1.fontSize && $0.frame == $1.frame && $0.color == $1.color && $0.kind == $1.kind }
                return !same || !new.lettered.isEmpty && Typography.of(new) != letters || !Typography.designed.applied(to: new).elements.elementsEqual(old.elements) { $0.font == $1.font && $0.italic == $1.italic && $0.weight == $1.weight && abs($0.spacing - $1.spacing) < 0.001 }
            }
            check("\(letters.id): only the letters change, and one click puts them back \(wrong.map(\.widget.name))", wrong.isEmpty)
        }

        let folder = folder.appendingPathComponent("letters-test")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = Store(folder: folder), desktops = Desktops(folder: folder, store: store)
        store.change { $0.widgets = [Presets.widget("Greeting")]; $0.letters = "Pixel" }
        store.saveNow()
        check("the chosen letters are there after a restart", Store(folder: folder).document.letters == "Pixel")
        desktops.saveCurrent()
        let first = desktops.all[0].id
        desktops.add(copy: false)
        check("an empty profile starts with the same letters", store.document.letters == "Pixel")
        store.change { $0.letters = "Poster" }
        desktops.show(first)
        check("every profile has its own letters", store.document.letters == "Pixel")
        let old = try? JSONDecoder().decode(Document.self, from: Data(#"{"widgets":[]}"#.utf8)), odd = try? JSONDecoder().decode(Document.self, from: Data(#"{"widgets":[],"letters":7}"#.utf8))
        check("a file from before has letters as designed, a wrong value too", old?.letters == "" && odd?.letters == "")

        let shared = Store.shared, editor = Editor.shared, kept = shared.document, chosen = editor.widgetID
        defer { shared.change { $0 = kept }; editor.widgetID = chosen; editor.tab = .widgets }
        shared.change { $0.widgets = ["Greeting", "Clock with date", "Month calendar"].map { Presets.widget($0).copied() }; $0.letters = "" }
        let before = shared.document
        editor.use(Typography.all[1], for: nil)
        check("one click changes all widgets", shared.document.widgets.allSatisfy { Typography.of($0)?.id == "Pixel" } && shared.document.letters == "Pixel")
        editor.add(Presets.widget("Note"))
        check("a new widget gets them too", shared.document.widgets.last.flatMap(Typography.of)?.id == "Pixel")
        shared.undo(); shared.undo()
        check("one undo each brings the old letters back", shared.document == before)
        editor.use(Typography.all[5], for: shared.document.widgets[0].id)
        check("only the chosen widget changes", Typography.of(shared.document.widgets[0])?.id == "Elegant" && shared.document.widgets.dropFirst().elementsEqual(before.widgets.dropFirst()) && shared.document.letters.isEmpty)
    }

    private static func gaps() {
        var some = 0
        for preset in Presets.all {
            let old = preset.widget
            guard let gap = old.lineGap else { continue }
            some += 1
            let range = old.lineGapRange
            func set(_ new: Double) -> Widget { var widget = old; widget.setLineGap(new); return widget }
            func middle(_ widget: Widget) -> Double { let all = widget.elements.map(\.frame); return Double(all.map(\.minY).min()! + all.map(\.maxY).max()!) }
            let low = set(range.lowerBound), high = set(range.upperBound), wild = [-1e9, 1e9, .infinity, .nan].map(set)
            let inside = ([low, high] + wild).allSatisfy { widget in widget.elements.allSatisfy { $0.frame.minY >= -0.6 && $0.frame.maxY <= widget.height + 0.6 || old.elements.contains { $0.frame.minY < 0 || $0.frame.maxY > old.height } } }
            var back = low
            back.setLineGap(gap)
            let same = zip(back.elements, old.elements).allSatisfy { abs($0.y - $1.y) < 0.01 }
            check("\(old.name): room between the texts \(range.lowerBound.whole) to \(range.upperBound.whole)", range.contains(gap) && inside && same && (low.lineGap ?? 9) <= range.lowerBound + 0.2 && old.elements.map(\.x) == low.elements.map(\.x))
        }
        check("many widgets have it (\(some)), Greeting for sure", some > 12 && Presets.widget("Greeting").lineGap != nil && Presets.widget("Month calendar").lineGap == nil)
        var greeting = Presets.widget("Greeting")
        greeting.setLineGap(3)
        check("the date comes close to the greeting", abs((greeting.lineGap ?? 0) - 3) < 0.01)
    }

    /// Every switch, list and slider tells what it does.
    private static func hints() {
        let store = Store.shared, editor = Editor.shared, kept = store.document, chosen = editor.widgetID
        defer { store.change { $0 = kept }; editor.isEditing = false; editor.widgetID = chosen; Translations.use(AppSettings.shared.values.language) }
        for language in ["en", "nl"] {
            Translations.use(language)
            Hints.missing = []
            // Every sort of part once, with what it shows; the same part in another widget has the same settings.
            var seen: Set<String> = []
            for (number, preset) in Presets.all.enumerated() {
                let widget = preset.widget.copied()
                let new = Set(widget.elements.filter { seen.insert("\($0.kind) \($0.weather) \($0.song) \($0.drawn) \($0.action) \($0.isCover)").inserted }.map(\.id))
                guard number == 0 || !new.isEmpty else { continue }
                store.change { $0.widgets = [widget] }
                editor.widgetID = widget.id
                for page in Finder.pages(for: widget) {
                    switch page {
                    case .part(let id, let place): if !new.contains(id) || number > 0 && place == .place { continue }
                    default: if number > 0 { continue }
                    }
                    autoreleasepool { _ = Finder.items(on: page, of: widget) }
                }
            }
            check("every setting tells what it does (\(language)) \(Hints.missing.sorted())", Hints.missing.isEmpty)
        }
        check("another language, another explanation", Hints.of("Glas") != nil && Hints.of("Glass") == nil)
    }

    private static func readable() {
        func over(_ top: NSColor, _ below: NSColor) -> NSColor {
            let t = top.usingColorSpace(.sRGB)!, b = below.usingColorSpace(.sRGB)!, a = t.alphaComponent
            return NSColor(srgbRed: t.redComponent * a + b.redComponent * (1 - a), green: t.greenComponent * a + b.greenComponent * (1 - a), blue: t.blueComponent * a + b.blueComponent * (1 - a), alpha: 1)
        }
        for theme in UITheme.allCases {
            for dark in [true, false] {
                var values = Preferences()
                values.uiTheme = theme
                let style = Style(values, dark: dark, mood: nil)
                var worst = (99.0, "")
                func see(_ name: String, _ one: NSColor, _ two: NSColor) { let now = Widget.contrast(one.usingColorSpace(.sRGB)!, two.usingColorSpace(.sRGB)!); if now < worst.0 { worst = (now, name) } }
                for back in style.colours where back.alphaComponent > 0.9 {
                    let card = over(style.box, back)
                    for (name, colour) in [("quiet", FamilyColour.quiet), ("notice", FamilyColour.notice)] { see(name, FamilyColour.fixed(colour, dark: dark), card) }
                }
                // Straight on the window.
                for back in style.colours where back.alphaComponent > 0.9 { see("small text on the window", over(NSColor(white: dark ? 1 : 0, alpha: 0.8), back), back) }
                see("button", NSColor(style.onAccent), style.accent)
                check("everything can be read in \(theme), \(dark ? "dark" : "light"): \((worst.0 * 10).rounded() / 10) \(worst.1)", worst.0 >= 4.5)
            }
        }
    }
}
#endif
