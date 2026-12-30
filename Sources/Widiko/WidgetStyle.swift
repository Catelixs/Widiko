import SwiftUI

/// Looks for a whole widget with one click. Every setting it touches can be changed by hand afterwards.
enum WidgetStyle: String, CaseIterable {
    case glass, solid, light, dark, colour, outline, clear

    var title: String {
        switch self {
        case .glass: return L("Glass")
        case .solid: return L("Solid")
        case .light: return L("Light")
        case .dark: return L("Dark")
        case .colour: return L("Colourful")
        case .outline: return L("Outline")
        case .clear: return L("Floating")
        }
    }

    func applied(to widget: Widget, _ theme: Theme) -> Widget {
        var new = widget
        // Shadows on the parts belong to a widget without a background.
        if widget.backdrop.shape == .none, self != .clear {
            new.backdrop.shape = .rounded
            for index in new.elements.indices { new.elements[index].shadow = false }
        }
        // Text in a fixed colour was made for the fixed background that disappears now.
        if widget.backdrop.fill.role == nil {
            for index in new.elements.indices where new.elements[index].color.role == nil { new.elements[index].color = Tint(.text) }
        }
        let standard = Backdrop()
        new.theme = nil
        new.backdrop.fill = standard.fill
        new.backdrop.gradient = false
        (new.backdrop.opacity, new.backdrop.glass, new.backdrop.shadow) = (standard.opacity, true, true)
        (new.backdrop.borderWidth, new.backdrop.border, new.backdrop.edge) = (0, standard.border, standard.edge)
        switch self {
        case .glass: break
        case .solid: (new.backdrop.opacity, new.backdrop.glass) = (1, false)
        case .light: new.theme = Self.lightTheme; new.backdrop.opacity = 0.9
        case .dark: new.theme = Self.darkTheme; new.backdrop.opacity = 0.88
        case .colour:
            new = recoloured(new, theme)
            (new.backdrop.opacity, new.backdrop.glass, new.backdrop.gradient, new.backdrop.angle) = (1, false, true, 45)
        case .outline:
            (new.backdrop.opacity, new.backdrop.glass, new.backdrop.shadow, new.backdrop.edge) = (0.25, false, false, 0)
            new.backdrop.borderWidth = 1.5
        case .clear:
            new.backdrop.shape = .none
            for index in new.elements.indices { new.elements[index].shadow = true }
        }
        if new.backdrop.shape != widget.backdrop.shape { new.fitShape() }
        return widget.movingCover == nil ? new : coloured(new, theme)
    }

    /// Moving colours that fill the widget are its background, so they get the style.
    private func coloured(_ widget: Widget, _ theme: Theme) -> Widget {
        var new = widget
        let a = NSColor(hex: Self.deep(theme.accent)), b = NSColor(hex: Self.companion(theme))
        var (first, second, opacity) = (a, b, 1.0)
        switch self {
        case .glass: opacity = 0.7
        case .solid: second = a.blended(withFraction: 0.45, of: .black) ?? a
        case .light: (first, second) = (a.blended(withFraction: 0.72, of: .white) ?? a, b.blended(withFraction: 0.72, of: .white) ?? b)
        case .dark: (first, second) = (a.blended(withFraction: 0.62, of: .black) ?? a, b.blended(withFraction: 0.62, of: .black) ?? b)
        case .colour, .clear: break
        case .outline: opacity = 0.45
        }
        // White letters on deep colours, dark ones on light colours.
        new.theme = self == .light ? Self.lightTheme : self == .dark ? Self.darkTheme : Self.vivid(theme)
        // The paper would only make the colours dull.
        (new.backdrop.opacity, new.backdrop.gradient) = (0, false)
        for index in new.elements.indices {
            if new.elements[index].id == widget.movingCover?.id { (new.elements[index].color, new.elements[index].color2, new.elements[index].opacity) = (Tint(hex: first.hex), Tint(hex: second.hex), opacity) }
            else if new.elements[index].color.role == nil { new.elements[index].color = Tint(.text) }
        }
        return new
    }

    /// The colourful style in another theme.
    func recoloured(_ widget: Widget, _ theme: Theme) -> Widget {
        var new = widget
        (new.theme, new.backdrop.fill2) = (Self.vivid(theme), Tint(hex: Self.companion(theme)))
        if let cover = widget.movingCover, let index = new.elements.firstIndex(where: { $0.id == cover.id }) { (new.elements[index].color, new.elements[index].color2) = (Tint(hex: Self.deep(theme.accent)), new.backdrop.fill2) }
        return new
    }

    private static let lightTheme = Theme(id: "light", background: "#FFFFFFFF", text: "#1C1D22FF", muted: "#6B6F7BFF", accent: "#2F6FEDFF", accent2: "#E8663DFF")
    private static let darkTheme = Theme(id: "dark", background: "#17181CFF", text: "#F6F7F9FF", muted: "#A2A6B0FF", accent: "#6FB1FFFF", accent2: "#FFA47EFF")

    /// Dark enough for white text on it.
    static func deep(_ hex: String) -> String {
        var colour = NSColor(hex: hex)
        if colour.saturationComponent < 0.08 { return "#34363CFF" }
        // Dark yellow looks like mud; next to it are warm orange and fresh green.
        let hue = colour.hueComponent
        if (0.075..<0.24).contains(hue) { colour = NSColor(colorSpace: .sRGB, hue: hue < 0.17 ? 0.06 : 0.36, saturation: max(0.6, colour.saturationComponent), brightness: colour.brightnessComponent, alpha: 1) }
        for _ in 0..<12 where contrastWithWhite(colour) < 4.5 {
            colour = NSColor(colorSpace: .sRGB, hue: colour.hueComponent, saturation: min(1, colour.saturationComponent + 0.06),
                             brightness: colour.brightnessComponent * 0.9, alpha: 1)
        }
        return colour.hex
    }

    /// The second colour of a gradient. Opposite colours turn muddy in between, so those get a neighbour of the first one.
    static func companion(_ theme: Theme) -> String {
        guard let a = NSColor(hex: deep(theme.accent)).usingColorSpace(.sRGB), let b = NSColor(hex: deep(theme.accent2)).usingColorSpace(.sRGB) else { return deep(theme.accent2) }
        let apart = abs(a.hueComponent - b.hueComponent), distance = min(apart, 1 - apart)
        if NSColor(hex: theme.accent).saturationComponent < 0.08 { return "#5A5D66FF" }
        if distance < 0.2, NSColor(hex: theme.accent2).saturationComponent >= 0.08, deep(theme.accent2) != deep(theme.accent) { return deep(theme.accent2) }
        // Warm colours go towards pink, the others towards the next colour of the rainbow.
        let hue = a.hueComponent + (a.hueComponent < 0.24 ? 0.93 : 0.11)
        return deep(NSColor(hue: hue.truncatingRemainder(dividingBy: 1), saturation: max(0.5, a.saturationComponent), brightness: a.brightnessComponent * 0.85, alpha: 1).hex)
    }

    static func contrastWithWhite(_ colour: NSColor) -> Double {
        let c = colour.usingColorSpace(.sRGB) ?? .black
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 1.05 / (0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent) + 0.05)
    }

    static func vivid(_ theme: Theme) -> Theme {
        Theme(id: "vivid", background: deep(theme.accent), text: "#FFFFFFFF", muted: "#FFFFFFD0", accent: "#FFFFFFFF", accent2: "#FFE9B8FF")
    }
}

/// The styles as small examples, drawn exactly like the widget itself.
struct StylePicker: View {
    let widget: Widget
    @ObservedObject var store: Store
    var columns = 4
    /// For all of these, instead of only this widget.
    var ids: Set<UUID>?
    @Environment(\.style) private var style

    /// Made once: with new parts every time, all these pictures would be built again at every step of a drag.
    private static let plain: Widget = {
        var small = Widget(name: "")
        (small.width, small.height) = (52, 30)
        small.backdrop.cornerRadius = 9
        small.elements = [
            Presets.element(.text, 5, 4, 26, 22) { $0.text = "Aa"; $0.fontSize = 14; $0.weight = 6 },
            Presets.element(.shape, 34, 10, 10, 10) { $0.ellipse = true; $0.color = Tint(.accent) }
        ]
        return small
    }()

    static func example(_ choice: WidgetStyle, _ theme: Theme) -> Widget { choice.applied(to: plain, theme) }

    var body: some View {
        let theme = store.document.theme, now = widget.seen(theme)
        let same = Set(WidgetStyle.allCases.filter { let new = $0.applied(to: widget, theme); return new != widget && new.seen(theme) == now })
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(WidgetStyle.allCases, id: \.self) { choice in
                let wanted = choice.applied(to: widget, theme), on = wanted == widget
                Button { store.changeWidgets(ids ?? [widget.id]) { $0 = choice.applied(to: $0, theme) } } label: {
                    VStack(spacing: 3) {
                        WidgetView(widget: Self.example(choice, theme), theme: theme, k: 1, stage: .picture)
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(WallpaperPicture(screen: widget.screen, theme: theme, small: true))
                            .clipShape(style.shape(0.6))
                            .overlay(style.shape(0.6).strokeBorder(on ? style.accentColor : Color.primary.opacity(0.12), lineWidth: on ? 2.5 : 1))
                        Text(choice.title).font(.system(size: 11, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(choice.title).accessibilityAddTraits(on ? .isSelected : [])
                .disabled(same.contains(choice)).opacity(same.contains(choice) ? 0.6 : 1)
            }
        }
        if !same.isEmpty { Reason(widget.cover(theme).map { L("Grey styles look the same here, because “%@” fills the whole widget.", $0.label) } ?? L("Grey styles look the same here.")) }
    }
}

/// Settings most people never need: out of the way, but one click away.
struct More<Content: View>: View {
    let key: String
    /// What is in it, so nobody has to open it to know.
    let title: String
    @ObservedObject private var editor = Editor.shared
    @Environment(\.settingSpot) private var spot
    private let content: () -> Content

    init(_ key: String, _ title: String, @ViewBuilder content: @escaping () -> Content) {
        (self.key, self.title) = (key, title)
        self.content = content
    }

    var body: some View {
        let isOpen = editor.opened.contains(key)
        Button { if isOpen { editor.opened.remove(key) } else { editor.opened.insert(key) } } label: {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(isOpen ? 90 : 0))
                Text(title).font(.system(size: 12)).modifier(Findable(title: title))
                Spacer()
            }
            .foregroundColor(.secondary).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityValue(isOpen ? L("Open") : L("Closed"))
        if isOpen || spot.notes != nil { content().environment(\.settingSpot.more, key).environment(\.settingSpot.moreTitle, title) }
    }
}

/// Stands in for a photo of your own in the list of widgets. Drawn here, so it is nobody else's.
struct SampleLandscape: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func fill(_ path: Path, _ top: String, _ bottom: String) {
                context.fill(path, with: .linearGradient(Gradient(colors: [Color(hex: top), Color(hex: bottom)]), startPoint: CGPoint(x: 0, y: path.boundingRect.minY), endPoint: CGPoint(x: 0, y: path.boundingRect.maxY)))
            }
            fill(Path(CGRect(origin: .zero, size: size)), "#3E5C9A", "#FFC49B")
            let sun = min(w, h) * 0.17
            context.fill(Path(ellipseIn: CGRect(x: w * 0.66 - sun, y: h * 0.42 - sun, width: sun * 2, height: sun * 2)), with: .color(Color(hex: "#FFF0CF")))
            func hills(_ points: [(Double, Double)], _ top: String, _ bottom: String) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h))
                path.addLine(to: CGPoint(x: 0, y: h * points[0].1))
                for (a, b) in zip(points, points.dropFirst()) {
                    let middle = w * (a.0 + b.0) / 2
                    path.addCurve(to: CGPoint(x: w * b.0, y: h * b.1), control1: CGPoint(x: middle, y: h * a.1), control2: CGPoint(x: middle, y: h * b.1))
                }
                path.addLine(to: CGPoint(x: w, y: h))
                fill(path, top, bottom)
            }
            hills([(0, 0.62), (0.22, 0.44), (0.45, 0.62), (0.75, 0.5), (1, 0.64)], "#8A7FB0", "#B7889F")
            hills([(0, 0.7), (0.3, 0.62), (0.62, 0.76), (1, 0.6)], "#4F5F8F", "#6B6A94")
            hills([(0, 0.88), (0.35, 0.78), (0.7, 0.88), (1, 0.76)], "#22304F", "#17213A")
        }
    }
}
