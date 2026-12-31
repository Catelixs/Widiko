import AppKit
import SwiftUI

/// What the wallpaper looks like, measured on this Mac: its colours, and how light and restless every place is.
struct WallpaperScene {
    static let wide = 64
    let high: Int
    /// For every moment that was looked at: one for a photo, several for a video.
    private(set) var moments: [[Double]] = []
    private var rough: [Double] = []
    /// How much a place changes during the video.
    private var motion: [Double] = []
    /// Hues, the strongest first. Empty for a grey wallpaper.
    private(set) var hues: [Double] = []

    /// `aspect`: of the screen, because the wallpaper fills it and loses its edges.
    init?(_ images: [CGImage], aspect: Double) {
        high = Self.rows(aspect)
        let pictures = images.compactMap { Self.colours($0, high) }, count = Double(pictures.count)
        guard let first = pictures.first else { return nil }
        // 0 black, 1 white, by what the eye sees.
        moments = pictures.map { $0.map { 1.05 / WidgetStyle.contrastWithWhite($0) - 0.05 } }
        rough = [Double](repeating: 0, count: first.count)
        motion = rough
        for light in moments {
            for i in light.indices {
                let right = i % Self.wide < Self.wide - 1 ? light[i + 1] : light[i], up = i + Self.wide < light.count ? light[i + Self.wide] : light[i]
                rough[i] += max(abs(light[i] - right), abs(light[i] - up)) / count
            }
        }
        for i in first.indices {
            // By eye again: the difference between dark shades counts as well.
            let values = moments.map { max(0, $0[i]).squareRoot() }, mean = values.reduce(0, +) / count
            motion[i] = values.reduce(0) { $0 + abs($1 - mean) } / count
        }
        hues = Self.hues(pictures.flatMap { $0 })
    }

    static func rows(_ aspect: Double) -> Int { max(8, Int(Double(wide) / max(0.3, aspect))) }

    /// The picture as it fills the screen, in a few large dots. Row 0 is the lowest, as on the screen.
    static func colours(_ image: CGImage, _ high: Int) -> [NSColor]? {
        guard let context = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        let scale = max(Double(wide) / Double(image.width), Double(high) / Double(image.height)), size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
        context.draw(image, in: CGRect(x: (Double(wide) - size.width) / 2, y: (Double(high) - size.height) / 2, width: size.width, height: size.height))
        guard let data = context.data?.bindMemory(to: UInt8.self, capacity: wide * high * 4) else { return nil }
        // The first row in memory is the highest.
        return (0..<wide * high).map { index -> NSColor in
            let i = ((high - 1 - index / wide) * wide + index % wide) * 4
            return NSColor(srgbRed: Double(data[i]) / 255, green: Double(data[i + 1]) / 255, blue: Double(data[i + 2]) / 255, alpha: 1)
        }
    }

    private static func hues(_ colours: [NSColor]) -> [Double] {
        var weights = [Double](repeating: 0, count: 12), turns = [(x: Double, y: Double)](repeating: (0, 0), count: 12)
        for colour in colours {
            let spread = colour.saturationComponent * colour.brightnessComponent
            guard spread > 0.12 else { continue }
            let hue = colour.hueComponent, group = min(11, Int(hue * 12)), weight = spread * spread
            weights[group] += weight
            turns[group].x += cos(hue * 2 * .pi) * weight
            turns[group].y += sin(hue * 2 * .pi) * weight
        }
        return weights.indices.filter { weights[$0] > Double(colours.count) * 0.002 }.sorted { weights[$0] > weights[$1] }.map {
            let turn = atan2(turns[$0].y, turns[$0].x) / (2 * .pi)
            return turn < 0 ? turn + 1 : turn
        }
    }

    /// The light in a part of the screen (0...1, from the lower left corner), from dark to light.
    func light(in area: CGRect) -> [Double] {
        let all = cells(area)
        return moments.flatMap { light in all.map { light[$0] } }.sorted()
    }

    /// From the darkest to the lightest it gets there at any moment, without a few odd dots.
    func extremes(in area: CGRect) -> ClosedRange<Double> {
        let all = cells(area), sorted = moments.map { light in all.map { light[$0] }.sorted() }
        let low = sorted.map { $0[$0.count / 20] }.min() ?? 0, high = sorted.map { $0[$0.count - 1 - $0.count / 20] }.max() ?? 1
        return low...max(low, high)
    }

    func cells(_ area: CGRect) -> [Int] {
        func span(_ low: Double, _ high: Double, _ count: Int) -> Range<Int> {
            let first = min(max(0, Int(low * Double(count))), count - 1)
            return first..<min(max(first + 1, Int((high * Double(count)).rounded(.up))), count)
        }
        return span(area.minY, area.maxY, high).flatMap { y in span(area.minX, area.maxX, Self.wide).map { y * Self.wide + $0 } }
    }

    func isDark(in area: CGRect) -> Bool { let all = light(in: area); return all[all.count / 2] < 0.22 }

    /// Calm enough for letters without a background: how well they can be read at nearly the worst spot.
    func contrast(of hex: String, in area: CGRect) -> Double {
        let own = 1.05 / WidgetStyle.contrastWithWhite(NSColor(hex: hex))
        let places = cells(area)
        // In a video: at its worst moment.
        return moments.map { light in
            let all = places.map { max(own, light[$0] + 0.05) / min(own, light[$0] + 0.05) }.sorted()
            return all[all.count / 8]
        }.min() ?? 1
    }

    func roughness(in area: CGRect) -> Double { let all = cells(area); return all.reduce(0) { $0 + rough[$1] } / Double(all.count) }
    func motion(in area: CGRect) -> Double { let all = cells(area); return all.reduce(0) { $0 + motion[$1] } / Double(all.count) }
    func isCalm(in area: CGRect) -> Bool { roughness(in: area) < 0.045 && motion(in: area) < 0.07 }

    /// Colours for widgets made from the wallpaper; always readable. `turn`: start with another hue.
    func theme(dark: Bool, turn: Int = 0) -> Theme {
        let grey = hues.isEmpty, main = grey ? 0.6 : hues[turn % hues.count]
        let second = hues.first { min(abs($0 - main), 1 - abs($0 - main)) > 0.09 } ?? (main + 0.1).truncatingRemainder(dividingBy: 1)
        func colour(_ hue: Double, _ saturation: Double, _ brightness: Double) -> NSColor {
            NSColor(colorSpace: .sRGB, hue: hue, saturation: grey ? saturation * 0.15 : saturation, brightness: brightness, alpha: 1)
        }
        let paper = dark ? colour(main, 0.42, 0.14) : colour(main, 0.05, 0.98)
        /// A bit lighter or darker until it can be read on the background.
        func accent(_ hue: Double) -> String {
            var (saturation, brightness) = dark ? (0.55, 1.0) : (0.75, 0.75)
            while Widget.contrast(colour(hue, saturation, brightness), paper) < 4.6, saturation > 0.05, brightness > 0.1 {
                if dark { saturation -= 0.05 } else { brightness -= 0.04 }
            }
            return colour(hue, saturation, brightness).hex
        }
        return Theme(id: Theme.matchID, background: paper.hex, text: (dark ? colour(main, 0.04, 0.98) : colour(main, 0.5, 0.16)).hex,
                     muted: (dark ? colour(main, 0.15, 0.76) : colour(main, 0.3, 0.42)).hex, accent: accent(main), accent2: accent(second))
    }

    /// Looks that suit the place of this widget, the best first. Its shape and letters stay.
    func ideas(for widget: Widget, at area: CGRect) -> [Surprise] {
        func look(_ style: WidgetStyle, _ theme: Theme) -> Surprise {
            var new = Surprise()
            (new.style, new.theme, new.font, new.radius, new.keepsDetails) = (style, theme, nil, nil, true)
            return new
        }
        let dark = isDark(in: area), theme = theme(dark: dark), other = self.theme(dark: dark, turn: 1)
        var all = [look(.glass, theme), look(.colour, theme), look(.solid, other), look(.glass, self.theme(dark: !dark)), look(.colour, other)]
        // Letters straight on the wallpaper: only where they can really be read.
        if isCalm(in: area), [theme.text, theme.accent].allSatisfy({ contrast(of: $0, in: area) > 3 }) {
            all.insert(look(.clear, theme), at: 2)
        }
        return all
    }
}

extension Desktop {
    /// Where a widget is, as a part of its screen.
    static func area(of widget: Widget) -> CGRect {
        let screen = NSScreen.with(key: widget.screen)?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900), frame = frame(of: widget)
        return CGRect(x: (frame.minX - screen.minX) / screen.width, y: (frame.minY - screen.minY) / screen.height, width: frame.width / screen.width, height: frame.height / screen.height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }
}

extension Document {
    /// All widgets in this theme. `everything`: also those with colours of their own.
    func matched(_ theme: Theme, everything: Bool, _ scene: (Widget) -> WallpaperScene?) -> Document {
        var new = self
        new.theme = theme
        for index in new.widgets.indices {
            var widget = new.widgets[index]
            // A sticky note stays yellow.
            guard widget.backdrop.fill.role != nil else { continue }
            if widget.theme?.id == Theme.vividID || everything && widget.movingCover != nil {
                widget = WidgetStyle.colour.recoloured(widget, theme)
            } else if everything || widget.theme?.id == Theme.matchID {
                widget.theme = nil
            }
            // Without a background, the letters follow the place where the widget is.
            if widget.theme == nil, widget.backdrop.shape == .none || widget.backdrop.opacity < 0.4, widget.backdrop.image.isEmpty, let scene = scene(widget) {
                let own = scene.theme(dark: scene.isDark(in: Desktop.area(of: widget)))
                if own.isDark != theme.isDark { widget.theme = own }
            }
            new.widgets[index] = widget
        }
        return new
    }
}

extension Editor {
    func ideas(for widget: Widget) -> [Surprise] {
        Wallpaper.shared.scene(for: widget.screen)?.ideas(for: widget, at: Desktop.area(of: widget)) ?? []
    }

    /// The best look for the place of this widget; every next click shows another one.
    func match(_ id: UUID) {
        guard let widget = Store.shared.widget(id) else { return }
        let looks = ideas(for: widget).map { $0.applied(to: widget) }
        guard !looks.isEmpty else { return NSSound.beep() }
        let now = looks.lastIndex(of: widget)
        for step in 1...looks.count {
            let new = looks[((now ?? -1) + step) % looks.count]
            if new != widget { return Store.shared.changeWidget(id) { $0 = new } }
        }
    }

    /// Themes for all widgets together, the best first.
    private func themes() -> [Theme] {
        guard let scene = Wallpaper.shared.scene(for: screen?.key ?? "") else { return [] }
        let shown = Desktop.present(Store.shared.document.widgets).map { Desktop.area(of: $0) }
        let dark = shown.isEmpty ? scene.isDark(in: CGRect(x: 0, y: 0, width: 1, height: 1)) : shown.filter(scene.isDark).count * 2 >= shown.count
        var all = [scene.theme(dark: dark), scene.theme(dark: !dark)]
        if scene.hues.count > 1 { all.append(scene.theme(dark: dark, turn: 1)) }
        return all
    }

    func matchAll() {
        let all = themes()
        guard !all.isEmpty else { return NSSound.beep() }
        let theme = all[((all.firstIndex(of: Store.shared.document.theme) ?? -1) + 1) % all.count]
        Store.shared.change { $0 = $0.matched(theme, everything: true) { Wallpaper.shared.scene(for: $0.screen) } }
    }

    /// The wallpaper changed: the colours follow, when that is wanted. Not something to undo.
    func followWallpaper() {
        guard Store.shared.document.followsWallpaper, case let all = themes(), let theme = all.first, !all.contains(Store.shared.document.theme) else { return }
        Store.shared.adapt { $0 = $0.matched(theme, everything: false) { Wallpaper.shared.scene(for: $0.screen) } }
    }
}

/// Two ways to a finished look with one click.
struct MagicButtons: View {
    let title: String
    let match: () -> Void
    let surprise: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) { HStack(spacing: 8) { both }; VStack(spacing: 8) { both } }
            .lineLimit(1).font(.system(size: 12)).accessibilityElement(children: .contain).accessibilityLabel(title)
    }

    @ViewBuilder private var both: some View {
            Button(action: match) { Label(L("Match wallpaper"), systemImage: "sparkle.magnifyingglass").fixedSize().frame(maxWidth: .infinity) }
                .help(L("Colours that suit your wallpaper. Click again for another idea."))
            Button(action: surprise) { Label(L("Surprise me"), systemImage: "wand.and.stars").fixedSize().frame(maxWidth: .infinity) }
                .help(L("A new look by chance"))
    }
}
