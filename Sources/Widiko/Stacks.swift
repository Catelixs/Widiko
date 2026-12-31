import AppKit
import Combine
import SwiftUI

// Several widgets in one place. In a stack one of them shows at a time: scroll, click a dot, or let it change by itself.
// A folder is a widget of its own, with others in it that appear next to it after a click.

struct Stack: Codable, Hashable {
    var id = UUID()
    /// Seconds until the next one shows; 0: only when someone scrolls or clicks.
    var every = 0.0
    var showsDots = true

    static let choices: [Double] = [0, 10, 30, 60, 300, 900, 3600]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, id)
        every = c.value(.every, every); showsDots = c.value(.showsDots, showsDots)
        every = every >= 1 ? min(max(every, 5), 86_400) : 0
    }

    static func title(_ every: Double) -> String {
        every <= 0 ? L("Never") : every < 60 ? L("Every %d seconds", Int(every)) : every < 120 ? L("Every minute") : every < 3600 ? L("Every %d minutes", Int(every / 60)) : every < 7200 ? L("Every hour") : L("Every %d hours", Int(every / 3600))
    }
}

/// What the tile of a folder looks like.
enum FolderLook: String, Codable, CaseIterable {
    case four, nine, symbol

    var title: String {
        switch self {
        case .four: return L("Four small pictures")
        case .nine: return L("Nine small pictures")
        case .symbol: return L("A symbol")
        }
    }
}

extension Widget {
    var isFolder: Bool { elements.contains { $0.kind == .folder } }

    fileprivate func isAt(_ other: Widget) -> Bool { centerX == other.centerX && centerY == other.centerY && screen == other.screen }
}

extension Array where Element == Widget {
    /// Two widgets with the same number, in a damaged file: the second gets its own, otherwise only one of them would show.
    var withOwnNumbers: [Widget] {
        var seen: Set<UUID> = []
        return map { widget in
            guard !seen.insert(widget.id).inserted else { return widget }
            var new = widget
            new.id = UUID()
            return new
        }
    }

    /// Copies that belong together in the same way. In the same document (`stays`) a copy may lie in the folder of the original.
    func copiedTogether(stays: Bool = false) -> [Widget] {
        let copies = map { $0.copied() }, new = Dictionary(zip(self, copies).map { ($0.id, $1.id) }) { first, _ in first }
        var stacks: [UUID: UUID] = [:]
        for widget in self { if let id = widget.stack?.id, stacks[id] == nil { stacks[id] = UUID() } }
        var all = zip(self, copies).map { old, copy in
            var copy = copy
            // A copy next to the original has to find its own place.
            copy.isLocked = old.isLocked && !stays
            copy.folder = old.folder.flatMap { new[$0] ?? (stays ? $0 : nil) }
            if var stack = old.stack { stack.id = stacks[stack.id] ?? UUID(); copy.stack = stack }
            return copy
        }
        if !stays { Bundles.tidy(&all, from: []) } else { Bundles.leaveLonely(&all) }
        return all
    }
}

/// Which one of a stack shows now, and which folders are open. Not saved: after a start every folder is closed.
final class Bundles: ObservableObject {
    static let shared = Bundles()
    @Published private(set) var front: [UUID: UUID] = [:]
    @Published private(set) var open: Set<UUID> = []
    private var due: [UUID: (date: Date, every: Double)] = [:]
    private var timer: Timer?
    private var scrolled = 0.0, isScrolledOut = false, lastTurn = Date.distantPast

    // MARK: What shows

    /// Without the ones below in a stack, and those in a closed folder.
    static func shown(_ widgets: [Widget]) -> [Widget] {
        let visible = widgets.filter(\.visible)
        guard visible.contains(where: { $0.stack != nil || $0.folder != nil }) else { return visible }
        let open = Set(visible.filter { shared.open.contains($0.id) && $0.isFolder }.map(\.id))
        let reachable = visible.filter { $0.folder.map(open.contains) ?? true }
        let tops = Set(Dictionary(grouping: reachable.filter { $0.stack != nil }) { $0.stack!.id }.compactMap { id, some in (some.first { $0.id == shared.front[id] } ?? some.first)?.id })
        return reachable.filter { $0.stack == nil || tops.contains($0.id) }
    }

    static func stack(_ id: UUID, in widgets: [Widget]) -> [Widget] { widgets.filter { $0.stack?.id == id } }

    /// Everything in a folder, of a stack only the top one.
    static func content(of tile: UUID, in widgets: [Widget]) -> [Widget] {
        var seen: Set<UUID> = []
        return widgets.filter { $0.folder == tile }.compactMap { widget in
            guard let stack = widget.stack else { return widget }
            guard seen.insert(stack.id).inserted else { return nil }
            return top(of: stack.id, in: widgets)
        }
    }

    static func top(of stack: UUID, in widgets: [Widget]) -> Widget? {
        let all = Self.stack(stack, in: widgets)
        return all.first { $0.id == shared.front[stack] } ?? all.first
    }

    /// With the others of their stacks, and with what is in the folders among them.
    static func whole(_ ids: Set<UUID>, in widgets: [Widget]) -> Set<UUID> {
        let inside = ids.union(widgets.filter { $0.folder.map(ids.contains) == true }.map(\.id))
        let stacks = Set(widgets.filter { inside.contains($0.id) }.compactMap { $0.stack?.id })
        return inside.union(widgets.filter { $0.stack.map { stacks.contains($0.id) } == true }.map(\.id))
    }

    // MARK: Keeping it right

    /// After every change: what is in a folder goes along with it, a stack stays in one place, and nothing belongs to something that is gone.
    static func tidy(_ widgets: inout [Widget], from old: [Widget]) {
        guard widgets.contains(where: { $0.stack != nil || $0.folder != nil }) else { return }
        let before = Dictionary(old.map { ($0.id, $0) }) { first, _ in first }
        let tiles = Dictionary(widgets.filter(\.isFolder).map { ($0.id, $0) }) { first, _ in first }
        for index in widgets.indices {
            // No folders in folders, and a folder is no part of a stack: how to open it would be a riddle.
            if tiles[widgets[index].id] != nil { (widgets[index].stack, widgets[index].folder) = (nil, nil) }
            guard let folder = widgets[index].folder else { continue }
            guard let tile = tiles[folder] else {
                widgets[index].folder = nil
                (widgets[index].centerX, widgets[index].centerY) = (min(max(widgets[index].centerX, 0.03), 0.97), min(max(widgets[index].centerY, 0.03), 0.97))
                continue
            }
            // One that was moved itself stays where it was put.
            guard let was = before[widgets[index].id], let from = before[folder], was.folder == folder, was.isAt(widgets[index]), !from.isAt(tile) else { continue }
            if was.screen == from.screen { widgets[index].screen = tile.screen }
            widgets[index].centerX += tile.centerX - from.centerX
            widgets[index].centerY += tile.centerY - from.centerY
        }
        leaveLonely(&widgets)
        for (id, some) in Dictionary(grouping: widgets.indices.filter { widgets[$0].stack != nil }, by: { widgets[$0].stack!.id }) {
            let known = some.filter { before[widgets[$0].id]?.stack?.id == id }
            let changed = known.first { index in
                guard let was = before[widgets[index].id] else { return false }
                return !was.isAt(widgets[index]) || (was.visible, was.folder, was.stack, was.isLocked) != (widgets[index].visible, widgets[index].folder, widgets[index].stack, widgets[index].isLocked)
            }
            let leader = widgets[changed ?? known.first ?? some[0]]
            for index in some {
                (widgets[index].centerX, widgets[index].centerY, widgets[index].screen) = (leader.centerX, leader.centerY, leader.screen)
                (widgets[index].visible, widgets[index].folder, widgets[index].stack, widgets[index].isLocked) = (leader.visible, leader.folder, leader.stack, leader.isLocked)
            }
        }
    }

    /// One is not a stack.
    static func leaveLonely(_ widgets: inout [Widget]) {
        let counts = Dictionary(widgets.compactMap { $0.stack.map { ($0.id, 1) } }, uniquingKeysWith: +)
        for index in widgets.indices where widgets[index].stack.map({ counts[$0.id] == 1 }) == true { widgets[index].stack = nil }
    }

    // MARK: Turning and opening

    func step(_ stack: UUID, by amount: Int) {
        let all = Self.stack(stack, in: Store.shared.document.widgets).filter(\.visible)
        guard all.count > 1, let top = Self.top(of: stack, in: all), let index = all.firstIndex(where: { $0.id == top.id }) else { return }
        show(all[((index + amount) % all.count + all.count) % all.count].id, forward: amount > 0)
    }

    /// Puts it on top of its stack.
    func show(_ id: UUID, forward: Bool = true) {
        let widgets = Store.shared.document.widgets
        guard let widget = widgets.first(where: { $0.id == id }), let stack = widget.stack, let old = Self.top(of: stack.id, in: widgets), old.id != id else { return }
        front[stack.id] = id
        due[stack.id] = nil
        // The window goes along, so its settings are about what is seen.
        let editor = Editor.shared
        if !editor.isEditing, editor.moreWidgets.isEmpty, editor.widgetID == old.id { editor.widgetID = id }
        Desktop.shared.refresh(from: CGVector(dx: 0, dy: forward ? -18 : 18))
    }

    /// Someone chose it in the list: then it has to be seen.
    func reveal(_ widget: Widget) {
        show(widget.id)
        if let folder = widget.folder, !open.contains(folder) { toggle(folder) }
    }

    func toggle(_ tile: UUID) {
        guard Store.shared.widget(tile)?.isFolder == true else { return }
        let closes = open.contains(tile)
        if closes { open.remove(tile) } else { open.insert(tile) }
        if closes, let folder = Editor.shared.widget?.folder, folder == tile { Editor.shared.widgetID = tile }
        Desktop.shared.refresh(from: CGVector(dx: 0, dy: 12))
    }

    /// A click on the tile on the desktop. An empty one is filled in the window.
    func click(_ tile: UUID) {
        guard Self.content(of: tile, in: Store.shared.document.widgets).isEmpty else { return toggle(tile) }
        let editor = Editor.shared
        (editor.tab, editor.isEditing, editor.widgetID) = (.widgets, false, tile)
        (NSApp.delegate as? AppDelegate)?.openWindow()
    }

    /// One swipe is one widget, however far it goes; of a wheel every notch counts, but not too fast.
    func scroll(_ stack: UUID, x: Double, y: Double, starts: Bool, ends: Bool, glides: Bool, isPrecise: Bool, now: Date = Date()) {
        if starts { (scrolled, isScrolledOut) = (0, false) }
        defer { if ends { (scrolled, isScrolledOut) = (0, false) } }
        guard !glides, !isScrolledOut else { return }
        let by = abs(x) > abs(y) ? x : y
        if isPrecise {
            scrolled += by
            guard abs(scrolled) >= 24 else { return }
            isScrolledOut = true
            step(stack, by: scrolled < 0 ? 1 : -1)
        } else if by != 0, now.timeIntervalSince(lastTurn) > 0.2 {
            lastTurn = now
            step(stack, by: by < 0 ? 1 : -1)
        }
    }

    // MARK: By itself

    /// Looks at the clock only when there is a stack that changes and that can be seen.
    func plan(_ document: Document, sleeps: Bool, now: Date = Date()) {
        var all: [UUID: Double] = [:]
        if !sleeps, document.showsWidgets { for stack in Desktop.present(document.widgets).compactMap(\.stack) where stack.every > 0 { all[stack.id] = stack.every } }
        due = due.filter { all[$0.key] == $0.value.every }
        for (id, every) in all where due[id] == nil { due[id] = (now.addingTimeInterval(every), every) }
        timer?.invalidate()
        timer = nil
        guard let next = due.values.map(\.date).min() else { return }
        let new = Timer(timeInterval: max(0.5, next.timeIntervalSince(now)), repeats: false) { [weak self] _ in self?.turn() }
        new.tolerance = 0.5
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }

    private func turn(now: Date = Date()) {
        let late = due.filter { $0.value.date <= now.addingTimeInterval(0.5) }
        for (id, value) in late {
            if isBusy(id) { due[id] = (now.addingTimeInterval(5), value.every) } else {
                due[id] = nil
                // Nobody sees it: then there is nothing to change.
                if let top = Self.top(of: id, in: Store.shared.document.widgets), Desktop.shared.panel(top.id)?.isPaused == false { step(id, by: 1) }
            }
        }
        plan(Store.shared.document, sleeps: Desktop.shared.screenSleeps)
    }

    /// Never taken away from under the mouse, or while someone writes in it or changes it.
    private func isBusy(_ stack: UUID) -> Bool {
        let widgets = Store.shared.document.widgets, desktop = Desktop.shared
        guard let top = Self.top(of: stack, in: widgets), let panel = desktop.panel(top.id) else { return false }
        if desktop.isArranging || panel.isBusy || panel.isHeld || panel.isPicked || panel.isKeyWindow || desktop.widget(at: NSEvent.mouseLocation) == top.id { return true }
        return desktop.isWindowOpen && Editor.shared.chosenWidgets.contains { $0.stack?.id == stack }
    }
}

// MARK: - Places next to a folder

extension Bundles {
    /// In rows below the tile, or above it when there is more room.
    static func rows(_ sizes: [CGSize], next tile: CGRect, in area: CGRect, gap: Double = 16) -> [CGRect] {
        guard let widest = sizes.map(\.width).max() else { return [] }
        let surface = sizes.reduce(0) { $0 + ($1.width + gap) * ($1.height + gap) }
        let limit = max(widest, min(area.width, surface.squareRoot() * 1.45))
        var places: [CGRect] = [], x = 0.0, y = 0.0, high = 0.0, wide = 0.0
        for size in sizes {
            if x > 0, x + size.width > limit { (x, y, high) = (0, y + high + gap, 0) }
            places.append(CGRect(x: x, y: y, width: size.width, height: size.height))
            x += size.width + gap
            (high, wide) = (max(high, size.height), max(wide, x - gap))
        }
        let height = y + high, isLeft = tile.midX < area.midX, below = tile.minY - gap - area.minY, above = area.maxY - tile.maxY - gap
        var left = isLeft ? tile.minX : tile.maxX - wide, top: Double
        if height <= below { top = tile.minY - gap } else if height <= above { top = tile.maxY + gap + height } else {
            // Nowhere enough room: next to it.
            left = isLeft ? tile.maxX + gap : tile.minX - gap - wide
            top = tile.midY + height / 2
        }
        left = max(area.minX, min(left, area.maxX - wide))
        top = min(area.maxY, max(top, area.minY + height))
        // Counted down until here, the screen counts up. On the right side the rows begin at the right.
        return places.map { CGRect(x: isLeft ? left + $0.minX : left + wide - $0.maxX, y: top - $0.maxY, width: $0.width, height: $0.height) }
    }

    /// Lays out everything in a folder again.
    static func arrange(_ tile: UUID, in widgets: inout [Widget]) {
        guard let folder = widgets.first(where: { $0.id == tile }), let screen = NSScreen.with(key: folder.screen) else { return }
        let all = content(of: tile, in: widgets)
        // A stack takes the room of its largest one.
        let sizes = all.map { widget in (widget.stack.map { stack($0.id, in: widgets) } ?? [widget]).map(\.box).reduce(CGSize.zero) { CGSize(width: max($0.width, $1.width), height: max($0.height, $1.height)) } }
        for (widget, place) in zip(all, rows(sizes, next: Desktop.frame(of: folder), in: screen.visibleFrame.insetBy(dx: 20, dy: 20))) {
            for index in widgets.indices where widgets[index].id == widget.id || widget.stack != nil && widgets[index].stack?.id == widget.stack?.id {
                widgets[index].screen = screen.key
                Desktop.place(&widgets[index], at: place)
            }
        }
    }
}

// MARK: - Making and changing them

extension Editor {
    /// Everything chosen in one place, on the spot of the first one. Stacks among them become one.
    func makeStack(_ ids: Set<UUID>) {
        let all = store.document.widgets.filter { Bundles.whole(ids.filter { store.widget($0)?.isFolder != true }, in: store.document.widgets).contains($0.id) && !$0.isFolder }
        guard all.count > 1, let first = all.first(where: { $0.id == widgetID }) ?? all.first(where: { $0.stack != nil }) ?? all.first else { return NSSound.beep() }
        let stack = first.stack ?? all.compactMap(\.stack).first ?? Stack(), place = Desktop.present(first) ?? first, members = Set(all.map(\.id))
        store.change { document in
            for index in document.widgets.indices where members.contains(document.widgets[index].id) {
                (document.widgets[index].stack, document.widgets[index].folder, document.widgets[index].visible) = (stack, first.folder, true)
                (document.widgets[index].centerX, document.widgets[index].centerY, document.widgets[index].screen) = (place.centerX, place.centerY, place.screen)
            }
        }
        chooseNothing()
        Bundles.shared.show(first.id)
        widgetID = first.id
        Desktop.shared.letGo()
    }

    /// In the folder among them, or in a new one.
    func putInFolder(_ ids: Set<UUID>, _ folder: UUID? = nil) {
        let widgets = store.document.widgets
        let known = folder ?? widgets.first { ids.contains($0.id) && $0.isFolder }?.id
        let members = Bundles.whole(ids.filter { store.widget($0)?.isFolder != true }, in: widgets)
        guard !members.isEmpty, let first = widgets.first(where: { $0.id == widgetID && members.contains($0.id) }) ?? widgets.first(where: { members.contains($0.id) }) else { return NSSound.beep() }
        var tile = Presets.widget("Folder").copied()
        if known == nil {
            let place = Desktop.present(first) ?? first
            tile.screen = place.screen
            tile.scale = min(1, tile.scaleRange.upperBound)
            Desktop.place(&tile, at: CGRect(x: Desktop.frame(of: place).midX - tile.box.width / 2, y: Desktop.frame(of: place).midY - tile.box.height / 2, width: tile.box.width, height: tile.box.height))
        }
        let id = known ?? tile.id
        store.change { document in
            if known == nil { document.widgets.append(tile) }
            for index in document.widgets.indices where members.contains(document.widgets[index].id) { (document.widgets[index].folder, document.widgets[index].visible) = (id, true) }
            Bundles.arrange(id, in: &document.widgets)
        }
        chooseNothing()
        widgetID = id
        Desktop.shared.letGo()
    }

    /// Next to the others again, in a free place.
    private func free(_ ids: [UUID], _ change: (inout Widget) -> Void) {
        store.change { document in
            for id in ids {
                guard let index = document.widgets.firstIndex(where: { $0.id == id }) else { continue }
                var widget = Desktop.present(document.widgets[index]) ?? document.widgets[index]
                change(&widget)
                // First out of it, so what shows there now counts as taken.
                document.widgets[index] = widget
                if let place = Desktop.freePlace(for: widget, among: document.widgets) { Desktop.place(&widget, at: place) }
                document.widgets[index] = widget
            }
        }
    }

    func leaveStack(_ id: UUID) { free([id]) { $0.stack = nil } }

    func takeApart(_ stack: UUID) {
        let top = Bundles.top(of: stack, in: store.document.widgets)?.id
        free(Bundles.stack(stack, in: store.document.widgets).map(\.id).filter { $0 != top }) { $0.stack = nil }
    }

    func leaveFolder(_ id: UUID) {
        guard let widget = store.widget(id) else { return }
        guard let stack = widget.stack else { return free([id]) { $0.folder = nil } }
        // All of a stack goes; it stays in one place because they follow the first one.
        store.change { document in
            guard let index = document.widgets.firstIndex(where: { $0.id == id }) else { return }
            document.widgets[index].folder = nil
            if let place = Desktop.freePlace(for: document.widgets[index], among: document.widgets.filter { $0.stack?.id != stack.id }) { Desktop.place(&document.widgets[index], at: place) }
        }
    }

    /// Let go above a folder: into it.
    func dropped(_ id: UUID) {
        guard let widget = store.widget(id), !widget.isFolder, let here = Desktop.present(widget) else { return }
        let middle = CGPoint(x: Desktop.frame(of: here).midX, y: Desktop.frame(of: here).midY)
        guard let tile = Desktop.present(store.document.widgets).last(where: { $0.isFolder && $0.id != widget.folder && Desktop.covers($0, middle) }) else { return }
        putInFolder([id], tile.id)
    }
}

// MARK: - On the desktop

/// Below a stack: how many there are, and which one shows. A click goes to that one.
final class DotsView: NSView {
    private var stack: UUID?, ids: [UUID] = [], index = 0
    private var step: Double { min(12, (bounds.width - 12) / Double(max(1, ids.count))) }

    func show(_ widget: Widget, in widgets: [Widget]) {
        let all = widget.stack.map { stack in Bundles.stack(stack.id, in: widgets).filter(\.visible) } ?? []
        (stack, ids, index) = (widget.stack?.id, all.map(\.id), all.firstIndex { $0.id == widget.id } ?? 0)
        isHidden = widget.stack?.showsDots != true || all.count < 2
        setAccessibilityElement(!isHidden)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L("Next widget in this stack"))
        needsDisplay = true
    }

    /// In the margin below the widget, in the middle.
    func put(below widget: CGRect) {
        let width = min(max(widget.width, 40), Double(ids.count) * 12 + 12)
        frame = CGRect(x: widget.midX - width / 2, y: widget.minY - 19, width: width, height: 14)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool { stack.map { Bundles.shared.step($0, by: 1) }; return stack != nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.28).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        let size = min(6, step * 0.6), start = bounds.midX - step * Double(ids.count) / 2
        for number in ids.indices {
            NSColor.white.withAlphaComponent(number == index ? 1 : 0.45).setFill()
            NSBezierPath(ovalIn: CGRect(x: start + step * (Double(number) + 0.5) - size / 2, y: bounds.midY - size / 2, width: size, height: size)).fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard !ids.isEmpty else { return }
        let x = convert(event.locationInWindow, from: nil).x - (bounds.midX - step * Double(ids.count) / 2)
        let new = min(max(Int(x / step), 0), ids.count - 1)
        if new == index { stack.map { Bundles.shared.step($0, by: 1) } } else { Bundles.shared.show(ids[new], forward: new > index) }
    }
}

/// The tile of a folder: small pictures of what is in it.
struct FolderView: View {
    let store: Store
    @ObservedObject var bundles: Bundles
    let element: Element
    let color: Color, color2: Color
    let k: Double
    let stage: Stage
    /// The desktop draws a new widget just before the store has it, so what the store tells afterwards counts.
    @Local private var known: [Widget]?

    var body: some View {
        let widgets = known ?? store.document.widgets, tile = stage == .sample ? nil : widgets.first { $0.elements.contains { $0.id == element.id } }
        let all = tile.map { Bundles.content(of: $0.id, in: widgets) } ?? [], isOpen = tile.map { bundles.open.contains($0.id) } == true && stage != .picture
        Button { if let tile { bundles.click(tile.id) } } label: {
            GeometryReader { space in
                let side = min(space.size.width, space.size.height)
                ZStack {
                    if element.folderLook == .symbol { symbol(element.symbol, side) } else { pictures(all, side) }
                    if isOpen {
                        Image(systemName: "xmark").font(.system(size: side * 0.2, weight: .bold)).foregroundColor(color)
                    }
                }
                .frame(width: space.size.width, height: space.size.height)
            }
        }
        .buttonStyle(Pressed()).accessibilityLabel(isOpen ? L("Close the folder") : L("Open the folder"))
        .onReceive(store.$document.map(\.widgets).removeDuplicates().receive(on: DispatchQueue.main)) { known = $0 }
    }

    private func cell(_ side: Double) -> some View { RoundedRectangle(cornerRadius: side * 0.2, style: .continuous).fill(color2.opacity(0.2)) }

    private func symbol(_ name: String, _ side: Double) -> some View {
        cell(side).overlay(Image(systemName: name).resizable().scaledToFit().foregroundColor(color).padding(side * 0.26)).frame(width: side, height: side)
    }

    private func pictures(_ all: [Widget], _ side: Double) -> some View {
        let count = element.folderLook == .nine ? 3 : 2, gap = side * 0.06, size = (side - gap * Double(count - 1)) / Double(count)
        let samples = ["clock.fill", "cloud.sun.fill", "music.note", "calendar", "photo.fill", "moon.fill", "timer", "leaf.fill", "note.text"]
        return VStack(spacing: gap) {
            ForEach(0..<count, id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(0..<count, id: \.self) { column in
                        let index = row * count + column
                        if index < all.count {
                            let widget = all[index]
                            cell(size).overlay(WidgetView(widget: widget, theme: store.document.theme, k: min(size / widget.width, size / widget.height) * 0.9, stage: .picture).allowsHitTesting(false))
                                .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)).frame(width: size, height: size)
                        } else if all.isEmpty { symbol(samples[index], size) } else { cell(size).frame(width: size, height: size) }
                    }
                }
            }
        }
        .opacity(bundles.open.isEmpty || !isOpen(all) ? 1 : 0.35)
    }

    private func isOpen(_ all: [Widget]) -> Bool { stage != .picture && all.first?.folder.map(bundles.open.contains) == true }
}

// MARK: - In the window

/// For several chosen widgets.
struct BundleButtons: View {
    let ids: Set<UUID>
    let editor: Editor

    var body: some View {
        let count = editor.store.document.widgets.filter { ids.contains($0.id) && !$0.isFolder }.count
        Button { editor.makeStack(ids) } label: { Label(L("Make a stack"), systemImage: "square.stack") }.disabled(count < 2).explained(L("Puts them on top of each other, scroll to see the next one"))
        Button { editor.putInFolder(ids) } label: { Label(L("Put in a folder"), systemImage: "folder") }.disabled(count < 1).explained(L("Puts them away in a folder that opens with a click"))
    }
}

/// About the stack or the folder of the chosen widget.
struct BundlePanel: View {
    let widget: Widget
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor
    @ObservedObject private var bundles = Bundles.shared
    @Environment(\.style) private var style

    var body: some View {
        if widget.isFolder { box { folder } } else {
            if let stack = widget.stack { box { self.stack(stack) } }
            if let tile = store.widget(widget.folder) {
                HStack {
                    Label(L("In the folder “%@”", tile.name), systemImage: "folder").lineLimit(1)
                    Spacer()
                    Button(L("Take out")) { editor.leaveFolder(widget.id) }.explained(L("Puts this widget on your desktop again"))
                }
            }
        }
    }

    private func box(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(style.shape(0.75).fill(Color.primary.opacity(0.05)))
    }

    @ViewBuilder private func stack(_ stack: Stack) -> some View {
        let all = Bundles.stack(stack.id, in: store.document.widgets), index = all.firstIndex { $0.id == widget.id } ?? 0
        HStack(spacing: 4) {
            Label(L("Stack: %d of %d", index + 1, all.count), systemImage: "square.stack").font(.system(size: 13, weight: .semibold))
            Spacer()
            Button { bundles.step(stack.id, by: -1) } label: { Image(systemName: "chevron.up") }.help(L("Previous")).accessibilityLabel(L("Previous"))
            Button { bundles.step(stack.id, by: 1) } label: { Image(systemName: "chevron.down") }.help(L("Next")).accessibilityLabel(L("Next"))
        }
        ForEach(all) { other in
            row(other, isOn: other.id == widget.id) { editor.leaveStack(other.id) }
        }
        MenuRow(L("Changes by itself"), Binding(get: { stack.every }, set: { new in change { $0.every = new } }),
                (Stack.choices.contains(stack.every) ? Stack.choices : (Stack.choices + [stack.every]).sorted()).map { ($0, Stack.title($0)) })
        SwitchRow(L("Dots below it"), Binding(get: { stack.showsDots }, set: { on in change { $0.showsDots = on } }))
        Note(L("Scroll on your desktop to see the next one."))
        Lines(gap: 8) {
            add { editor.makeStack([widget.id, $0]) }
            Button(L("Take apart")) { editor.takeApart(stack.id) }.explained(L("Puts the widgets next to each other again"))
        }
    }

    private func change(_ body: (inout Stack) -> Void) {
        store.changeWidget(widget.id) { if var stack = $0.stack { body(&stack); $0.stack = stack } }
    }

    @ViewBuilder private var folder: some View {
        let all = Bundles.content(of: widget.id, in: store.document.widgets)
        HStack {
            Label(L("In this folder"), systemImage: "folder").font(.system(size: 13, weight: .semibold))
            Spacer()
            if !all.isEmpty { Button(bundles.open.contains(widget.id) ? L("Close") : L("Open")) { bundles.toggle(widget.id) }.explained(L("Shows or hides what is in the folder, as a click on your desktop does")) }
        }
        ForEach(all) { other in row(other, isOn: false) { editor.leaveFolder(other.id) } }
        Note(all.isEmpty ? L("Still empty. Add widgets here, or drag them onto the folder.") : L("Click the folder on your desktop to open and close it. Removing the folder keeps the widgets."))
        Lines(gap: 8) {
            add { editor.putInFolder([$0], widget.id) }
            if !all.isEmpty { Button(L("Tidy up")) { store.change { Bundles.arrange(widget.id, in: &$0.widgets) } }.help(L("Puts the widgets in rows next to the folder again")) }
        }
    }

    private func row(_ other: Widget, isOn: Bool, _ leave: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Button { editor.choose(other) } label: { Text(other.name).fontWeight(isOn ? .semibold : .regular).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
            Button(action: leave) { Image(systemName: "arrow.up.forward.square") }.buttonStyle(.plain).foregroundColor(.quiet).help(L("Take out")).accessibilityLabel(L("Take out “%@”", other.name))
        }
    }

    /// Everything that is not in it yet.
    private func add(_ use: @escaping (UUID) -> Void) -> some View {
        let others = store.document.widgets.filter { !$0.isFolder && $0.id != widget.id && (widget.isFolder ? $0.folder != widget.id : $0.stack == nil || $0.stack?.id != widget.stack?.id) }
        return Menu(L("Add")) { ForEach(others) { other in Button(other.name) { use(other.id) } } }.fixedSize().disabled(others.isEmpty)
    }
}
