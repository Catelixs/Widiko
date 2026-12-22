import SwiftUI

/// A new look by chance, but only from combinations that go together. What the widget shows, and where, stays.
struct Surprise: Equatable {
    var theme = Theme()
    var style = WidgetStyle.glass
    /// Nil: the letters stay as they are.
    var font: String? = "rounded"
    /// Part of the shortest side. Nil: the shape stays.
    var radius: Double? = 0.15
    var corners = [true, true, true, true]
    var angle = 45.0
    var face = ClockFace.ticks
    var mark = TodayMark.circle
    var roundEnds = true
    var openRing = false
    var blocks = true
    /// A line around the widget in this colour.
    var border: Tint?
    /// Clock faces, meters and directions stay as they are.
    var keepsDetails = false

    /// Only fonts with clear digits, and only when this Mac has them.
    private static let fonts = ["rounded", "rounded", "system", "system", "serif", "mono"]
        + ["Avenir Next", "Futura", "Optima", "Helvetica Neue"].filter(Fonts.families.contains)

    private static let extra: [Theme] = [
        Theme(id: "custom", background: "#1D2433FF", text: "#F3F6FCFF", muted: "#A6B1C6FF", accent: "#FFC65CFF", accent2: "#6FD3E8FF"),
        Theme(id: "custom", background: "#2A2220FF", text: "#FBF3ECFF", muted: "#C5B0A2FF", accent: "#F0A26EFF", accent2: "#E9D8A6FF"),
        Theme(id: "custom", background: "#EEF3F0FF", text: "#1E2B26FF", muted: "#61746BFF", accent: "#2E8062FF", accent2: "#C06A35FF"),
        Theme(id: "custom", background: "#F2F0FAFF", text: "#282340FF", muted: "#706A8DFF", accent: "#6A53C9FF", accent2: "#C2497EFF"),
        Theme(id: "custom", background: "#12272AFF", text: "#ECF8F6FF", muted: "#97B7B5FF", accent: "#5FE0C5FF", accent2: "#FF9C8AFF"),
        Theme(id: "custom", background: "#201A35FF", text: "#F6F2FFFF", muted: "#B0A6CFFF", accent: "#C7A2FFFF", accent2: "#7FD8FFFF")
    ]
    static var themes: [Theme] { Theme.all + extra }

    static func random() -> Surprise {
        var new = Surprise()
        new.style = [.glass, .glass, .solid, .colour, .colour, .outline, .clear].randomElement()!
        // Without a background of its own, light text is the safe choice.
        new.theme = themes.filter { $0.isDark || ![.outline, .clear].contains(new.style) }.randomElement()!
        // The two accents can also change places.
        if Bool.random() { (new.theme.accent, new.theme.accent2, new.theme.id) = (new.theme.accent2, new.theme.accent, Theme.customID) }
        new.font = fonts.randomElement()!
        new.radius = [0.03, 0.08, 0.15, 0.15, 0.2, 0.28].randomElement()!
        new.corners = [[true, true, true, true], [true, true, true, true], [true, true, true, true], [true, false, true, false], [false, true, false, true]].randomElement()!
        new.angle = [0, 45, 90, 135].randomElement()!
        new.face = [.ticks, .numbers, .hours].randomElement()!
        new.mark = TodayMark.allCases.randomElement()!
        (new.roundEnds, new.openRing, new.blocks) = (Int.random(in: 0..<4) > 0, .random(), .random())
        return new
    }

    /// `alone`: this widget gets the colours itself, instead of following the colours of all widgets.
    func applied(to widget: Widget, alone: Bool = true) -> Widget {
        var new = style.applied(to: widget, theme)
        if alone, new.theme == nil { new.theme = theme }
        if let radius, new.backdrop.shape == .rounded || new.backdrop.shape == .cut {
            new.backdrop.shape = .rounded
            new.backdrop.cornerRadius = (min(new.width, new.height) * radius).rounded()
            new.backdrop.corners = radius < 0.1 ? [true, true, true, true] : corners
        }
        new.backdrop.angle = angle
        if let border, new.backdrop.shape != .none { (new.backdrop.border, new.backdrop.borderWidth) = (border, 1.5) }
        for index in new.elements.indices {
            var part = new.elements[index]
            if let font, part.kind.usesFont || part.kind == .analogClock { part.font = font }
            switch part.kind {
            case _ where keepsDetails && part.kind != .gradient: break
            case .analogClock: part.face = min(part.width, part.height) < 110 && face == .numbers ? .hours : face
            case .calendar: part.todayMark = mark
            case .stat:
                part.roundEnds = roundEnds
                if part.statStyle == .ring, !new.elements.contains(where: { $0.kind == .symbol }) { part.openRing = openRing }
                if part.statStyle == .bar { part.segments = blocks ? min(20, Int(part.width / 14)) : 0 }
            case .timer: part.roundEnds = roundEnds
            case .gradient where part.id == new.movingCover?.id: break
            case .gradient: (part.color, part.color2) = (Tint(hex: WidgetStyle.deep(theme.accent)), Tint(hex: WidgetStyle.companion(theme)))
            default: break
            }
            new.elements[index] = part
        }
        new.fitShape()
        return new
    }
}

extension Editor {
    /// One widget in a new look; undo brings the old one back.
    func surprise(_ id: UUID) {
        guard let widget = Store.shared.widget(id) else { return }
        for _ in 0..<20 {
            let new = Surprise.random().applied(to: widget)
            if new != widget { return Store.shared.changeWidget(id) { $0 = new } }
        }
    }

    /// All widgets in the same new look.
    func surpriseAll() {
        let look = Surprise.random()
        Store.shared.change { document in
            document.theme = look.theme
            document.followsWallpaper = false
            document.widgets = document.widgets.map { look.applied(to: $0, alone: false) }
        }
    }
}
