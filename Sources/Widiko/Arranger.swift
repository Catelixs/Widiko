import AppKit
import SwiftUI
import Vision

/// What someone wants to use the Mac for. That decides which widgets come together.
enum Goal: String, CaseIterable {
    case productive, study, calm, glance, system, minimal
    /// Better places for the widgets that are there already.
    case own

    static let allCases: [Goal] = [.productive, .study, .calm, .glance, .system, .minimal]

    var title: String {
        switch self {
        case .productive: return L("Get things done")
        case .study: return L("Study")
        case .calm: return L("Relax")
        case .glance: return L("My day")
        case .system: return L("My Mac")
        case .minimal: return L("Minimal")
        case .own: return L("My own widgets")
        }
    }

    var icon: String {
        switch self {
        case .productive: return "checkmark.circle"
        case .study: return "book"
        case .calm: return "leaf"
        case .glance: return "sun.max"
        case .system: return "gauge.medium"
        case .minimal: return "circle"
        case .own: return "square.grid.2x2"
        }
    }

    /// Ready-made widgets, small ones always in pairs so everything ends in straight lines. Nothing here asks for permission.
    func widgets(_ amount: Int) -> [String] {
        let all: [[String]]
        switch self {
        case .productive: all = [["Focus timer", "Month calendar"], ["Habits"], ["Note", "Day", "Day so far"]]
        case .study: all = [["Focus timer", "Note"], ["Day and month"], ["Habits", "Day so far"]]
        case .calm: all = [["Saying of the day"], ["Moon", "Sunrise and sunset"], ["Moving colours", "Weather in the coming days"]]
        case .glance: all = [["Weather now", "Month calendar"], ["Weather in the coming days"], ["World clock", "Day so far"]]
        case .system: all = [["System"], [SystemStats.battery() == nil ? "Year so far" : "Battery"], ["Internet speed", "Month calendar"]]
        case .minimal: all = [["Date with week number"], ["Moon", "Month calendar"], ["Saying of the day"]]
        case .own: all = []
        }
        return Array(all.prefix(amount + 1).joined())
    }
}

/// Where something in the wallpaper asks for attention: a face, a person, an animal, or whatever the eye goes to first.
/// Found on this Mac by macOS itself.
struct WallpaperFocus {
    /// From 0 to 1, the same places as in `WallpaperScene`.
    private(set) var heat: [Double]

    init(heat: [Double]) { self.heat = heat }

    init(_ images: [CGImage], aspect: Double) {
        let high = WallpaperScene.rows(aspect)
        heat = [Double](repeating: 0, count: WallpaperScene.wide * high)
        for image in images {
            autoreleasepool {
                let area = CIImage(cgImage: image).extent, attention = VNGenerateAttentionBasedSaliencyImageRequest(), faces = VNDetectFaceRectanglesRequest(), people = VNDetectHumanRectanglesRequest(), animals = VNRecognizeAnimalsRequest()
                people.upperBodyOnly = false
                try? VNImageRequestHandler(cgImage: image).perform([attention, faces, people, animals])
                func add(_ picture: CIImage, _ strength: Double) {
                    let black = CIImage(color: .black).cropped(to: area)
                    guard let map = WallpaperSky.context.createCGImage(picture.composited(over: black), from: area), let dots = WallpaperScene.colours(map, high) else { return }
                    for index in heat.indices { heat[index] = max(heat[index], dots[index].redComponent * strength) }
                }
                if let buffer = attention.results?.first?.pixelBuffer {
                    let map = CIImage(cvPixelBuffer: buffer)
                    // One channel; it has to be grey to look the same everywhere.
                    add(map.applyingFilter("CIColorMatrix", parameters: ["inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0)])
                        .transformed(by: CGAffineTransform(scaleX: area.width / map.extent.width, y: area.height / map.extent.height)), 0.7)
                }
                func box(_ found: CGRect, _ grow: Double, _ strength: Double) {
                    let place = CGRect(x: found.minX * area.width, y: found.minY * area.height, width: found.width * area.width, height: found.height * area.height)
                    add(CIImage(color: .white).cropped(to: place.insetBy(dx: -place.width * grow, dy: -place.height * grow).intersection(area)), strength)
                }
                faces.results?.forEach { box($0.boundingBox, 0.25, 1) }
                people.results?.forEach { box($0.boundingBox, 0, 0.85) }
                animals.results?.forEach { box($0.boundingBox, 0, 0.85) }
                // Also a drawn figure, that is not known as a person.
                if let figure = WallpaperSky.figure(image) {
                    add(figure.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0, y: 0, z: 0, w: 1), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 1), "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 1)]), 0.9)
                }
            }
        }
    }

    /// How much of what matters would be hidden there.
    func cost(_ cells: [Int]) -> Double {
        let all = cells.map { heat[$0] }
        return all.reduce(0, +) / Double(max(1, all.count)) * 0.6 + (all.max() ?? 0) * 0.4
    }
}

/// A complete desktop: widgets with a place and a look.
struct Idea: Identifiable {
    let id = UUID()
    let title: String
    /// For all widgets, also those that are added later.
    let theme: Theme
    var widgets: [Widget]
}

/// Puts widgets together like a designer would: in blocks with straight lines and equal gaps, on the calmest place of the wallpaper,
/// clear of what matters in it and of Velieko's clock, and in colours that can be read there at every moment of a video.
struct Arranger {
    let key: String
    /// The whole screen and the part without the menu bar and the Dock.
    let frame: CGRect, visible: CGRect
    /// Velieko's clock and date.
    let clock: [CGRect]
    /// Widgets that stay.
    let taken: [CGRect]
    /// One of those is a clock.
    var hasClock = false
    /// The ready-made widgets that are there already; a second one is of no use.
    var present: Set<String> = []
    let scene: WallpaperScene?, focus: WallpaperFocus?
    /// Only these get a new place; their design stays as it is.
    var own: [Widget] = []

    private var addsClock: Bool { clock.isEmpty && !hasClock && own.isEmpty }
    private static let gap = 16.0, margin = 36.0
    private typealias Piece = (widget: Widget, frame: CGRect)
    private struct Layout { let title: String; let pieces: [Piece]; let cost: Double }

    func ideas(_ goal: Goal, _ amount: Int) -> [Idea] {
        let usual = own.isEmpty ? min(max(visible.height / 900, 0.8), 1.5) : 1
        var layouts: [Layout] = []
        // Smaller only when it does not fit, and one group less when even that is not enough.
        for (amount, size) in [(amount, 1), (amount, 0.85), (amount, 0.72), (amount - 1, 0.85), (amount - 1, 0.72), (0, 0.72)] where amount >= 0 && layouts.count < 2 {
            for layout in self.layouts(goal, amount, ((usual * size) * 20).rounded() / 20) where !layouts.contains(where: { $0.title == layout.title }) { layouts.append(layout) }
        }
        layouts.sort { $0.cost < $1.cost }
        // What is clearly worse than the best place is not worth showing.
        if let best = layouts.first { layouts = layouts.filter { $0.cost < best.cost + 0.35 } }
        // One idea for every kind of layout: the colours are not ours to change here.
        if !own.isEmpty { return layouts.map { Idea(title: $0.title, theme: Theme(), widgets: placed($0.pieces)) } }
        var all: [Idea] = []
        for round in 0..<4 {
            for (index, layout) in layouts.enumerated() {
                let looks = self.looks(for: layout.pieces), look = looks[(index + round) % looks.count]
                guard round < looks.count else { continue }
                all.append(Idea(title: layout.title, theme: look.theme, widgets: dressed(layout.pieces, look.look)))
            }
        }
        return all
    }

    // MARK: Places

    private func part(_ rect: CGRect) -> CGRect {
        CGRect(x: (rect.minX - frame.minX) / frame.width, y: (rect.minY - frame.minY) / frame.height, width: rect.width / frame.width, height: rect.height / frame.height)
    }

    private func sized(_ name: String, _ scale: Double, height: Double? = nil, width: Double? = nil) -> Widget {
        var widget = Presets.widget(name).copied()
        widget.screen = key
        widget.scale = scale * (width.map { $0 / widget.width } ?? height.map { $0 / widget.height } ?? 1)
        return widget
    }

    /// The widgets of a goal in rows of the same width: one wide one, or two small ones.
    private func rows(_ goal: Goal, _ amount: Int, _ scale: Double) -> [[Widget]] {
        var rows: [[Widget]] = [], half: [Widget] = []
        if !own.isEmpty {
            // What is about as high goes next to each other, the largest first.
            let all = own.map { old in var new = old; new.screen = key; new.scale = max(Widget.scales.lowerBound, old.scale * scale); return new }
            func size(_ widget: Widget) -> CGSize { CGSize(width: widget.width * widget.scale, height: widget.height * widget.scale) }
            let widest = max(356 * scale, all.map { size($0).width }.max() ?? 0)
            for widget in all.sorted(by: { ($0.elements.contains { $0.kind == .time } ? 1 : 0, size($0).height, size($0).width) > ($1.elements.contains { $0.kind == .time } ? 1 : 0, size($1).height, size($1).width) }) {
                if let last = rows.indices.last, abs(size(rows[last][0]).height - size(widget).height) < 2, rows[last].reduce(0, { $0 + size($1).width + Self.gap * scale }) + size(widget).width <= widest + 1 { rows[last].append(widget) } else { rows.append([widget]) }
            }
            return rows
        }
        let names = goal.widgets(amount), new = names.filter { !present.contains($0) }
        for name in new.isEmpty ? names : new {
            // With a clock of our own, the date is already there.
            if addsClock, name == "Date with week number" { continue }
            let widget = name == "Note" ? sized(name, scale, height: 170) : sized(name, scale)
            if widget.width > 300 { rows.append([widget]) } else {
                half.append(widget)
                if half.count == 2 { rows.append(half); half = [] }
            }
        }
        if !half.isEmpty { rows.append(half) }
        return rows
    }

    /// Below each other, from the top; the corner is at the lower left.
    private func stack(_ rows: [[Widget]], _ scale: Double) -> [Piece] {
        let gap = Self.gap * scale, high = rows.map { row in row.map { $0.height * $0.scale }.max() ?? 0 }, height = high.reduce(-gap) { $0 + $1 + gap }
        var top = height, pieces: [Piece] = []
        for (index, row) in rows.enumerated() {
            var x = 0.0
            for widget in row {
                let size = CGSize(width: widget.width * widget.scale, height: widget.height * widget.scale)
                pieces.append((widget, CGRect(x: x, y: top - size.height, width: size.width, height: size.height)))
                x += size.width + gap
            }
            top -= high[index] + gap
        }
        return pieces
    }

    /// Next to each other. The flat ones do not fit in such a row.
    private func line(_ rows: [[Widget]], _ scale: Double) -> [Piece] {
        let all = rows.flatMap { $0 }, tall = own.isEmpty ? all.filter { $0.height * $0.scale > 100 * scale } : all
        var x = 0.0
        return (tall.isEmpty ? all : tall).map { widget in
            let size = CGSize(width: widget.width * widget.scale, height: widget.height * widget.scale)
            defer { x += size.width + Self.gap * scale }
            return (widget, CGRect(origin: CGPoint(x: x, y: 0), size: size))
        }
    }

    private static func bounds(_ pieces: [Piece]) -> CGRect { pieces.reduce(CGRect.null) { $0.union($1.frame) } }
    private static func moved(_ pieces: [Piece], _ x: Double, _ y: Double) -> [Piece] { pieces.map { ($0.widget, $0.frame.offsetBy(dx: x, dy: y)) } }

    /// The best places for these widgets, at most one for every kind of layout.
    private func layouts(_ goal: Goal, _ amount: Int, _ scale: Double) -> [Layout] {
        let rows = rows(goal, amount, scale), area = visible.insetBy(dx: Self.margin * scale, dy: Self.margin * scale), wide = 356 * scale
        let axis = clock.isEmpty ? frame.midX : clock.reduce(CGRect.null) { $0.union($1) }.midX
        let hero = addsClock ? sized("Clock with date", scale, width: wide / scale) : nil
        var best: [String: Layout] = [:]

        /// Every height on this place, in steps, and always exactly at the top and the bottom.
        func heights(_ height: Double) -> [Double] {
            let room = area.height - height
            return room < 0 ? [] : (0...12).map { area.minY + room * Double($0) / 12 }
        }
        func offer(_ title: String, _ pieces: [Piece], bonus: Double = 0) {
            guard !pieces.isEmpty, let cost = cost(pieces) else { return }
            if cost - bonus < best[title]?.cost ?? .infinity { best[title] = Layout(title: title, pieces: pieces, cost: cost - bonus) }
        }

        let column = stack((hero.map { [[$0]] } ?? []) + rows, scale), box = Self.bounds(column)
        if !column.isEmpty {
            for y in heights(box.height) {
                offer(L("On the left"), Self.moved(column, area.minX, y))
                offer(L("On the right"), Self.moved(column, area.maxX - box.width, y), bonus: -0.02)
            }
        }
        // Around the middle: a row, with a clock above it when Velieko does not show one.
        var row = line(rows, scale)
        if let hero = addsClock ? sized("Clock with date", scale * 1.15) : nil {
            let width = row.isEmpty ? 0 : Self.bounds(row).width, height = row.isEmpty ? 0 : Self.bounds(row).height + 1.5 * Self.gap * scale, size = CGSize(width: hero.width * hero.scale, height: hero.height * hero.scale)
            row.append((hero, CGRect(x: (width - size.width) / 2, y: height, width: size.width, height: size.height)))
        }
        let long = Self.bounds(row)
        if !row.isEmpty, long.width <= area.width {
            let x = min(max(axis - long.width / 2, area.minX), area.maxX - long.width) - long.minX
            let under = clock.map(\.minY).min().map { $0 - 28 * scale - long.height }
            if let under, under >= area.minY { offer(L("Below your clock"), Self.moved(row, x, under), bonus: 0.1) }
            for y in heights(long.height) {
                let middle = (y + long.height / 2 - visible.minY) / visible.height
                offer(middle < 0.36 ? L("Along the bottom") : middle > 0.68 ? L("Along the top") : L("In the middle"), Self.moved(row, x, y), bonus: middle > 0.36 && middle < 0.68 ? -0.08 : 0)
            }
        }
        // Half on each side, both starting at the same height.
        let everything = (hero.map { [[$0]] } ?? []) + rows
        if everything.count > 1 {
            let half = (everything.count + 1) / 2, left = stack(Array(everything.prefix(half)), scale), right = stack(Array(everything.suffix(everything.count - half)), scale)
            let height = Self.bounds(left).height, other = Self.bounds(right), top = max(height, other.height)
            // One small thing alone on a side looks forgotten.
            let fits = Self.bounds(left).width + other.width + 4 * Self.gap * scale <= area.width
            for y in heights(top) where fits && min(height, other.height) > 0.4 * top && other.height > 100 * scale { offer(L("On both sides"), Self.moved(left, area.minX, y + top - height) + Self.moved(right, area.maxX - other.width, y + top - other.height)) }
        }
        return Array(best.values)
    }

    /// Nil when it would lie on something. Lower is better.
    private func cost(_ pieces: [Piece]) -> Double? {
        let all = visible.insetBy(dx: -1, dy: -1)
        guard pieces.allSatisfy({ piece in
            all.contains(piece.frame) && !clock.contains { $0.insetBy(dx: -18, dy: -18).intersects(piece.frame) } && !taken.contains { $0.insetBy(dx: -Self.gap + 0.5, dy: -Self.gap + 0.5).intersects(piece.frame) }
        }) else { return nil }
        guard let scene else { return 0 }
        let size = pieces.reduce(0) { $0 + $1.frame.width * $1.frame.height }
        return pieces.reduce(0) { sum, piece in
            let area = part(piece.frame), share = piece.frame.width * piece.frame.height / size
            return sum + share * ((focus?.cost(scene.cells(area)) ?? 0) + min(scene.roughness(in: area) * 2.5, 0.4) + min(scene.motion(in: area) * 2, 0.4))
        }
    }

    // MARK: Looks

    /// `theme`: for all widgets. The deep shades of the colourful look are only for its own widgets.
    private func looks(for pieces: [Piece]) -> [(look: Surprise, theme: Theme)] {
        func look(_ style: WidgetStyle, _ theme: Theme) -> (look: Surprise, theme: Theme) {
            var new = Surprise()
            (new.style, new.theme, new.font, new.radius, new.keepsDetails) = (style, style == .colour ? Self.calmer(theme) : theme, nil, nil, true)
            return (new, theme)
        }
        guard let scene else { return [look(.glass, Theme()), look(.colour, Theme()), look(.solid, Theme.all[1])] }
        let areas = pieces.map { part($0.frame) }, dark = areas.filter(scene.isDark).count * 2 >= areas.count, theme = scene.theme(dark: dark)
        var all = [look(.glass, theme), look(.colour, theme)]
        if areas.allSatisfy({ floats(theme, $0) }) { all.append(look(.clear, theme)) }
        if scene.hues.count > 1 { all.append(look(.glass, scene.theme(dark: dark, turn: 1))) }
        // The opposite of the wallpaper stands out most, so that comes last.
        all.append(look(.solid, scene.theme(dark: !dark)))
        return all
    }

    /// Deep shades like those in the wallpaper itself, instead of bright ones that shout over it.
    private static func calmer(_ theme: Theme) -> Theme {
        let colour = NSColor(hex: theme.accent), hue = colour.hueComponent
        // Soft red turns brown, so red and pink stay stronger.
        let most = hue > 0.86 || hue < 0.05 ? 0.72 : 0.52
        func shade(_ turn: Double, _ brightness: Double) -> String {
            NSColor(colorSpace: .sRGB, hue: (hue + turn + 1).truncatingRemainder(dividingBy: 1), saturation: colour.saturationComponent < 0.12 ? colour.saturationComponent : most, brightness: brightness, alpha: 1).hex
        }
        var new = theme
        (new.accent, new.accent2) = (shade(0, 0.48), shade(-0.05, 0.38))
        return new
    }

    /// Letters straight on the wallpaper can be read there, during the whole video.
    private func floats(_ theme: Theme, _ area: CGRect) -> Bool {
        guard let scene else { return false }
        return scene.isCalm(in: area) && scene.contrast(of: theme.text, in: area) > 4.5 && [theme.accent, theme.muted].allSatisfy { scene.contrast(of: $0, in: area) > 3 }
    }

    private func placed(_ pieces: [Piece]) -> [Widget] {
        pieces.map { piece in
            var widget = piece.widget
            (widget.centerX, widget.centerY) = (part(piece.frame).midX, part(piece.frame).midY)
            return widget
        }
    }

    private func dressed(_ pieces: [Piece], _ look: Surprise) -> [Widget] {
        // The scale most of them have; the note is a bit larger by itself.
        let scale = pieces.map(\.widget.scale).max() ?? 1
        return pieces.map { piece in
            var widget = piece.widget
            let area = part(piece.frame)
            if widget.backdrop.shape == .none, look.style != .clear {
                // Large letters without a background, as long as that is clear enough. Not on an unknown wallpaper.
                let own = scene.map { $0.theme(dark: $0.isDark(in: area)) } ?? look.theme
                let contrast = scene?.contrast(of: own.text, in: area) ?? 0
                if contrast > 7 || contrast > 3 && scene?.isCalm(in: area) == true { widget.theme = own } else { widget = readable(look.applied(to: widget), area) }
            } else { widget = readable(look.applied(to: widget), area) }
            // The note as round as its neighbours.
            if widget.preset == "Note", widget.backdrop.shape == .rounded { widget.backdrop.cornerRadius = 26 * scale / widget.scale }
            (widget.centerX, widget.centerY) = (area.midX, area.midY)
            return widget
        }
    }

    /// Glass gets less see-through until the letters can be read on it, also at the lightest and the darkest moment.
    private func readable(_ widget: Widget, _ area: CGRect) -> Widget {
        guard let theme = widget.theme, widget.backdrop.shape != .none, widget.movingCover == nil, !widget.backdrop.gradient else { return widget }
        var new = widget
        let behind = scene?.extremes(in: area) ?? 0...1
        while new.backdrop.opacity < 0.95, !Self.canRead(theme, new.backdrop.opacity, behind) { new.backdrop.opacity = min(0.95, new.backdrop.opacity + 0.04) }
        return new
    }

    static func canRead(_ theme: Theme, _ opacity: Double, _ behind: ClosedRange<Double>) -> Bool {
        func light(_ hex: String) -> Double { 1.05 / WidgetStyle.contrastWithWhite(NSColor(hex: hex)) - 0.05 }
        func mixed(_ under: Double) -> Double { pow(pow(max(0, under), 1 / 2.2) * (1 - opacity) + pow(max(0, light(theme.background)), 1 / 2.2) * opacity, 2.2) }
        let low = mixed(behind.lowerBound) + 0.05, high = mixed(behind.upperBound) + 0.05
        func contrast(_ hex: String) -> Double { let own = light(hex) + 0.05; return own > high ? own / high : own < low ? low / own : 1 }
        return contrast(theme.text) >= 4.5 && contrast(theme.muted) >= 3 && contrast(theme.accent) >= 2.5
    }
}

// MARK: - The page

final class Planner: ObservableObject {
    static let shared = Planner()
    static let shown = 4

    @Published var goal: Goal? { didSet { first = 0; think() } }
    @Published var amount = 1 { didSet { first = 0; think() } }
    /// What is already there stays, and the rest goes around it.
    @Published var keepsOwn = false { didSet { first = 0; think() } }
    @Published private(set) var ideas: [Idea] = []
    @Published private(set) var isLooking = false
    @Published private var first = 0
    /// What is being looked at now, so the same is not started twice.
    private var busy: [String: Wallpaper.Source] = [:]
    private var found: [String: (source: Wallpaper.Source, focus: WallpaperFocus)] = [:]
    private let queue = DispatchQueue(label: "focus", qos: .userInitiated)

    var page: [Idea] { (0..<min(Self.shown, ideas.count)).map { ideas[(first + $0) % ideas.count] } }
    var hasMore: Bool { ideas.count > Self.shown }
    func more() { first = (first + Self.shown) % max(1, ideas.count) }

    /// The visible widgets of the screen in the preview.
    static func here(_ screen: NSScreen) -> [Widget] {
        Desktop.present(Store.shared.document.widgets).filter { NSScreen.with(key: $0.screen)?.key == screen.key }
    }

    func think() {
        guard let goal, let screen = Editor.shared.screen else { return ideas = [] }
        let key = screen.key, wallpaper = Wallpaper.shared, aspect = screen.frame.width / max(1, screen.frame.height)
        if let source = wallpaper.source(on: key), found[key]?.source != source {
            isLooking = true
            guard busy[key] != source else { return }
            busy[key] = source
            queue.async {
                // Three moments are enough to know what it is about.
                let focus = autoreleasepool { WallpaperFocus(Wallpaper.moments(source, or: Wallpaper.image(source, 1024), 3), aspect: aspect) }
                Wallpaper.tidyMemory()
                DispatchQueue.main.async {
                    if self.busy[key] == source { self.busy[key] = nil }
                    self.found[key] = (source, focus)
                    self.think()
                }
            }
            return
        }
        // The colours are looked for elsewhere, and this is called again when they are there.
        guard wallpaper.source(on: key) == nil || wallpaper.looked.contains(key) else { return isLooking = true }
        isLooking = false
        let kept = keepsOwn && goal != .own ? Self.here(screen) : [], own = goal == .own ? Self.here(screen) : []
        if goal == .own, own.isEmpty { return ideas = [] }
        ideas = Arranger(key: key, frame: screen.frame, visible: screen.visibleFrame, clock: Neighbour.shared.clockAreas(on: screen), taken: kept.map(Desktop.frame), hasClock: kept.contains { $0.elements.contains { $0.kind == .time || $0.kind == .analogClock } }, present: Set(kept.map(\.preset)),
                         scene: wallpaper.scenes[key], focus: found[key]?.focus, own: own).ideas(goal, amount)
    }

    /// Better places for what is on this screen.
    func rearrange() {
        Editor.shared.plan()
        goal = .own
    }

    func use(_ idea: Idea) {
        guard let screen = Editor.shared.screen else { return }
        if goal == .own {
            Store.shared.change { document in
                for new in idea.widgets {
                    guard let index = document.widgets.firstIndex(where: { $0.id == new.id }) else { continue }
                    (document.widgets[index].screen, document.widgets[index].centerX, document.widgets[index].centerY, document.widgets[index].scale) = (new.screen, new.centerX, new.centerY, new.scale)
                }
            }
            Wallpaper.shared.knowsChange(asksAgain: true)
            return Editor.shared.isPlanning = false
        }
        let old = keepsOwn ? [] : Set(Self.here(screen).filter { Store.shared.widget($0.id)?.isAway == false }.map(\.id))
        Store.shared.change { document in
            document.widgets.removeAll { old.contains($0.id) }
            var new = idea.widgets.map { $0.copied() }
            // Alone on the desktop: then the colours of all widgets are these, and easy to change together.
            if document.widgets.isEmpty {
                document.theme = idea.theme
                for index in new.indices where new[index].theme == idea.theme { new[index].theme = nil }
                // These colours were chosen, so they stay.
                document.followsWallpaper = false
            } else {
                // Next to other widgets, those keep following the wallpaper and these keep what was chosen.
                for index in new.indices where new[index].theme?.id == Theme.matchID { new[index].theme?.id = Theme.customID }
            }
            document.widgets += new
            document.showsWidgets = true
        }
        Editor.shared.chooseNothing()
        Editor.shared.isPlanning = false
    }
}

struct PlanPage: View {
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor
    @ObservedObject private var planner = Planner.shared
    @ObservedObject private var wallpaper = Wallpaper.shared
    @ObservedObject private var neighbour = Neighbour.shared
    @Environment(\.style) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button { editor.isPlanning = false } label: { Label(L("Back"), systemImage: "chevron.left") }
                if planner.goal == nil || NSScreen.choices.count < 2 { Text(L("What do you use this desktop for?")).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8) }
                Spacer(minLength: 0)
                if planner.goal != nil { options }
            }
            HStack(spacing: 10) { ForEach(Goal.allCases + (editor.screen.map { !Planner.here($0).isEmpty } == true ? [.own] : []), id: \.self) { button($0) } }
            result.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 20).padding(.top, 6)
        .onAppear { planner.think() }
        .onChange(of: editor.screenKey) { _ in planner.think() }
        .onChange(of: neighbour.clock) { _ in planner.think() }
        .onChange(of: store.document.widgets) { _ in if planner.keepsOwn || planner.goal == .own { planner.think() } }
        .onReceive(wallpaper.$scenes.dropFirst().receive(on: DispatchQueue.main)) { _ in planner.think() }
    }

    private func button(_ goal: Goal) -> some View {
        let on = planner.goal == goal
        return Button { planner.goal = goal } label: {
            VStack(spacing: 6) {
                Image(systemName: goal.icon).font(.system(size: 19, weight: .medium)).frame(height: 22)
                Text(goal.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(on ? style.onAccent : .primary)
            .frame(maxWidth: .infinity).frame(height: 64)
            .background(style.shape(0.75).fill(on ? style.accentColor : Color(nsColor: style.box)))
            .overlay(style.shape(0.75).strokeBorder(Color(nsColor: style.border), lineWidth: on ? 0 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var options: some View {
        HStack(spacing: 14) {
            if planner.goal != .own { Picker(L("How many widgets"), selection: $planner.amount) { ForEach(0..<3) { Text([L("A few"), L("Normal"), L("Many")][$0]).tag($0) } }
                .pickerStyle(.segmented).labelsHidden().fixedSize() }
            if NSScreen.choices.count > 1 {
                Picker(L("Screen"), selection: Binding(get: { editor.screen?.key ?? "" }, set: { editor.screenKey = $0 })) { ForEach(NSScreen.choices, id: \.key) { Text($0.name).tag($0.key) } }
                    .labelsHidden().frame(maxWidth: 190).modifier(FreshColours())
            }
            if planner.goal != .own, let screen = editor.screen, !Planner.here(screen).isEmpty { Toggle(L("Keep the widgets I have"), isOn: $planner.keepsOwn).toggleStyle(.checkbox).fixedSize() }
            Button { planner.more() } label: { Label(L("Other ideas"), systemImage: "arrow.triangle.2.circlepath") }.fixedSize().disabled(!planner.hasMore || planner.isLooking)
        }
        .frame(height: 26)
    }

    @ViewBuilder private var result: some View {
        if planner.goal == nil {
            VStack(spacing: 8) {
                Image(systemName: "wand.and.stars").font(.system(size: 30, weight: .light)).foregroundColor(style.accentColor)
                Text(L("Widiko looks at your wallpaper and puts together a few desktops. You choose one, and can change everything afterwards.")).foregroundColor(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            }
        } else if planner.isLooking {
            VStack(spacing: 10) { ProgressView().controlSize(.small); Text(L("Looking at your wallpaper…")).foregroundColor(.secondary) }
        } else if planner.ideas.isEmpty {
            Text(planner.goal == .own ? L("There is no better place for all of these together. Make them smaller, or remove one.") : L("There is no room for this. Choose fewer widgets, or do not keep the ones you have.")).foregroundColor(.secondary)
        } else {
            GeometryReader { space in
                // Two by two, as large as fits.
                let shape = (editor.screen?.frame.width ?? 16) / max(1, editor.screen?.frame.height ?? 10), wide = min((space.size.width - 16) / 2, ((space.size.height - 12) / 2 - 24) * shape)
                VStack(spacing: 12) {
                    ForEach([0, 2], id: \.self) { start in
                        HStack(spacing: 16) { ForEach(Array(planner.page.dropFirst(start).prefix(2))) { card($0, wide, wide / shape) } }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private func card(_ idea: Idea, _ width: Double, _ height: Double) -> some View {
        IdeaCard(idea: idea, screen: editor.screen, kept: planner.keepsOwn && planner.goal != .own ? editor.screen.map(Planner.here) ?? [] : [], theme: store.document.theme, size: CGSize(width: width, height: height)) { planner.use(idea) }
    }
}

/// The whole desktop as it would be.
private struct IdeaCard: View {
    let idea: Idea
    let screen: NSScreen?
    let kept: [Widget]
    /// Of the widgets that are there already.
    let theme: Theme
    let size: CGSize
    let choose: () -> Void
    @Environment(\.style) private var style
    @Local private var isHovered = false

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 5) {
                DesktopPicture(widgets: kept + idea.widgets, screen: screen, theme: theme, size: size).clipShape(style.shape(0.75))
                .overlay(style.shape(0.75).strokeBorder(isHovered ? style.accentColor : Color.primary.opacity(0.14), lineWidth: isHovered ? 3 : 1))
                Text(idea.title).font(.system(size: 12, weight: isHovered ? .semibold : .regular)).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }.help(L("Use this desktop"))
    }
}
