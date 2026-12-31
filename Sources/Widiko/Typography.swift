import CoreText
import SwiftUI

// Typography: the letters of one widget or of all of them with one click, and the room between its lines.

extension Fonts {
    /// The fonts that come with Widiko, all with an open licence (see docs/BRONNEN.md). Only for this app: nothing is installed on the Mac.
    static func register() {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "ttf" { CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) }
    }

    /// The open licence asks to name them.
    static let makers = "Pixelify Sans (Stefie Justprince), VT323 (Peter Hull), Playfair Display (Claus Eggers Sørensen), Bebas Neue (Dharma Type), Caveat (Pablo Impallari), Orbitron (Matt McInerney). SIL Open Font License 1.1"

    static var folder: URL? {
        if let inside = Bundle.main.resourceURL?.appendingPathComponent("Fonts"), FileManager.default.fileExists(atPath: inside.path) { return inside }
        #if DEBUG
        // Without an app around it, such as in the tests.
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Fonts")
        #else
        return nil
        #endif
    }
}

/// A way of writing for a whole widget.
struct Typography: Identifiable, Equatable {
    let id: String
    /// As in `Element.font`; empty is how every widget was designed.
    let font: String
    /// Room between the letters, as a part of their size.
    var spacing = 0.0

    var title: String { L(id) }

    static let designed = Typography(id: "As designed", font: "")
    static let all = [
        designed,
        Typography(id: "Pixel", font: "Pixelify Sans"),
        Typography(id: "Terminal", font: "VT323"),
        Typography(id: "Sleek", font: "system", spacing: -0.01),
        Typography(id: "Friendly", font: "rounded"),
        Typography(id: "Elegant", font: "Playfair Display"),
        Typography(id: "Poster", font: "Bebas Neue", spacing: 0.02),
        Typography(id: "Handwriting", font: "Caveat"),
        Typography(id: "Future", font: "Orbitron"),
        Typography(id: "Old book", font: "serif"),
        Typography(id: "Typing machine", font: "mono", spacing: -0.02)
    ]

    /// Which one this widget has now. Nil when its letters differ or were chosen by hand.
    static func of(_ widget: Widget) -> Typography? {
        let fonts = Set(widget.lettered.map { widget.elements[$0].font })
        guard fonts.count == 1, let font = fonts.first else { return nil }
        return all.first { $0.font == font }
    }

    /// Only the letters: sizes, colours and places stay. The thickness goes back to the design, so large and small keep their difference.
    func applied(to widget: Widget) -> Widget {
        var new = widget
        let reference = widget.reference
        for index in widget.lettered {
            let part = widget.elements[index], design = widget.original(of: part, in: reference)
            new.elements[index].weight = design.weight
            if font.isEmpty {
                (new.elements[index].font, new.elements[index].italic) = (design.font, design.italic)
                new.elements[index].spacing = design.fontSize > 0 ? design.spacing * part.fontSize / design.fontSize : design.spacing
            } else {
                (new.elements[index].font, new.elements[index].italic) = (font, false)
                new.elements[index].spacing = spacing * part.fontSize
            }
        }
        return new
    }
}

extension Widget {
    /// The parts with letters.
    var lettered: [Int] { elements.indices.filter { (elements[$0].kind.usesFont || elements[$0].kind == .analogClock) && elements[$0].withoutLetters == nil } }

    // MARK: The room between lines

    /// One line of text, or something small next to it.
    private var isLines: (Element) -> Bool {
        { part in
            switch part.kind {
            case .time, .date, .text, .countdown, .phrase, .symbol: return true
            case .weather: return ![.forecast, .sunPath].contains(part.weather)
            case .moon: return part.moon == .name
            case .stat: return part.drawn == .text
            default: return false
            }
        }
    }

    /// The parts below each other, from the top; what stands next to each other is one line. Empty when this widget has something else than lines.
    private var lines: [[Int]] {
        let parts = elements.indices.filter { !isCovered(by: elements[$0]) }
        guard parts.count > 1, parts.allSatisfy({ isLines(elements[$0]) && elements[$0].rotation == 0 }) else { return [] }
        var found: [[Int]] = []
        for index in parts.sorted(by: { elements[$0].frame.midY < elements[$1].frame.midY }) {
            let ink = ink(index)
            if let last = found.indices.last, found[last].contains(where: { let other = self.ink($0); return min(ink.high, other.high) - max(ink.low, other.low) > 0.5 * min(ink.high - ink.low, other.high - other.low) }) {
                found[last].append(index)
            } else { found.append([index]) }
        }
        return found.count > 1 && found.contains { $0.contains { elements[$0].kind.usesFont } } ? found : []
    }

    /// Where the letters of a part really are: they stand in the middle of a box that is often much higher.
    private func ink(_ index: Int) -> (low: Double, high: Double) {
        let part = elements[index]
        // More lines of text fill their box.
        let fills = [.text, .phrase].contains(part.kind) && part.height > part.fontSize * 2.2 || part.kind == .symbol || !part.kind.usesFont
        let half = fills ? part.height / 2 : min(part.height / 2, part.fontSize * 0.37)
        return (part.frame.midY - half, part.frame.midY + half)
    }

    private func edges(_ line: [Int]) -> (low: Double, high: Double) { (line.map { ink($0).low }.min() ?? 0, line.map { ink($0).high }.max() ?? 0) }

    /// The smallest room between two lines. Nil when there is nothing to change.
    var lineGap: Double? {
        let all = lines.map(edges)
        return zip(all, all.dropFirst()).map { $0.1.low - $0.0.high }.min()
    }

    /// Up to where every part is still inside the widget.
    var lineGapRange: ClosedRange<Double> {
        guard let gap = lineGap else { return 0...1 }
        let count = Double(lines.count - 1), parts = lines.flatMap { $0 }.map { elements[$0].frame }
        let room = max(0, min(parts.map { Double($0.minY) }.min() ?? 0, height - (parts.map { Double($0.maxY) }.max() ?? height)))
        return min(0, gap)...max(gap + room * 2 / count, gap, 1)
    }

    /// All lines closer to each other or further apart; their middle stays in its place.
    mutating func setLineGap(_ new: Double) {
        guard let gap = lineGap, new.isFinite else { return }
        let range = lineGapRange, by = min(max(new, range.lowerBound), range.upperBound) - gap, lines = lines
        for (row, line) in lines.enumerated() {
            for index in line { elements[index].y += by * (Double(row) - Double(lines.count - 1) / 2) }
        }
    }
}

// MARK: - Doing it

extension Editor {
    /// For the chosen widget, or for all of them and those that come after.
    func use(_ letters: Typography, for id: UUID?) {
        if let id { return store.changeWidget(id) { $0 = letters.applied(to: $0) } }
        store.change { document in
            document.widgets = document.widgets.map(letters.applied)
            document.letters = letters == .designed ? "" : letters.id
        }
    }

    /// The same small step for every text of one widget or of all.
    func changeLetters(of id: UUID?, _ group: String, _ body: (inout Widget) -> Void) {
        store.change(group: "letters\(group)\(id?.uuidString ?? "")") { document in
            for index in document.widgets.indices where id == nil || document.widgets[index].id == id { body(&document.widgets[index]) }
        }
    }
}

// MARK: - In the window

/// How far the lines of a widget are apart. Only there when it has more than one.
struct LineGapAmount: View {
    let widget: Widget
    let store: Store

    var body: some View {
        if let gap = widget.lineGap {
            let design = widget.reference?.lineGap
            Amount(title: L("Space between the texts"), value: Binding(get: { widget.lineGapRange.upperBound > 12 ? gap.rounded() : gap }, set: { new in store.changeWidget(widget.id, group: "linegap\(widget.id)") { $0.setLineGap(new) } }),
                   range: widget.lineGapRange, reset: design.map { abs($0 - gap) < 0.15 } ?? true ? nil : { store.changeWidget(widget.id) { $0.setLineGap(design!) } },
                   atMaximum: L("Want more? Make the widget higher first."))
        }
    }
}

/// Ready-made ways of writing, each shown on your own widget.
struct TypographyPage: View {
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor
    @Environment(\.style) private var style
    /// Only the chosen widget, instead of all.
    private var one: Widget? { editor.typesOne ? editor.widget : nil }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            SettingsScroll {
                VStack(alignment: .leading, spacing: 14) {
                    if let widget = editor.widget {
                        Picker(L("For"), selection: $editor.typesOne) {
                            Text(L("All widgets")).tag(false)
                            Text(widget.name).tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                        .explained(L("Whether a style changes all your widgets, or only the one you chose"))
                    }
                    Note(one == nil ? L("One click gives all your widgets these letters, and new ones too. Sizes and colours stay.") : L("One click gives only this widget these letters. Sizes and colours stay."))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], alignment: .leading, spacing: 14) {
                        ForEach(Typography.all) { letters in
                            Card(title: letters.title, isSelected: isChosen(letters), choose: { editor.use(letters, for: one?.id) }) { sample(letters) }
                        }
                    }
                }
                .padding(.bottom, 8)
            }
            SettingsScroll { side }.frame(width: 290)
        }
        .padding(.horizontal, 20).padding(.top, 6)
    }

    private func isChosen(_ letters: Typography) -> Bool {
        if let one { return Typography.of(one) == letters || letters == .designed && Typography.of(one) == nil && letters.applied(to: one).looksLike(one) }
        return letters == .designed ? store.document.letters.isEmpty : store.document.letters == letters.id
    }

    private func sample(_ letters: Typography) -> some View {
        let widget = letters.applied(to: one ?? Presets.widget("Greeting"))
        return GeometryReader { space in
            WidgetView(widget: widget, theme: store.document.theme, k: min(space.size.width * 0.88 / widget.width, space.size.height * 0.8 / widget.height), stage: .picture)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(WallpaperPicture(screen: editor.screen?.key ?? "", theme: store.document.theme, small: true).overlay(Color.black.opacity(0.12)))
    }

    @ViewBuilder private var side: some View {
        VStack(alignment: .leading, spacing: 16) {
            preview
            SettingsGroup(one == nil ? L("Adjust all widgets") : L("Adjust this widget")) {
                let shown = one.map { [$0] } ?? store.document.widgets, fonts = Set(shown.flatMap { widget in widget.lettered.map { widget.elements[$0].font } })
                if fonts.isEmpty { Text(one == nil ? L("No widgets yet") : L("This widget has no text.")).foregroundColor(.quiet) } else {
                    Row(L("Font")) {
                        Picker(L("Font"), selection: Binding(get: { fonts.count == 1 ? fonts.first! : "" }, set: { new in if !new.isEmpty { choose(new) } })) {
                            if fonts.count > 1 { Text(L("Different")).tag("") }
                            ForEach(Fonts.designs, id: \.self) { Text(Fonts.title($0)).tag($0) }
                            Divider()
                            ForEach(Fonts.families, id: \.self) { Text($0).tag($0) }
                            if let only = fonts.first, fonts.count == 1, !Fonts.designs.contains(only), !Fonts.families.contains(only) { Text(only).tag(only) }
                        }
                        .frame(maxWidth: 170)
                    }
                    step(L("Size"), "textformat.size.smaller", "textformat.size.larger", L("Makes the letters smaller or larger, as far as they fit")) { size(&$0, by: $1) }
                    step(L("Letter thickness"), "minus", "plus", L("Makes the letters thinner or thicker")) { weight(&$0, by: $1) }
                    step(L("Letter spacing"), "minus", "plus", L("Brings the letters closer together or further apart")) { spacing(&$0, by: $1) }
                    if let one { LineGapAmount(widget: one, store: store) } else if shown.contains(where: { $0.lineGap != nil }) {
                        step(L("Space between the texts"), "minus", "plus", L("Brings the lines of your widgets closer together or further apart")) { widget, up in if let gap = widget.lineGap { widget.setLineGap(gap + (up ? 2 : -2)) } }
                    }
                }
            }
        }
    }

    /// The desktop as it is, or the one widget.
    private var preview: some View {
        let screen = editor.screen, shape = (screen?.frame.width ?? 16) / max(1, screen?.frame.height ?? 10)
        return Group {
            if let one { Color.clear.overlay { GeometryReader { space in
                WidgetView(widget: one, theme: store.document.theme, k: min(space.size.width * 0.88 / one.width, space.size.height * 0.8 / one.height), stage: .picture).frame(maxWidth: .infinity, maxHeight: .infinity)
            } }.background(WallpaperPicture(screen: screen?.key ?? "", theme: store.document.theme, small: true)) } else {
                DesktopPicture(widgets: Desktop.present(store.document.widgets).filter { NSScreen.with(key: $0.screen)?.key == screen?.key }, screen: screen, theme: store.document.theme, size: CGSize(width: 290, height: 290 / shape), stage: .picture)
            }
        }
        .frame(width: 290, height: 290 / shape).clipShape(style.shape()).accessibilityHidden(true)
    }

    private func step(_ title: String, _ less: String, _ more: String, _ help: String, _ change: @escaping (inout Widget, Bool) -> Void) -> some View {
        func button(_ icon: String, _ name: String, _ up: Bool) -> some View {
            Button { editor.changeLetters(of: one?.id, title) { change(&$0, up) } } label: { Image(systemName: icon).frame(width: 18) }.controlSize(.small).accessibilityLabel(name)
        }
        return Row(title, hint: help) { HStack(spacing: 4) { button(less, L("%@: less", title), false); button(more, L("%@: more", title), true) } }
    }

    private func choose(_ font: String) {
        editor.changeLetters(of: one?.id, "font") { widget in for index in widget.lettered { widget.elements[index].font = font } }
        if one == nil { store.change { $0.letters = Typography.all.first { $0.font == font }?.id ?? "" } }
    }

    private func limits(_ widget: Widget, _ body: (Int, Limits) -> Void) {
        let reference = widget.reference
        for index in widget.lettered { body(index, Limits(element: widget.elements[index], widget: widget, standard: widget.original(of: widget.elements[index], in: reference))) }
    }

    /// All texts of a widget or none, so their proportions stay.
    private func size(_ widget: inout Widget, by up: Bool) {
        let factor = up ? 1.08 : 1 / 1.08, old = widget
        var fits = true
        limits(old) { if !$1.fontSize.contains(old.elements[$0].fontSize * factor) { fits = false } }
        if fits { for index in old.lettered { widget.elements[index].fontSize *= factor; widget.elements[index].spacing *= factor } }
    }

    private func weight(_ widget: inout Widget, by up: Bool) {
        let old = widget
        var new = widget
        limits(old) { new.elements[$0].weight = Int(min(max(Double(old.elements[$0].weight + (up ? 1 : -1)), $1.weight.lowerBound), $1.weight.upperBound)) }
        widget = new
    }

    private func spacing(_ widget: inout Widget, by up: Bool) {
        let old = widget
        var new = widget
        limits(old) { let size = old.elements[$0].fontSize; new.elements[$0].spacing = min(max(old.elements[$0].spacing + size * (up ? 0.01 : -0.01), $1.spacing.lowerBound), $1.spacing.upperBound) }
        widget = new
    }
}
