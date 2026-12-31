import SwiftUI

// Several widgets at once: click with Shift, in the window and on the desktop, or drag a box around them in the preview.

extension Store {
    func changeWidgets(_ ids: Set<UUID>, group: String? = nil, _ body: (inout Widget) -> Void) {
        change(group: group.map { "\($0)\(ids.hashValue)" }) { document in
            for index in document.widgets.indices where ids.contains(document.widgets[index].id) { body(&document.widgets[index]) }
        }
    }
}

/// Where widgets that move together are.
struct Cluster: Equatable {
    var places: [UUID: CGRect]
    /// Around all of them.
    var whole: CGRect { places.values.dropFirst().reduce(places.values.first ?? .zero) { $0.union($1) } }

    init(_ ids: Set<UUID>) {
        places = Dictionary(Desktop.present(Store.shared.document.widgets).filter { ids.contains($0.id) && $0.visible && !$0.isLocked }.map { ($0.id, Desktop.frame(of: $0)) }) { first, _ in first }
    }

    init(places: [UUID: CGRect]) { self.places = places }

    func moved(_ x: Double, _ y: Double) -> Cluster { Cluster(places: places.mapValues { $0.offsetBy(dx: x, dy: y) }) }

    /// Their middles stay in the area; at the edge all of them stop, so they keep their places next to each other.
    func kept(in area: CGRect) -> Cluster {
        func fit(_ middles: [Double], _ low: Double, _ high: Double) -> Double {
            guard let first = middles.min(), let last = middles.max() else { return 0 }
            return first < low ? low - first : last > high ? max(high - last, low - first) : 0
        }
        let xs = places.values.map { Double($0.midX) }, ys = places.values.map { Double($0.midY) }
        return moved(fit(xs, area.minX + 1, area.maxX - 1), fit(ys, area.minY + 1, area.maxY - 1))
    }

    func store(group: String? = nil) {
        let shown = Dictionary(Desktop.present(Store.shared.document.widgets).map { ($0.id, $0.scale) }) { first, _ in first }
        Store.shared.change(group: group, within: group == nil ? 1 : .infinity) { document in
            for index in document.widgets.indices {
                guard !document.widgets[index].isLocked, let place = places[document.widgets[index].id] else { continue }
                document.widgets[index].scale = shown[document.widgets[index].id] ?? document.widgets[index].scale
                Desktop.place(&document.widgets[index], at: place)
            }
        }
    }
}

extension Editor {
    // MARK: Choosing

    /// Everything that is chosen, in the order of the desktop.
    var chosenWidgets: [Widget] { store.document.widgets.filter { isChosenWidget($0.id) } }
    var chosenWidgetIDs: Set<UUID> { Set(chosenWidgets.map(\.id)) }
    func isChosenWidget(_ id: UUID) -> Bool { id == widgetID || moreWidgets.contains(id) }

    func pickWidgets(_ ids: Set<UUID>) {
        let all = store.document.widgets.map(\.id).filter(ids.contains)
        let first = widgetID.flatMap { all.contains($0) ? $0 : nil } ?? all.first
        widgetID = first
        moreWidgets = Set(all.filter { $0 != first })
    }

    /// A click on a widget in the preview or in the row below it.
    func clickWidget(_ id: UUID, adds: Bool = Editor.addsToChoice) {
        guard adds else { if let widget = store.widget(id) { choose(widget) }; return }
        pickWidgets(chosenWidgetIDs.symmetricDifference([id]))
    }

    /// The menu is about all chosen widgets when it belongs to one of them.
    func isInGroup(_ id: UUID) -> Bool { moreWidgets.isEmpty ? false : isChosenWidget(id) && chosenWidgets.count > 1 }

    /// Everything that can be seen in the preview.
    func pickAllWidgets() {
        pickWidgets(Set(Desktop.present(store.document.widgets).filter { $0.visible && NSScreen.with(key: $0.screen)?.key == screen?.key }.map(\.id)))
    }

    // MARK: Changing

    func remove(_ ids: Set<UUID>) {
        store.change { $0.widgets.removeAll { ids.contains($0.id) } }
        if let widgetID, ids.contains(widgetID) { chooseNothing() }
    }

    func duplicate(_ ids: Set<UUID>) {
        var copies: [Widget] = []
        let all = store.document.widgets, shown = Set(Bundles.shown(all).map(\.id).filter(ids.contains)), inside = Bundles.whole(Set(all.filter { shown.contains($0.id) && $0.isFolder }.map(\.id)), in: all)
        let originals = all.filter { shown.contains($0.id) || inside.contains($0.id) }.map { widget in inside.contains(widget.id) ? widget : Desktop.present(widget) ?? widget }
        for (original, twin) in zip(originals, originals.copiedTogether(stays: true)) {
            var copy = twin
            for (old, new) in zip(original.elements, copy.elements) { Live.shared.copy(old.id, to: new.id) }
            (copy.centerX, copy.centerY) = (min(copy.centerX + 0.03, 0.95), max(copy.centerY - 0.04, 0.05))
            copies.append(copy)
        }
        store.change { $0.widgets += copies }
        pickWidgets(Set(copies.filter { copy in !copies.contains { $0.id == copy.folder } }.map(\.id)))
    }

    /// Per screen: widgets on two screens cannot be in line with each other.
    private func perScreen(_ ids: Set<UUID>, _ body: ([(id: UUID, frame: CGRect)]) -> [UUID: CGRect]) {
        let shown = Desktop.present(store.document.widgets).filter { ids.contains($0.id) && $0.visible }
        var places: [UUID: CGRect] = [:]
        for some in Dictionary(grouping: shown, by: { NSScreen.with(key: $0.screen)?.key ?? "" }).values { places.merge(body(some.map { ($0.id, Desktop.frame(of: $0)) })) { first, _ in first } }
        Cluster(places: places).store()
    }

    /// In line with each other: at a side (0 or 1) or through the middle (0.5). `y` counts from the bottom.
    func line(_ ids: Set<UUID>, x: Double? = nil, y: Double? = nil) {
        perScreen(ids) { all in
            let whole = all.dropFirst().reduce(all.first?.frame ?? .zero) { $0.union($1.frame) }
            return Dictionary(uniqueKeysWithValues: all.map { id, frame in
                (id, CGRect(x: x.map { whole.minX + (whole.width - frame.width) * $0 } ?? frame.minX, y: y.map { whole.minY + (whole.height - frame.height) * $0 } ?? frame.minY, width: frame.width, height: frame.height))
            })
        }
    }

    /// The same space between them. The two on the outside stay where they are.
    func spread(_ ids: Set<UUID>, vertical: Bool) {
        perScreen(ids) { all in
            func low(_ frame: CGRect) -> Double { vertical ? frame.minY : frame.minX }
            func size(_ frame: CGRect) -> Double { vertical ? frame.height : frame.width }
            let row = all.sorted { low($0.frame) + size($0.frame) / 2 < low($1.frame) + size($1.frame) / 2 }
            guard row.count > 2, let first = row.first?.frame, let last = row.last?.frame else { return [:] }
            let space = (low(last) + size(last) - low(first) - row.reduce(0) { $0 + size($1.frame) }) / Double(row.count - 1)
            var next = low(first), places: [UUID: CGRect] = [:]
            for (id, frame) in row {
                places[id] = CGRect(x: vertical ? frame.minX : next, y: vertical ? next : frame.minY, width: frame.width, height: frame.height)
                next += size(frame) + space
            }
            return places
        }
    }

    /// All of them a little larger or smaller, each around its own middle.
    func scale(_ ids: Set<UUID>, by factor: Double) {
        store.changeWidgets(ids.subtracting(store.document.widgets.filter(\.isLocked).map(\.id)), group: "scale") { $0.scale = min(max($0.scale * factor, $0.scaleRange.lowerBound), max($0.scaleRange.lowerBound, $0.scaleRange.upperBound)) }
    }
}

/// How chosen widgets can stand next to each other, for the buttons and the menus.
enum LineUp: CaseIterable {
    case left, middle, right, top, halfway, bottom, beside, below

    var title: String {
        switch self {
        case .left: return L("Left")
        case .middle: return L("Middle")
        case .right: return L("Right")
        case .top: return L("Top")
        case .halfway: return L("Halfway")
        case .bottom: return L("Bottom")
        case .beside: return L("Same space, next to each other")
        case .below: return L("Same space, below each other")
        }
    }
    var icon: String {
        switch self {
        case .left: return "align.horizontal.left"
        case .middle: return "align.horizontal.center"
        case .right: return "align.horizontal.right"
        case .top: return "align.vertical.top"
        case .halfway: return "align.vertical.center"
        case .bottom: return "align.vertical.bottom"
        case .beside: return "distribute.horizontal.center"
        case .below: return "distribute.vertical.center"
        }
    }
    var needsThree: Bool { self == .beside || self == .below }

    func use(_ ids: Set<UUID>) {
        let editor = Editor.shared
        switch self {
        case .left: editor.line(ids, x: 0)
        case .middle: editor.line(ids, x: 0.5)
        case .right: editor.line(ids, x: 1)
        case .top: editor.line(ids, y: 1)
        case .halfway: editor.line(ids, y: 0.5)
        case .bottom: editor.line(ids, y: 0)
        case .beside: editor.spread(ids, vertical: false)
        case .below: editor.spread(ids, vertical: true)
        }
    }
}

/// The menu of the right mouse button when more than one is chosen.
struct SeveralMenu: View {
    let ids: Set<UUID>
    let editor: Editor

    var body: some View {
        Menu(L("In line with each other")) { ForEach(LineUp.allCases, id: \.self) { way in Button(way.title) { way.use(ids) }.disabled(way.needsThree && ids.count < 3) } }
        Button(L("Duplicate")) { editor.duplicate(ids) }
        Button(L("Hide")) { editor.store.changeWidgets(ids) { $0.visible = false } }
        BundleButtons(ids: ids, editor: editor)
        let isLocked = editor.store.document.widgets.allSatisfy { !ids.contains($0.id) || $0.isLocked }
        Button(isLocked ? L("Unlock") : L("Lock in place")) { editor.lock(ids, !isLocked) }
        Divider()
        Button(L("Remove")) { editor.remove(ids) }
    }
}

/// Next to the preview when more than one widget is chosen.
struct SeveralWidgets: View {
    let widgets: [Widget]
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor

    var body: some View {
        let ids = Set(widgets.map(\.id)), shown = widgets.filter(\.visible).count
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Heading(L("%d widgets chosen", widgets.count))
                Note(L("Drag one and they all move. Click with Shift to add one or to leave one out."))
            }
            SwitchRow(L("Show on desktop"), Binding(get: { shown == widgets.count }, set: { on in store.changeWidgets(ids) { $0.visible = on } }))
            SwitchRow(L("Lock in place"), Binding(get: { widgets.allSatisfy(\.isLocked) }, set: { editor.lock(ids, $0) }))
                .help(L("Then it cannot be moved, resized or rotated by accident. Clicking in it still works."))
            SettingsGroup(L("Position")) {
                Text(L("In line with each other"))
                HStack(spacing: 4) {
                    ForEach([LineUp.left, .middle, .right], id: \.self) { button($0, ids) }
                    Spacer()
                    ForEach([LineUp.top, .halfway, .bottom], id: \.self) { button($0, ids) }
                }
                Row(L("Same space between")) { HStack(spacing: 4) { ForEach([LineUp.beside, .below], id: \.self) { button($0, ids) } } }
                    .blocked(shown > 2 ? nil : L("Choose three or more widgets for this."))
            }
            .disabled(shown < 2).blocked(widgets.allSatisfy(\.isLocked) ? L("These widgets are locked in place.") : nil)
            VStack(alignment: .leading, spacing: 8) {
                Heading(L("In one place"))
                Note(L("In a stack you scroll through them. A folder opens and closes with a click."))
                Lines(gap: 8) { BundleButtons(ids: ids, editor: editor) }
            }
            Row(L("Size")) {
                HStack(spacing: 4) {
                    Button { editor.scale(ids, by: 1 / 1.08) } label: { Image(systemName: "minus").frame(width: 22, height: 14) }.accessibilityLabel(L("%@: less", L("Size")))
                        .disabled(widgets.allSatisfy { $0.isLocked || $0.scale <= $0.scaleRange.lowerBound })
                    Button { editor.scale(ids, by: 1.08) } label: { Image(systemName: "plus").frame(width: 22, height: 14) }.accessibilityLabel(L("%@: more", L("Size")))
                        .disabled(widgets.allSatisfy { $0.isLocked || $0.scale >= $0.scaleRange.upperBound })
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Heading(L("Look"))
                Note(L("One click gives all of them the same style."))
                StylePicker(widget: widgets[0], store: store, columns: 4, ids: ids)
            }
            HStack {
                Button { editor.duplicate(ids) } label: { Label(L("Duplicate"), systemImage: "plus.square.on.square") }.explained(L("Makes a second one next to it"))
                Button { editor.remove(ids) } label: { Label(L("Remove"), systemImage: "trash") }.explained(L("Takes them off your desktop, Undo brings them back"))
            }
            Button(L("Choose nothing")) { editor.chooseNothing() }.buttonStyle(.link).explained(L("Lets go of the chosen widgets, nothing changes"))
        }
    }

    private func button(_ way: LineUp, _ ids: Set<UUID>) -> some View {
        Button { way.use(ids) } label: { Image(systemName: way.icon).frame(width: 12) }.controlSize(.small).help(way.title).accessibilityLabel(way.title)
    }
}
