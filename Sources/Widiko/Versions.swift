import SwiftUI

extension Widget {
    /// The kind of widget it is, to find others like it.
    var category: Category? {
        Presets.shown.first { $0.id == preset }?.category ?? (elements.contains { $0.kind == .music } ? .music : nil)
    }

    /// Ready-made ones of the same kind, after your own.
    var versions: [Widget] {
        guard let category else { return [] }
        return Store.shared.document.mine.filter { $0.category == category } + Presets.shown.filter { $0.category == category }.map(\.widget)
    }

    /// Another widget in the same place, with the same player.
    func exchanged(for other: Widget) -> Widget {
        var new = other.copied()
        (new.id, new.centerX, new.centerY, new.screen, new.scale, new.visible, new.isBehind, new.rotation, new.isLifted, new.stack, new.folder, new.isLocked) = (id, centerX, centerY, screen, scale, visible, isBehind, rotation, isLifted, stack, folder, isLocked)
        if let player = elements.first(where: { $0.kind == .music })?.player { for index in new.elements.indices where new.elements[index].kind == .music { new.elements[index].player = player } }
        return new
    }

    /// To use again: always to be seen, also when this one is hidden or behind the landscape.
    func kept(as name: String) -> Widget {
        var copy = copied()
        (copy.name, copy.isBehind, copy.visible) = (name, false, true)
        return copy
    }
}

extension Editor {
    func exchange(_ id: UUID, for other: Widget) {
        elementID = nil
        store.changeWidget(id) { $0 = $0.exchanged(for: other) }
    }

    /// A copy to use again, also after the widget itself is gone.
    func keep(_ widget: Widget) {
        let names = Set(store.document.mine.map(\.name))
        let copy = widget.kept(as: names.contains(widget.name) ? (2...).lazy.map { "\(widget.name) \($0)" }.first { !names.contains($0) }! : widget.name)
        store.change { $0.mine.append(copy) }
    }
}

/// Other widgets of the same kind, to change to without adding a new one.
struct VersionPicker: View {
    let widget: Widget
    @ObservedObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(title: L("Change to")) {
                Button(L("Keep this widget")) { Editor.shared.keep(widget) }.controlSize(.small).help(L("Keeps this whole widget under Add widgets, to use again"))
            }
            Note(L("Another widget of the same kind, on the same place."))
            ScrollView(.horizontal, showsIndicators: false) { LazyHStack(alignment: .top, spacing: 8) {
                ForEach(widget.versions) { other in
                    let isMine = store.document.mine.contains { $0.id == other.id }
                    Card(title: other.name, isSelected: !isMine && other.preset == widget.preset, onRemove: isMine ? { store.change { $0.mine.removeAll { $0.id == other.id } } } : nil, choose: { Editor.shared.exchange(widget.id, for: other) }) {
                        GeometryReader { space in
                            WidgetView(widget: other, theme: store.document.theme, k: min(space.size.width * 0.84 / other.width, space.size.height * 0.8 / other.height), stage: .sample).frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .background(WallpaperPicture(screen: widget.screen, theme: store.document.theme, small: true))
                    }
                    .frame(width: 78)
                }
            } }
            .frame(height: 72)
        }
    }
}

/// The same as a list.
struct VersionMenu: View {
    let widget: Widget

    var body: some View {
        let versions = widget.versions
        if !versions.isEmpty { Menu(L("Change to")) { ForEach(versions) { other in Button(other.name) { Editor.shared.exchange(widget.id, for: other) } } } }
    }
}

/// With the right mouse button on a widget on the desktop. Only widgets that can be clicked hear the mouse there.
struct DesktopMenu: ViewModifier {
    let widget: Widget
    let isOn: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if isOn, widget.isInteractive {
            content.contextMenu {
                Button(L("Edit…")) {
                    (Editor.shared.widgetID, Editor.shared.tab, Editor.shared.isEditing) = (widget.id, .widgets, true)
                    (NSApp.delegate as? AppDelegate)?.openWindow()
                }
                if !widget.isLocked { TurnMenu(widget: widget) }
                LockMenu(widget: widget)
                VersionMenu(widget: widget)
                Button(L("Keep as my own widget")) { Editor.shared.keep(widget) }
                if widget.folder != nil { Button(L("Take out of the folder")) { Editor.shared.leaveFolder(widget.id) } }
                if widget.stack != nil { Button(L("Take out of the stack")) { Editor.shared.leaveStack(widget.id) } }
            }
        } else { content }
    }
}
