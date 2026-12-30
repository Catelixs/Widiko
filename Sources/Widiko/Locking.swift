import SwiftUI

// A widget that is locked stays where it is: dragging, turning, resizing and lining up leave it alone. Everything else in it still works.

extension Editor {
    func lock(_ ids: Set<UUID>, _ on: Bool) { store.changeWidgets(ids) { $0.isLocked = on } }
}

struct LockRow: View {
    let widget: Widget

    var body: some View {
        SwitchRow(L("Lock in place"), Binding(get: { widget.isLocked }, set: { Editor.shared.lock([widget.id], $0) }))
            .help(L("Then it cannot be moved, resized or rotated by accident. Clicking in it still works."))
    }
}

struct LockMenu: View {
    let widget: Widget
    var body: some View { Button(widget.isLocked ? L("Unlock") : L("Lock in place")) { Editor.shared.lock([widget.id], !widget.isLocked) } }
}

/// Where the button to resize would be.
struct LockBadge: View {
    @Environment(\.style) private var style

    var body: some View {
        Image(systemName: "lock.fill").font(.system(size: 9, weight: .bold)).foregroundColor(.white).frame(width: 18, height: 18)
            .background(Circle().fill(style.accentColor)).overlay(Circle().stroke(Color.white, lineWidth: 1.5)).allowsHitTesting(false).accessibilityLabel(L("Locked"))
    }
}
