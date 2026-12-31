import SwiftUI

// Which widget lies on top when they overlap: the later in the list, the higher. A widget that cannot be clicked lies below
// all that can, until someone brings it forward (`isLifted`). Clicks go through it, so the one below still works.

enum Layers {
    /// From the lowest to the highest.
    static func order(_ widgets: [Widget]) -> [Widget] { 
        let loose = widgets.filter { $0.folder == nil }
        // What comes out of a folder lies on top of the rest.
        return loose.filter { !$0.isInteractive && !$0.isLifted } + loose.filter { $0.isInteractive || $0.isLifted } + widgets.filter { $0.folder != nil }
    }

    static func overlap(_ a: Widget, _ b: Widget) -> Bool {
        a.id != b.id && NSScreen.with(key: a.screen)?.key == NSScreen.with(key: b.screen)?.key && Desktop.frame(of: a).insetBy(dx: 1, dy: 1).intersects(Desktop.frame(of: b).insetBy(dx: 1, dy: 1))
    }

    /// Those that need a window above the desktop icons: what can be clicked, and what lies on top of that.
    static func raised(_ shown: [Widget]) -> Set<UUID> {
        var high: [Widget] = []
        for widget in order(shown) where widget.isInteractive || (widget.isLifted || widget.folder != nil) && high.contains(where: { overlap($0, widget) }) { high.append(widget) }
        return Set(high.map(\.id))
    }

    /// The nearest one above or below it that it overlaps.
    static func neighbour(of id: UUID, up: Bool, in widgets: [Widget]) -> Widget? {
        let all = order(Desktop.present(widgets))
        guard let index = all.firstIndex(where: { $0.id == id }) else { return nil }
        func passes(_ other: Widget) -> Bool { (other.folder == nil) == (all[index].folder == nil) && overlap(other, all[index]) }
        return up ? all[(index + 1)...].first(where: passes) : all[..<index].last(where: passes)
    }

    /// Past the nearest one it overlaps, so every step shows.
    static func moved(_ id: UUID, up: Bool, in widgets: [Widget]) -> [Widget] {
        guard let other = neighbour(of: id, up: up, in: widgets) else { return widgets }
        var all = order(widgets)
        guard let from = all.firstIndex(where: { $0.id == id }), let to = all.firstIndex(where: { $0.id == other.id }) else { return widgets }
        all.insert(all.remove(at: from), at: to)
        // The others of a stack go along, in their own order.
        if let stack = all[to].stack {
            let mates = widgets.filter { $0.stack?.id == stack.id }, low = all[..<to].filter { $0.stack?.id != stack.id }, high = all[(to + 1)...].filter { $0.stack?.id != stack.id }
            all = low + mates + high
        }
        var canClickBelow = false
        for index in all.indices {
            if all[index].isInteractive { canClickBelow = true } else { all[index].isLifted = canClickBelow }
        }
        return all
    }

    static func move(_ id: UUID, up: Bool) {
        let store = Store.shared
        guard neighbour(of: id, up: up, in: store.document.widgets) != nil else { return NSSound.beep() }
        store.change { $0.widgets = moved(id, up: up, in: $0.widgets) }
    }
}

/// Only there while the widget overlaps another one.
struct LayerButtons: View {
    let widget: Widget
    @ObservedObject var store: Store

    var body: some View {
        let above = Layers.neighbour(of: widget.id, up: true, in: store.document.widgets), below = Layers.neighbour(of: widget.id, up: false, in: store.document.widgets)
        if above != nil || below != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Overlaps another widget")).font(.system(size: 13, weight: .semibold))
                let buttons = Group {
                    Button { Layers.move(widget.id, up: true) } label: { Label(L("Bring forward"), systemImage: "square.2.layers.3d.top.filled") }.disabled(above == nil).explained(L("Over the widget that lies on top of it now"))
                    Button { Layers.move(widget.id, up: false) } label: { Label(L("Send backward"), systemImage: "square.2.layers.3d.bottom.filled") }.disabled(below == nil).explained(L("Under the widget that lies below it now"))
                }
                ViewThatFits(in: .horizontal) { HStack { buttons }; VStack(alignment: .leading) { buttons } }
                if widget.isInteractive, let above, above.isInteractive {
                    Text(L("“%@” lies on top. Where they overlap, a click goes to that one.", above.name)).font(.system(size: 12)).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct LayerMenu: View {
    let widget: Widget

    var body: some View {
        let all = Store.shared.document.widgets
        Button(L("Bring forward")) { Layers.move(widget.id, up: true) }.disabled(Layers.neighbour(of: widget.id, up: true, in: all) == nil)
        Button(L("Send backward")) { Layers.move(widget.id, up: false) }.disabled(Layers.neighbour(of: widget.id, up: false, in: all) == nil)
    }
}
