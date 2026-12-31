import SwiftUI

// Several parts of a widget at once: click with Shift, or drag a box around them.

// MARK: - Choosing

extension Editor {
    /// A click with Shift or Command adds to what is chosen.
    static var addsToChoice: Bool {
        let keys = (NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags)
        return keys.contains(.shift) || keys.contains(.command)
    }

    /// Everything that is chosen, in the order of the widget.
    var chosen: [Element] { widget?.elements.filter { isChosen($0.id) } ?? [] }
    var chosenIDs: Set<UUID> { Set(chosen.map(\.id)) }
    func isChosen(_ id: UUID) -> Bool { id == elementID || others.contains(id) }

    func pick(_ ids: Set<UUID>) {
        let first = elementID.flatMap { ids.contains($0) ? $0 : nil } ?? widget?.elements.first { ids.contains($0.id) }?.id
        elementID = first
        others = first.map { ids.subtracting([$0]) } ?? []
    }

    /// A click on a part or its name.
    func click(_ id: UUID, adds: Bool = Editor.addsToChoice) {
        guard adds else { elementID = id; return }
        pick(chosenIDs.symmetricDifference([id]))
    }

    func pickAll() { pick(Set(widget?.elements.map(\.id) ?? [])) }

    /// The menu of a part is about all chosen parts when it is one of them.
    func chooseForMenu(_ id: UUID) { if !isChosen(id) { elementID = id } }

    // MARK: Changing

    func changeParts(_ ids: Set<UUID>, group: String? = nil, _ body: (inout Element) -> Void) {
        guard let widgetID else { return }
        store.changeWidget(widgetID, group: group.map { "\($0)\(ids.hashValue)" }) { widget in
            for index in widget.elements.indices where ids.contains(widget.elements[index].id) {
                body(&widget.elements[index])
                widget.keepInside(&widget.elements[index])
            }
        }
    }

    /// Moves parts together, counted from where they started.
    func move(_ starts: [UUID: CGPoint], x: Double, y: Double, group: String, within seconds: TimeInterval = 1) {
        guard let widgetID else { return }
        store.changeWidget(widgetID, group: group, within: seconds) { $0.move(starts, x: x, y: y) }
    }

    var starts: [UUID: CGPoint] { Dictionary(chosen.map { ($0.id, $0.frame.origin) }) { first, _ in first } }

    /// The chosen parts in line with each other: at a side (0 or 1) or through the middle (0.5).
    func line(x: Double? = nil, y: Double? = nil) {
        let whole = Self.around(chosen)
        changeParts(chosenIDs) {
            if let x { $0.x = whole.minX + (whole.width - $0.width) * x }
            if let y { $0.y = whole.minY + (whole.height - $0.height) * y }
        }
    }

    /// The same space between the parts. The two on the outside stay where they are.
    func spread(vertical: Bool) {
        let size: (Element) -> Double = { vertical ? $0.height : $0.width }, start: (Element) -> Double = { vertical ? $0.y : $0.x }
        let parts = chosen.sorted { start($0) + size($0) / 2 < start($1) + size($1) / 2 }
        guard parts.count > 2, let first = parts.first, let last = parts.last else { return }
        let space = (start(last) + size(last) - start(first) - parts.reduce(0) { $0 + size($1) }) / Double(parts.count - 1)
        var places: [UUID: Double] = [:], next = start(first)
        for part in parts {
            places[part.id] = next
            next += size(part) + space
        }
        changeParts(chosenIDs) { if vertical { $0.y = places[$0.id] ?? $0.y } else { $0.x = places[$0.id] ?? $0.x } }
    }

    /// Together in the middle of the widget, with their places next to each other as they are.
    func centre(vertical: Bool) {
        guard let widget else { return }
        let whole = Self.around(chosen)
        move(starts, x: vertical ? 0 : widget.width / 2 - whole.midX, y: vertical ? widget.height / 2 - whole.midY : 0, group: "centre\(UUID())")
    }

    static func around(_ parts: [Element]) -> CGRect { parts.dropFirst().reduce(parts.first?.frame ?? .zero) { $0.union($1.frame) } }
}

extension Element {
    /// The room it takes, also when it is turned.
    var outline: CGRect {
        let a = rotation * .pi / 180, w = abs(width * cos(a)) + abs(height * sin(a)), h = abs(width * sin(a)) + abs(height * cos(a))
        return CGRect(x: x + (width - w) / 2, y: y + (height - h) / 2, width: w, height: h)
    }
}

extension Widget {
    /// Together: when one of them reaches the edge, the others stop too.
    mutating func move(_ starts: [UUID: CGPoint], x: Double, y: Double) {
        let parts = elements.indices.filter { starts[elements[$0].id] != nil }
        func fit(_ wish: Double, _ low: [Double], _ high: [Double]) -> Double { min(max(wish, min(0, low.max() ?? 0)), max(0, high.min() ?? 0)) }
        let from = parts.map { starts[elements[$0].id]! }
        let dx = fit(x, zip(parts, from).map { -elements[$0].width / 2 - $1.x }, zip(parts, from).map { width - elements[$0].width / 2 - $1.x })
        let dy = fit(y, zip(parts, from).map { -elements[$0].height / 2 - $1.y }, zip(parts, from).map { height - elements[$0].height / 2 - $1.y })
        for (index, start) in zip(parts, from) { (elements[index].x, elements[index].y) = (start.x + dx, start.y + dy) }
    }

    /// The parts a box touches. Something that fills the widget only counts when it is completely inside.
    func parts(in box: CGRect) -> Set<UUID> {
        Set(elements.filter {
            let place = $0.outline
            return place.width * place.height > width * height * 0.7 ? box.contains(place) : box.intersects(place)
        }.map(\.id))
    }
}

// MARK: - Settings

/// What several parts can have in common.
struct SeveralSettings: View {
    let parts: [Element]
    let widget: Widget
    let theme: Theme
    @ObservedObject var editor: Editor

    /// Only the parts where this setting does something.
    private func fitting(_ path: PartialKeyPath<Element>, _ reference: Widget?) -> [Element] {
        parts.filter { Limits(element: $0, widget: widget, standard: widget.original(of: $0, in: reference)).why(path) == nil }
    }

    private func bind<T>(_ path: WritableKeyPath<Element, T>, _ some: [Element]) -> Binding<T> {
        let ids = Set(some.map(\.id)), first = some.first ?? parts[0]
        return Binding(get: { (editor.chosen.first { $0.id == first.id } ?? first)[keyPath: path] },
                       set: { value in editor.changeParts(ids, group: "several\(path.hashValue)") { $0[keyPath: path] = value } })
    }

    /// A colour that is not the same everywhere gets no ring around one of the theme.
    private func tint(_ path: WritableKeyPath<Element, Tint>, _ some: [Element]) -> Binding<Tint> {
        let bound = bind(path, some)
        guard Set(some.map { $0[keyPath: path] }).count > 1 else { return bound }
        return Binding(get: { Tint(hex: NSColor(bound.wrappedValue.color(theme)).hex) }, set: { bound.wrappedValue = $0 })
    }

    var body: some View {
        let reference = widget.reference
        VStack(alignment: .leading, spacing: 14) {
            place
            if parts.contains(where: { $0.kind.usesFont && $0.withoutLetters == nil }) { TextsTogether(title: L("Text"), all: parts) }
            colours(reference)
            VStack(alignment: .leading, spacing: 8) {
                if editor.copiedLook != nil { Button { editor.pasteLook() } label: { Label(L("Use the copied look"), systemImage: "paintbrush.fill") }.explained(L("Gives these parts the colours and letters you copied")) }
                HStack {
                    Button { editor.duplicateElement() } label: { Label(L("Duplicate"), systemImage: "plus.square.on.square") }.explained(L("Makes a second one next to it"))
                    Button { editor.removeElement() } label: { Label(L("Remove"), systemImage: "trash") }.explained(L("Takes them out of the widget, Undo brings them back"))
                }
            }
        }
    }

    private var place: some View {
        SettingsGroup(L("Position")) {
            Text(L("In line with each other"))
            HStack(spacing: 4) {
                button("align.horizontal.left", L("Left")) { editor.line(x: 0) }
                button("align.horizontal.center", L("Middle")) { editor.line(x: 0.5) }
                button("align.horizontal.right", L("Right")) { editor.line(x: 1) }
                Spacer()
                button("align.vertical.top", L("Top")) { editor.line(y: 0) }
                button("align.vertical.center", L("Halfway")) { editor.line(y: 0.5) }
                button("align.vertical.bottom", L("Bottom")) { editor.line(y: 1) }
            }
            Row(L("Same space between")) {
                HStack(spacing: 4) {
                    button("distribute.horizontal.center", L("Next to each other")) { editor.spread(vertical: false) }
                    button("distribute.vertical.center", L("Below each other")) { editor.spread(vertical: true) }
                }
            }
            .blocked(parts.count > 2 ? nil : L("Choose three or more parts for this."))
            Row(L("Middle of the widget")) {
                HStack(spacing: 4) {
                    button("align.horizontal.center", L("Middle")) { editor.centre(vertical: false) }
                    button("align.vertical.center", L("Halfway")) { editor.centre(vertical: true) }
                }
            }
        }
    }

    private func button(_ icon: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 20) }.controlSize(.small).help(title).accessibilityLabel(title)
    }

    @ViewBuilder private func colours(_ reference: Widget?) -> some View {
        let first = fitting(\.color, reference).filter { $0.kind != .image || $0.photos.isEmpty }
        let second = fitting(\.color2, reference).filter(\.usesSecondColour)
        let shaded = parts.filter(\.shadow)
        let differs = Set(first.map(\.color)).count > 1 || Set(second.map(\.color2)).count > 1 || Set(parts.map(\.opacity)).count > 1 || ![0, parts.count].contains(shaded.count)
        SettingsGroup(L("Colour")) {
            if differs { Reason(L("These parts are not the same now. What you change goes for all of them.")) }
            if !first.isEmpty { TintPicker(title: L("Colour"), tint: tint(\.color, first), theme: theme) }
            if !second.isEmpty { TintPicker(title: L("Second colour"), tint: tint(\.color2, second), theme: theme) }
            Amount(title: L("Opacity"), value: bind(\.opacity, parts), range: 0.1...1, percent: true)
            SwitchRow(L("Shadow"), Binding(get: { shaded.count == parts.count }, set: { bind(\.shadow, parts).wrappedValue = $0 }))
            if shaded.count == parts.count {
                let largest = parts.map { Limits(element: $0, widget: widget, standard: widget.original(of: $0, in: reference)).shadow.upperBound }.min() ?? 4
                Amount(title: L("Size of the shadow"), value: bind(\.shadowSize, parts), range: 0...largest)
                Amount(title: L("Strength of the shadow"), value: bind(\.shadowStrength, parts), range: 0...1, percent: true)
                TintPicker(title: L("Colour of the shadow"), tint: tint(\.shadowColor, parts), theme: theme)
            }
        }
    }
}

/// Font, size and thickness of more than one text, so their proportions stay.
struct TextsTogether: View {
    let title: String
    let all: [Element]

    var body: some View {
        SettingsGroup(title) {
            let texts = all.filter { $0.kind.usesFont && $0.withoutLetters == nil }, fonts = Set(texts.map(\.font))
            if texts.isEmpty { Text(L("This widget has no text.")).foregroundColor(.quiet) } else {
                Row(L("Font")) {
                    Picker(L("Font"), selection: Binding(get: { fonts.count == 1 ? fonts.first! : "" }, set: { new in if !new.isEmpty { Editor.shared.changeTexts("allfont") { $0.font = new } } })) {
                        if fonts.count > 1 { Text(L("Different")).tag("") }
                        ForEach(Fonts.designs, id: \.self) { Text(Fonts.title($0)).tag($0) }
                        Divider()
                        ForEach(Fonts.families, id: \.self) { Text($0).tag($0) }
                        if let only = fonts.first, fonts.count == 1, !Fonts.designs.contains(only), !Fonts.families.contains(only) { Text(only).tag(only) }
                    }
                    .frame(maxWidth: 170)
                }
                let canShrink = Editor.shared.canScaleTexts(1 / 1.08), canGrow = Editor.shared.canScaleTexts(1.08)
                VStack(alignment: .leading, spacing: 3) {
                    Row(L("Size")) {
                        HStack(spacing: 4) {
                            Button { Editor.shared.scaleTexts(1 / 1.08) } label: { Image(systemName: "textformat.size.smaller").frame(width: 22) }.accessibilityLabel(L("%@: less", L("Size"))).disabled(!canShrink)
                            Button { Editor.shared.scaleTexts(1.08) } label: { Image(systemName: "textformat.size.larger").frame(width: 22) }.accessibilityLabel(L("%@: more", L("Size"))).disabled(!canGrow)
                        }
                    }
                    if !canGrow { Reason(L("Larger does not fit in the widget.")) } else if !canShrink { Reason(L("Smaller cannot be read.")) }
                }
                step(L("Letter thickness"), "minus", "plus", canLess: texts.contains { $0.weight > ($0.fontSize < 16 ? 3 : 1) }, canMore: texts.contains { $0.weight < Fonts.weights.count - 1 }, { $0.weight = max($0.fontSize < 16 ? 3 : 1, $0.weight - 1) }, { $0.weight = min(Fonts.weights.count - 1, $0.weight + 1) })
                    .blocked(texts.allSatisfy { Fonts.hasOneWeight($0.font) } ? L("This font has only one thickness.") : nil)
            }
        }
    }

    private func step(_ title: String, _ less: String, _ more: String, canLess: Bool, canMore: Bool, _ down: @escaping (inout Element) -> Void, _ up: @escaping (inout Element) -> Void) -> some View {
        Row(title) {
            HStack(spacing: 4) {
                Button { Editor.shared.changeTexts("all" + title, down) } label: { Image(systemName: less).frame(width: 22) }.accessibilityLabel(L("%@: less", title)).disabled(!canLess)
                Button { Editor.shared.changeTexts("all" + title, up) } label: { Image(systemName: more).frame(width: 22) }.accessibilityLabel(L("%@: more", title)).disabled(!canMore)
            }
        }
    }
}
