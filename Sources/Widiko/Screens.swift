import AppKit
import SwiftUI

extension NSScreen {
    /// The connected screens with their names; two of the same kind get a number.
    static var choices: [(key: String, name: String)] {
        var all: [(key: String, name: String)] = [], names: [String: Int] = [:]
        for screen in screens {
            let count = names[screen.localizedName, default: 0] + 1
            names[screen.localizedName] = count
            all.append((screen.key, count == 1 ? screen.localizedName : "\(screen.localizedName) (\(count))"))
        }
        #if DEBUG
        // To see the window as with two screens; nothing can really go there.
        if let name = Hook.value("WIDIKO_EXTRA_SCREEN") { all.append(("extra", name)) }
        #endif
        return all
    }

    static func isConnected(_ key: String) -> Bool { screens.contains { $0.key == key } }
}

extension Widget {
    /// Its screen was unplugged. Without a screen of its own it lives on the first one.
    var isAway: Bool { !screen.isEmpty && !NSScreen.isConnected(screen) }

    /// The same widget with the same contents, wherever it is and however large.
    func isTwin(of other: Widget) -> Bool {
        guard name == other.name, elements.count == other.elements.count else { return false }
        func bare(_ widget: Widget) -> Widget {
            var new = widget
            (new.id, new.screen, new.centerX, new.centerY, new.scale, new.isBehind, new.stack, new.folder) = (id, "", 0, 0, 1, false, nil, nil)
            for index in new.elements.indices { new.elements[index].id = elements[index].id }
            return new
        }
        return bare(self) == bare(other) && zip(elements, other.elements).allSatisfy { Live.shared.isSame($0.id, $1.id) }
    }

    /// The same place on a screen of another size, and as large there as it was here.
    func carried(from old: CGSize, to new: CGSize) -> Widget {
        var widget = self
        let most = min(Self.scales.upperBound, min(new.width / width, new.height / height) * 0.95)
        widget.scale = max(Self.scales.lowerBound, min(scale * min(new.width / old.width, new.height / old.height), most))
        return widget
    }
}

/// Where the widgets of an unplugged screen are for now. This is never saved, so
/// they go back to exactly their own place when that screen returns.
struct Guests: Equatable {
    struct Place: Equatable { var screen: String, x: Double, y: Double, scale: Double }
    var places: [UUID: Place] = [:]
    /// No room for it, or its twin is already there.
    var hidden: Set<UUID> = []
}

extension Desktop {
    /// The visible widgets as they are on the desktop right now.
    static func present(_ widgets: [Widget]) -> [Widget] { Bundles.shown(widgets).compactMap(present) }

    static func present(_ widget: Widget) -> Widget? {
        guard let widget = placed(widget), widget.folder != nil, let screen = NSScreen.with(key: widget.screen) else { return placed(widget) }
        // A folder at the edge of the screen: what comes out of it can still be seen.
        let frame = frame(of: widget), whole = inside(frame, screen)
        guard whole != frame else { return widget }
        var new = widget
        place(&new, at: whole)
        return new
    }

    private static func placed(_ widget: Widget) -> Widget? {
        let guests = shared.guests
        guard guests != Guests(), widget.isAway else { return widget }
        if guests.hidden.contains(widget.id) { return nil }
        guard let place = guests.places[widget.id] else { return widget }
        var new = widget
        (new.screen, new.centerX, new.centerY, new.scale) = (place.screen, place.x, place.y, place.scale)
        return new
    }

    /// Finds a free place for the widgets of an unplugged screen. Those that belong here never move for them.
    static func findGuests(_ widgets: [Widget], before: Guests, shows: Bool) -> Guests {
        let visible = Bundles.shown(widgets), away = visible.filter(\.isAway), home = visible.filter { !$0.isAway }
        guard !away.isEmpty, let screen = NSScreen.screens.first else { return Guests() }
        var guests = Guests()
        guard shows else {
            guests.hidden = Set(away.map(\.id))
            return guests
        }
        // Everything came from another Mac or another screen: it stays as it was made.
        guard !home.isEmpty else { return guests }
        var taken = home
        let clock = Neighbour.shared.clockAreas(on: screen)
        for widget in away {
            if home.contains(where: { widget.isTwin(of: $0) }) {
                guests.hidden.insert(widget.id)
                continue
            }
            var guest: Widget?
            for part in [1, 0.8, 0.65, 0.5, 0.35] {
                var new = widget
                new.screen = screen.key
                // Smaller when that is needed to fit, but never too small to read.
                new.scale = max(min(widget.scale, 0.6), min(widget.scale, new.scaleRange.upperBound) * part)
                // Where it was a moment ago, so it does not jump around.
                if let old = before.places[widget.id], old.screen == screen.key, old.scale == new.scale { (new.centerX, new.centerY) = (old.x, old.y) }
                let frame = inside(Self.frame(of: new), screen)
                let isFree = !(taken.map(Self.frame) + clock).contains { $0.intersects(frame) }
                place(&new, at: frame)
                if isFree { guest = new } else if let free = freePlace(for: new, among: taken) {
                    place(&new, at: free)
                    guest = new
                }
                if guest != nil { break }
            }
            guard let guest else {
                guests.hidden.insert(widget.id)
                continue
            }
            taken.append(guest)
            guests.places[widget.id] = Guests.Place(screen: screen.key, x: guest.centerX, y: guest.centerY, scale: guest.scale)
        }
        return guests
    }

    /// The same rectangle, moved until all of it can be seen.
    static func inside(_ frame: CGRect, _ screen: NSScreen, margin: Double = 0) -> CGRect {
        let area = screen.visibleFrame.insetBy(dx: margin, dy: margin)
        return CGRect(x: max(area.minX, min(frame.minX, area.maxX - frame.width)), y: max(area.minY, min(frame.minY, area.maxY - frame.height)), width: frame.width, height: frame.height)
    }
}

extension Editor {
    /// The same spot on another screen, or the free place closest to it.
    func move(_ id: UUID, to key: String) {
        guard let screen = NSScreen.screens.first(where: { $0.key == key }), var widget = store.widget(id), widget.isAway || NSScreen.with(key: widget.screen)?.key != key else { return }
        widget = widget.isAway ? Desktop.present(widget) ?? widget : widget
        widget.screen = key
        widget.scale = min(widget.scale, widget.scaleRange.upperBound)
        Desktop.place(&widget, at: Desktop.inside(Desktop.frame(of: widget), screen))
        if let free = Desktop.freePlace(for: widget, among: store.document.widgets) { Desktop.place(&widget, at: free) }
        store.changeWidget(id) { $0 = widget }
        widgetID = id
        screenKey = key
    }

    /// Everything on one screen also on another one, at the same places.
    func copyLayout(from: String, to key: String) {
        guard from != key, let old = NSScreen.screens.first(where: { $0.key == from }), let new = NSScreen.screens.first(where: { $0.key == key }) else { return }
        func on(_ screen: NSScreen) -> [Widget] { store.document.widgets.filter { $0.visible && !$0.isAway && NSScreen.with(key: $0.screen)?.key == screen.key } }
        let there = Set(on(new).map(\.id)), originals = on(old)
        guard !originals.isEmpty else { return NSSound.beep() }
        if !there.isEmpty {
            let alert = NSAlert()
            alert.messageText = L("Replace the widgets on “%@”?", NSScreen.choices.first { $0.key == key }?.name ?? "")
            alert.informativeText = L("They make room for a copy of this layout. You can undo this.")
            alert.addButton(withTitle: L("Replace"))
            alert.addButton(withTitle: L("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let copies = zip(originals, originals.copiedTogether()).map { original, twin -> Widget in
            var copy = twin.carried(from: old.frame.size, to: new.frame.size)
            copy.screen = key
            for (a, b) in zip(original.elements, copy.elements) { Live.shared.copy(a.id, to: b.id) }
            return copy
        }
        store.change {
            $0.widgets.removeAll { there.contains($0.id) }
            $0.widgets += copies
        }
        widgetID = nil
        screenKey = key
    }
}

/// "Move to screen", only when there is somewhere to go.
struct ScreenMenu: View {
    let widget: Widget
    let editor: Editor

    var body: some View {
        let here = widget.isAway ? "" : NSScreen.with(key: widget.screen)?.key ?? "", others = NSScreen.choices.filter { $0.key != here }
        if !others.isEmpty {
            Menu(L("Move to screen")) {
                ForEach(others, id: \.key) { screen in Button(screen.name) { editor.move(widget.id, to: screen.key) } }
            }
        }
    }
}

/// Which screen the preview shows, and its layout to another one.
struct ScreenBar: View {
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor

    var body: some View {
        let screens = NSScreen.choices, here = editor.screen?.key ?? ""
        if screens.count > 1 {
            HStack(spacing: 8) {
                let picker = Picker(L("Screen"), selection: Binding(get: { here }, set: { editor.screenKey = $0 })) {
                    ForEach(screens, id: \.key) { Text($0.name).tag($0.key) }
                }
                .labelsHidden().fixedSize()
                // More screens or long names: a list instead of buttons.
                if screens.map(\.name).joined().count > 40 { picker.pickerStyle(.menu) } else { picker.pickerStyle(.segmented) }
                Menu {
                    ForEach(screens.filter { $0.key != here }, id: \.key) { screen in Button(screen.name) { editor.copyLayout(from: here, to: screen.key) } }
                } label: { Label(L("Copy layout to"), systemImage: "rectangle.on.rectangle").labelStyle(.titleAndIcon) }
                    .disabled(!store.document.widgets.contains { $0.visible && !$0.isAway && NSScreen.with(key: $0.screen)?.key == here })
                    .fixedSize().help(L("Puts the same widgets on another screen, at the same places."))
            }
            .modifier(FreshColours())
        }
    }
}

/// In the column next to the preview: the screen of the chosen widget.
struct ScreenChoice: View {
    let widget: Widget
    let editor: Editor

    var body: some View {
        if widget.isAway, let first = NSScreen.screens.first {
            VStack(alignment: .leading, spacing: 8) {
                Text(Desktop.present([widget]).isEmpty ? L("This widget belongs to a screen that is not connected. It comes back together with that screen.")
                     : L("This widget belongs to a screen that is not connected. It is here for now and goes back when you connect that screen."))
                    .font(.system(size: 12)).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
                Button(L("Keep it on this screen")) { editor.move(widget.id, to: first.key) }.explained(L("Moves the widget here for good"))
            }
        } else if NSScreen.choices.count > 1 {
            HStack {
                Text(L("Screen")).fixedSize()
                Spacer(minLength: 12)
                // Its own width at most: names of screens can be long.
                Picker(L("Screen"), selection: Binding(get: { NSScreen.with(key: widget.screen)?.key ?? "" }, set: { editor.move(widget.id, to: $0) })) {
                    ForEach(NSScreen.choices, id: \.key) { Text($0.name).tag($0.key) }
                }
                .labelsHidden().frame(maxWidth: 190, alignment: .trailing).modifier(FreshColours())
            }
        }
    }
}
