import SwiftUI

/// A finished look for any widget: colours, background, letters and corners together.
struct Template: Identifiable {
    let id: String
    let look: Surprise
    var title: String { L(id) }

    private static func make(_ name: String, _ style: WidgetStyle, _ theme: Theme, _ font: String, _ radius: Double, _ adjust: (inout Surprise) -> Void = { _ in }) -> Template {
        var look = Surprise()
        (look.style, look.theme, look.font, look.radius) = (style, theme, font, radius)
        look.theme.id = Theme.customID
        look.blocks = false
        adjust(&look)
        return Template(id: name, look: look)
    }

    private static func theme(_ background: String, _ text: String, _ muted: String, _ accent: String, _ accent2: String) -> Theme {
        Theme(id: Theme.customID, background: background + "FF", text: text + "FF", muted: muted + "FF", accent: accent + "FF", accent2: accent2 + "FF")
    }

    static let all: [Template] = [
        make("Midnight", .glass, Theme(), "system", 0.16),
        make("Paper", .solid, Theme.all[1], "serif", 0.05) { $0.mark = .square },
        make("Sunset", .colour, theme("#2B1830", "#FFF1E8", "#CDA9B8", "#F0603F", "#E0407A"), "rounded", 0.2),
        make("Ocean", .glass, Theme.all[4], "rounded", 0.28),
        make("Forest", .solid, Theme.all[2], "rounded", 0.2) { $0.corners = [true, false, true, false] },
        make("Aurora", .colour, theme("#101430", "#EEF3FF", "#9AA3CF", "#2C8C9E", "#5B57C9"), "system", 0.16) { $0.angle = 90 },
        make("Neon", .outline, theme("#0C0716", "#FFFFFF", "#B9A9D6", "#FF5CC8", "#4FE3FF"), "rounded", 0.12) { $0.border = Tint(.accent); $0.face = .hours },
        make("Terminal", .solid, theme("#0A0F0A", "#7DFF9B", "#4FAE66", "#7DFF9B", "#E8FF7A"), "mono", 0.03) { $0.blocks = true; $0.roundEnds = false; $0.mark = .square },
        make("Newspaper", .solid, theme("#FBFAF6", "#141414", "#5E5B55", "#A8201A", "#141414"), "serif", 0) { $0.roundEnds = false; $0.face = .numbers; $0.mark = .ring },
        make("Candy", .colour, theme("#40122F", "#FFFFFF", "#F0C8DE", "#D94A92", "#8A55D7"), "rounded", 0.3),
        make("Rose", .glass, Theme.all[6], "serif", 0.22),
        make("Espresso", .solid, theme("#2A2220", "#FBF3EC", "#C5B0A2", "#F0A26E", "#E9D8A6"), "serif", 0.12) { $0.face = .numbers },
        make("Mint", .solid, theme("#EEF6F1", "#1B2B25", "#587066", "#24795B", "#B65C2B"), "rounded", 0.2),
        make("High contrast", .solid, theme("#000000", "#FFFFFF", "#D5D5D5", "#FFD60A", "#64D2FF"), "system", 0.12) { $0.face = .numbers; $0.border = Tint(.text) }
    ]
}

/// The look of a widget you made yourself, to use on others.
struct OwnLook: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var backdrop: Backdrop
    var theme: Theme?
    var font: String
    /// Part of the shortest side, so it suits every size.
    var radius: Double
    /// Letters and icons with a shadow of their own.
    var shadow: Bool

    init(of widget: Widget, name: String) {
        self.name = name
        backdrop = widget.backdrop
        // A photo belongs to the widget, not to the look.
        backdrop.image = ""
        theme = widget.theme
        // Moving colours are the background of their widget; another widget gets them as an ordinary gradient.
        if let cover = widget.movingCover {
            (backdrop.fill, backdrop.fill2, backdrop.gradient, backdrop.opacity) = (cover.color, cover.color2, true, cover.opacity)
            if theme == nil { theme = WidgetStyle.vivid(Store.shared.document.theme) }
        }
        let parts = widget.elements.filter(\.kind.usesFont)
        font = parts.max { $0.fontSize < $1.fontSize }?.font ?? Element(.text).font
        radius = widget.backdrop.cornerRadius / min(widget.width, widget.height)
        shadow = widget.backdrop.shape == .none && widget.elements.contains(where: \.shadow)
    }

    func applied(to widget: Widget) -> Widget {
        var new = widget
        new.backdrop = backdrop
        new.backdrop.image = widget.backdrop.image
        new.backdrop.cornerRadius = (radius * min(widget.width, widget.height)).rounded()
        new.theme = theme
        for index in new.elements.indices {
            if new.elements[index].kind.usesFont { new.elements[index].font = font }
            if new.elements[index].id == widget.movingCover?.id { (new.elements[index].color, new.elements[index].color2) = (backdrop.fill, backdrop.gradient ? backdrop.fill2 : Tint(.accent)) }
            // The colour of the old paper disappears, so letters made for it do too.
            if widget.backdrop.fill.role == nil, backdrop.fill.role != nil, new.elements[index].color.role == nil { new.elements[index].color = Tint(.text) }
            if (widget.backdrop.shape == .none) != (backdrop.shape == .none) { new.elements[index].shadow = shadow }
        }
        new.fitShape()
        return new
    }
}

extension Editor {
    func saveLook(of widget: Widget) {
        Store.shared.change { document in
            let names = Set(document.looks.map(\.name)), number = (1...).first { !names.contains(L("My template %d", $0)) }!
            document.looks.append(OwnLook(of: widget, name: L("My template %d", number)))
        }
    }

    /// Every widget gets the look of this one. What they show stays.
    func useLookForAll(_ widget: Widget) {
        let look = OwnLook(of: widget, name: "")
        Store.shared.change { document in
            document.widgets = document.widgets.map { $0.id == widget.id ? $0 : look.applied(to: $0) }
        }
    }
}

/// All templates, shown on the widget itself.
/// Everything that changes the look of a widget with one click, on one place.
struct LookPicker: View {
    let widget: Widget
    @ObservedObject var store: Store
    /// In the editor these buttons are always there, at the top.
    var savesSteps = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(L("Look"))
            Note(L("One click changes colours and background."))
            StylePicker(widget: widget, store: store, columns: 4)
            MagicButtons(title: L("Look"), match: { Editor.shared.match(widget.id) }, surprise: { Editor.shared.surprise(widget.id) })
            if savesSteps { StepButtons(widget: widget, isNarrow: true) }
            More("looks", L("More looks, and your own")) { TemplatePicker(widget: widget, store: store) }
        }
    }
}

/// A line that explains what is below it.
struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 12)).foregroundColor(.onWindow).fixedSize(horizontal: false, vertical: true) }
}

struct TemplatePicker: View {
    let widget: Widget
    @ObservedObject var store: Store
    @Environment(\.style) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(title: L("Templates")) {
                Button(L("Keep this look")) { Editor.shared.saveLook(of: widget) }.controlSize(.small).help(L("Keep this look as a template of your own"))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
                ForEach(store.document.looks) { look in
                    card(look.name, look.applied(to: widget)) { store.change { $0.looks.removeAll { $0.id == look.id } } }
                }
                ForEach(Template.all) { card($0.title, $0.look.applied(to: widget)) }
            }
            Button { Editor.shared.useLookForAll(widget) } label: { Label(L("This look for all widgets"), systemImage: "square.on.square") }.explained(L("Gives all your widgets this background and these colours"))
                .buttonStyle(.link).disabled(store.document.widgets.count < 2)
        }
    }

    private func card(_ title: String, _ look: Widget, remove: (() -> Void)? = nil) -> some View {
        Card(title: title, isSelected: look == widget, onRemove: remove, choose: { store.changeWidget(widget.id) { $0 = look } }) {
            GeometryReader { space in
                WidgetView(widget: look, theme: store.document.theme, k: min(space.size.width * 0.84 / look.width, space.size.height * 0.8 / look.height), stage: .picture)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(WallpaperPicture(screen: widget.screen, theme: store.document.theme, small: true))
        }
    }
}
