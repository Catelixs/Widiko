import AppKit
import Combine
import SwiftUI

// The look of the window. Deliberately the same themes, names and values as Velieko,
// so the two apps feel like one and a look can be taken over.

enum UITheme: String, Codable, CaseIterable {
    case standard, blur, frost, space, aurora, sunset, midnight, blue, green

    var title: String {
        switch self {
        case .standard: return L("Standard")
        case .blur: return L("Blur")
        case .frost: return L("Frost & Snow")
        case .space: return L("Space")
        case .aurora: return L("Aurora")
        case .sunset: return L("Sunset")
        case .midnight: return L("Midnight")
        case .blue: return L("Blue")
        case .green: return L("Green")
        }
    }
}

enum UIAppearance: String, Codable, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: return L("System")
        case .light: return L("Light")
        case .dark: return L("Dark")
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// Your own changes on top of a theme.
struct UILook: Codable, Equatable {
    /// What a colour follows when it is not one of your own ("#RRGGBB").
    static let theme = "theme", wallpaper = "wallpaper"
    static let colours = ["#0A84FF", "#A45CFF", "#FF5CA8", "#FF5A52", "#FF9F2E", "#FFD43B", "#34C76A"]
    static let cornerRange = 0.0...24.0, pictureRange = 110.0...240.0

    enum Background: String, Codable, CaseIterable {
        case theme, colour, wallpaper
        var title: String {
            switch self {
            case .theme: return L("Theme")
            case .colour: return L("Colour")
            case .wallpaper: return L("Wallpaper")
            }
        }
    }

    enum Letters: String, Codable, CaseIterable {
        case standard, rounded, serif, mono
        var title: String {
            switch self {
            case .standard: return L("Standard")
            case .rounded: return L("Rounded")
            case .serif: return L("Book")
            case .mono: return L("Typewriter")
            }
        }
        var design: Font.Design {
            switch self {
            case .standard: return .default
            case .rounded: return .rounded
            case .serif: return .serif
            case .mono: return .monospaced
            }
        }
    }

    enum Effect: String, Codable, CaseIterable {
        case theme, none, snow, stars, rain, mist
        var title: String {
            switch self {
            case .theme: return L("Same as theme")
            case .none: return L("None")
            case .snow: return L("Snow")
            case .stars: return L("Twinkling stars")
            case .rain: return L("Rain")
            case .mist: return L("Mist")
            }
        }
    }

    var accent = theme
    var background = Background.theme
    var colour = "#0A84FF"
    var corners = 14.0
    /// How solid the panels are; 0.5 is as the theme meant it.
    var panels = 0.5
    /// Smallest width of a card.
    var pictures = 138.0
    var letters = Letters.standard
    var effect = Effect.theme
    var showsNames = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys, _ range: ClosedRange<Double>, _ usual: Double) -> Double {
            min(max(c.value(key, usual), range.lowerBound), range.upperBound)
        }
        accent = c.value(.accent, accent); background = c.value(.background, background); colour = c.value(.colour, colour)
        corners = number(.corners, Self.cornerRange, corners)
        panels = number(.panels, 0...1, panels)
        pictures = number(.pictures, Self.pictureRange, pictures)
        letters = c.value(.letters, letters); effect = c.value(.effect, effect); showsNames = c.value(.showsNames, showsNames)
    }

    /// Another theme shows its own colours; shapes and letters stay yours.
    mutating func followTheme() {
        accent = Self.theme
        background = .theme
        effect = .theme
    }

    static func surprise(_ old: UILook) -> (UITheme, UILook) {
        var look = old
        repeat {
            look.accent = ([theme, theme, wallpaper] + colours).randomElement()!
            look.colour = colours.randomElement()!
            look.background = [.theme, .theme, .colour, .wallpaper].randomElement()!
            look.corners = [2, 8, 14, 18, 24].randomElement()!
            look.panels = [0.3, 0.5, 0.5, 0.7].randomElement()!
            look.letters = [.standard, .standard, .rounded, .serif].randomElement()!
            look.effect = [.theme, .theme, .none, .snow, .stars, .mist].randomElement()!
        } while look == old
        return (UITheme.allCases.randomElement()!, look)
    }
}

/// The settings of the app itself; the widgets are in `Store`.
struct Preferences: Codable, Equatable {
    var language = "system"
    var uiTheme = UITheme.standard
    var uiAppearance = UIAppearance.system
    var uiLook = UILook()
    /// For the weather; nil until it is known.
    var place: Place?
    /// The short explanation was read.
    var knowsBasics = false
    var checksForUpdates = true
    var showsMenuIcon = true
    /// The widgets of an unplugged screen are shown on the first screen for as long as it is away.
    var showsGuests = true
    /// Said no to opening at login when Widiko asked.
    var declinedLogin = false
    /// Notices that were put away.
    var quiet: Set<String> = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        language = c.value(.language, language); uiTheme = c.value(.uiTheme, uiTheme)
        uiAppearance = c.value(.uiAppearance, uiAppearance); uiLook = c.value(.uiLook, uiLook)
        place = (try? c.decodeIfPresent(Place.self, forKey: .place)) ?? nil
        knowsBasics = c.value(.knowsBasics, knowsBasics); checksForUpdates = c.value(.checksForUpdates, checksForUpdates)
        showsMenuIcon = c.value(.showsMenuIcon, showsMenuIcon); showsGuests = c.value(.showsGuests, showsGuests); declinedLogin = c.value(.declinedLogin, declinedLogin); quiet = c.value(.quiet, quiet)
    }
}

final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var values: Preferences {
        didSet {
            guard values != oldValue else { return }
            if values.language != oldValue.language {
                Translations.use(values.language)
                Formats.reset()
            }
            saver.soon()
        }
    }
    @Published private(set) var beforeSurprise: Preferences?
    private let file: URL

    /// The settings could not be read; a copy was kept.
    private(set) var isDamaged = false

    init(folder: URL = AppInfo.support) {
        file = folder.appendingPathComponent("settings.json")
        let data = try? Data(contentsOf: file), found = data.flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
        values = found ?? Preferences()
        if data != nil, found == nil {
            isDamaged = true
            // Someone who has settings has seen the tour.
            values.knowsBasics = true
            // Written again, so it is told only once.
            if Saver.keepCopy(of: file) { saver.soon() }
        }
        Translations.use(values.language)
    }

    private lazy var saver = Saver(file, delay: 0.3, keepsPace: true) { [unowned self] in try JSONEncoder().encode(values) }
    func saveNow() { saver.finish() }

    func surprise() {
        if beforeSurprise == nil { beforeSurprise = values }
        (values.uiTheme, values.uiLook) = UILook.surprise(values.uiLook)
    }

    func undoSurprise() {
        guard let old = beforeSurprise else { return }
        (values.uiTheme, values.uiLook) = (old.uiTheme, old.uiLook)
        beforeSurprise = nil
    }

    /// A choice made by hand: from now on there is no surprise to go back from.
    func change(_ body: (inout Preferences) -> Void) {
        beforeSurprise = nil
        var new = values
        body(&new)
        values = new
    }
}

// MARK: - Style

/// The theme and your changes, worked out for light or dark.
struct Style {
    var dark = true
    var colours: [NSColor] = [.windowBackgroundColor]
    var box = NSColor(white: 1, alpha: 0.055)
    var border = NSColor(white: 1, alpha: 0.085)
    var accent = NSColor.controlAccentColor
    var effect = UILook.Effect.none
    var picture: CGImage?
    /// See-through, with what is behind the window blurred.
    var isTranslucent = false
    var tint = NSColor.clear
    var swatch: [NSColor] = []
    var corners = 14.0
    var pictures = 138.0
    var showsNames = true
    /// Soft colours behind the sidebar; only in the standard theme.
    var tintsCards = false
    /// Rounded, unless someone chose other letters.
    var headings = Font.Design.rounded

    private static func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
    }

    init() {}

    init(_ settings: Preferences, dark: Bool, mood: WallpaperMood?) {
        self.init(settings.uiTheme, dark: dark)
        let look = settings.uiLook, c = Self.c
        corners = look.corners
        pictures = look.pictures
        showsNames = look.showsNames
        if look.letters != .standard { headings = look.letters.design }
        if look.background != .theme { tintsCards = false }
        if look.background == .colour || (look.background == .wallpaper && mood != nil) {
            isTranslucent = false
            box = dark ? c(1, 1, 1, 0.08) : c(1, 1, 1, 0.62)
            border = c(1, 1, 1, dark ? 0.12 : 0.75)
            if look.background == .wallpaper {
                colours = [dark ? c(0.08, 0.08, 0.10, 1) : c(0.93, 0.93, 0.95, 1)]
                picture = mood?.picture
                box = dark ? c(0.05, 0.05, 0.07, 0.42) : c(1, 1, 1, 0.55)
            } else {
                colours = NSColor(hex: look.colour).backdrop(dark: dark)
            }
        }
        // White on a dark window may only become a little lighter, or the text disappears.
        let usual = box.alphaComponent, most: CGFloat = dark && box.luminance > 0.5 ? 0.2 : 1, part = look.panels * 2
        box = box.withAlphaComponent(part <= 1 ? usual * part : usual + (most - usual) * (part - 1))
        switch look.accent {
        case UILook.theme: break
        case UILook.wallpaper: if let colour = mood?.colour { accent = colour.visible(onDark: dark) }
        default: accent = NSColor(hex: look.accent).visible(onDark: dark)
        }
        if look.effect != .theme { effect = look.effect }
    }

    /// Every theme has a light and a dark version.
    init(_ theme: UITheme, dark: Bool) {
        let c = Self.c
        self.dark = dark
        func flat(_ colour: NSColor) {
            colours = [colour]
            box = c(1, 1, 1, dark ? 0.07 : 0.62)
            border = c(1, 1, 1, dark ? 0.12 : 0.8)
        }
        switch theme {
        case .standard:
            colours = [dark ? c(0.082, 0.090, 0.129, 1) : c(0.953, 0.961, 0.976, 1)]
            box = dark ? c(1, 1, 1, 0.07) : c(1, 1, 1, 0.92)
            // Calm: soft areas without lines around them.
            border = .clear
            tintsCards = true
            accent = FamilyColour.fixed(FamilyColour.blue, dark: dark)
        case .blur:
            colours = [dark ? c(0.08, 0.10, 0.16, 1) : c(0.92, 0.94, 0.98, 1)]
            box = dark ? c(0.04, 0.05, 0.10, 0.42) : c(1, 1, 1, 0.52)
            border = c(1, 1, 1, dark ? 0.24 : 0.65)
            swatch = [c(0.54, 0.68, 0.86, 1), c(0.24, 0.36, 0.54, 1), c(0.86, 0.93, 1.0, 1)]
            isTranslucent = true
            tint = dark ? c(0.05, 0.07, 0.13, 0.30) : c(1, 1, 1, 0.34)
            accent = dark ? c(0.62, 0.80, 1.00, 1) : c(0.16, 0.42, 0.80, 1)
        case .frost:
            colours = dark ? [c(0.05, 0.13, 0.26, 1), c(0.08, 0.20, 0.36, 1), c(0.13, 0.29, 0.47, 1)]
                           : [c(0.68, 0.87, 1.00, 1), c(0.52, 0.78, 0.97, 1), c(0.74, 0.90, 1.00, 1)]
            box = dark ? c(0.07, 0.17, 0.31, 0.72) : c(1, 1, 1, 0.72)
            border = c(0.50, 0.76, 0.96, dark ? 0.45 : 0.95)
            effect = .snow
            accent = dark ? c(0.52, 0.83, 1.00, 1) : c(0.05, 0.40, 0.75, 1)
        case .space:
            colours = dark ? [c(0.02, 0.02, 0.08, 1), c(0.05, 0.03, 0.16, 1), c(0.09, 0.04, 0.22, 1)]
                           : [c(0.58, 0.50, 0.86, 1), c(0.72, 0.60, 0.90, 1), c(0.88, 0.72, 0.88, 1)]
            box = dark ? c(0.09, 0.07, 0.24, 0.50) : c(1, 1, 1, 0.62)
            border = dark ? c(0.55, 0.45, 0.95, 0.45) : c(1, 1, 1, 0.75)
            effect = .stars
            accent = dark ? c(0.82, 0.47, 0.96, 1) : c(0.45, 0.22, 0.72, 1)
        case .aurora:
            colours = dark ? [c(0.02, 0.07, 0.15, 1), c(0.03, 0.26, 0.28, 1), c(0.20, 0.12, 0.36, 1)]
                           : [c(0.66, 0.90, 0.86, 1), c(0.72, 0.86, 0.94, 1), c(0.84, 0.78, 0.95, 1)]
            box = dark ? c(0.02, 0.10, 0.18, 0.58) : c(1, 1, 1, 0.62)
            border = dark ? c(0.36, 0.95, 0.74, 0.36) : c(1, 1, 1, 0.8)
            if dark { effect = .stars }
            accent = dark ? c(0.24, 0.88, 0.64, 1) : c(0.00, 0.46, 0.36, 1)
        case .sunset:
            colours = dark ? [c(0.13, 0.06, 0.20, 1), c(0.34, 0.11, 0.26, 1), c(0.52, 0.22, 0.20, 1)]
                           : [c(0.99, 0.82, 0.70, 1), c(0.98, 0.72, 0.70, 1), c(0.86, 0.70, 0.88, 1)]
            box = dark ? c(0.13, 0.05, 0.13, 0.58) : c(1, 1, 1, 0.64)
            border = dark ? c(1, 0.66, 0.50, 0.34) : c(1, 1, 1, 0.8)
            accent = dark ? c(1.00, 0.62, 0.38, 1) : c(0.78, 0.22, 0.34, 1)
        case .midnight:
            flat(dark ? c(0.03, 0.03, 0.05, 1) : c(0.90, 0.91, 0.94, 1))
            accent = dark ? c(0.70, 0.72, 0.82, 1) : c(0.30, 0.32, 0.42, 1)
        case .blue:
            flat(dark ? c(0.05, 0.13, 0.25, 1) : c(0.74, 0.85, 0.97, 1))
            accent = dark ? c(0.40, 0.68, 1.00, 1) : c(0.08, 0.36, 0.78, 1)
        case .green:
            flat(dark ? c(0.05, 0.17, 0.12, 1) : c(0.76, 0.90, 0.80, 1))
            accent = dark ? c(0.42, 0.85, 0.58, 1) : c(0.08, 0.44, 0.26, 1)
        }
    }

    /// Worked out here: menus show the system's own accent colour in red when it is passed on as it is.
    var accentColor: Color { Color(nsColor: accent.usingColorSpace(.sRGB) ?? accent) }
    /// Text on top of the accent colour.
    /// Halfway between light and dark, only real black can still be read.
    var onAccent: Color {
        let light = accent.brightnessForEye
        return (light + 0.05) / 0.057 >= 4.5 ? Color(white: 0.08) : 1.05 / (light + 0.05) >= 4.5 ? .white : .black
    }
    func gradient(_ colours: [NSColor]? = nil) -> LinearGradient {
        LinearGradient(colors: (colours ?? self.colours).map { Color(nsColor: $0) }, startPoint: .top, endPoint: .bottom)
    }
    var family: FamilyLook { FamilyLook(accent: accentColor, onAccent: onAccent, headings: headings) }
    /// What is chosen in the sidebar.
    var chosen: Color { Color.white.opacity(dark ? 0.14 : 0.9) }
    func shape(_ part: Double = 1) -> RoundedRectangle { RoundedRectangle(cornerRadius: corners * part, style: .continuous) }
}

private struct StyleKey: EnvironmentKey { static let defaultValue = Style() }
extension EnvironmentValues {
    var style: Style {
        get { self[StyleKey.self] }
        set { self[StyleKey.self] = newValue }
    }
}

extension NSColor {
    /// Relative luminance as the eye sees it, 0 to 1.
    var brightnessForEye: CGFloat {
        guard let c = usingColorSpace(.sRGB) else { return 0.5 }
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }

    /// The same colour, just light or dark enough to stand out from the window.
    func visible(onDark dark: Bool) -> NSColor {
        var colour = usingColorSpace(.sRGB) ?? self
        for _ in 0..<20 where dark ? colour.brightnessForEye < 0.16 : colour.brightnessForEye > 0.42 {
            colour = colour.blended(withFraction: 0.08, of: dark ? .white : .black) ?? colour
        }
        return colour
    }

    /// A calm window background in this colour that text stays readable on.
    func backdrop(dark: Bool) -> [NSColor] {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        (usingColorSpace(.sRGB) ?? .gray).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        func tone(_ shift: CGFloat, _ part: CGFloat) -> NSColor {
            let hue = (h + shift + 1).truncatingRemainder(dividingBy: 1)
            return dark ? NSColor(hue: hue, saturation: min(s, 0.72), brightness: (0.12 + 0.14 * b) * part, alpha: 1)
                        : NSColor(hue: hue, saturation: min(s, 0.9) * 0.24, brightness: 1 - 0.04 * part, alpha: 1)
        }
        return [tone(0, 1.25), tone(0.03, 1), tone(0.08, 0.7)]
    }
}

// MARK: - Behind the window's content

struct ThemeBackground: View {
    let style: Style

    var body: some View {
        ZStack {
            if !style.isTranslucent {
                if let picture = style.picture {
                    Color.clear.overlay(Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFill()).clipped()
                    style.dark ? Color(white: 0.03).opacity(0.45) : Color.white.opacity(0.76)
                } else {
                    style.gradient()
                }
            }
            EffectView(effect: style.effect, dark: style.dark)
        }
        .background(WindowLook(style: style))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Snow, stars, rain or mist. Stands still when the window is not in use.
private struct EffectView: View {
    let effect: UILook.Effect
    let dark: Bool
    @Environment(\.controlActiveState) private var activeState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if effect != .none && effect != .theme {
            TimelineView(.animation(minimumInterval: effect == .stars ? 1 / 12 : 1 / 30, paused: activeState == .inactive || reduceMotion)) { time in
                Canvas { context, size in draw(&context, size, time.date.timeIntervalSinceReferenceDate) }
            }
        }
    }

    /// Always the same "random" number from 0 to 1 for a particle.
    private func chance(_ index: Int, _ salt: Int) -> Double {
        let value = sin(Double(index * 127 + salt * 311) + 0.5) * 43758.5453
        return value - floor(value)
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let ink = dark || effect == .snow || effect == .mist ? Color.white : Color(red: 0.25, green: 0.3, blue: 0.5)
        func loop(_ value: Double) -> Double { value - floor(value) }
        func dot(_ x: Double, _ y: Double, _ radius: Double, _ alpha: Double) {
            context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(ink.opacity(alpha)))
        }
        switch effect {
        case .snow:
            for i in 0..<70 {
                let y = loop(chance(i, 1) + t * (0.02 + 0.03 * chance(i, 2))), sway = sin(t * 0.6 + Double(i)) * 14
                dot(chance(i, 3) * size.width + sway, y * (size.height + 20) - 10, 1.2 + 2 * chance(i, 4), 0.35 + 0.45 * chance(i, 5))
            }
        case .stars:
            for i in 0..<90 {
                let light = 0.5 + 0.5 * sin(t * (0.5 + chance(i, 1)) + Double(i))
                dot(chance(i, 2) * size.width, chance(i, 3) * size.height, 0.5 + 0.9 * chance(i, 4), 0.15 + 0.65 * light)
            }
        case .rain:
            for i in 0..<80 {
                let y = loop(chance(i, 1) + t * (0.7 + 0.4 * chance(i, 2))) * (size.height + 40) - 20, x = chance(i, 3) * size.width
                var line = Path()
                line.move(to: CGPoint(x: x, y: y))
                line.addLine(to: CGPoint(x: x - 1.5, y: y + 14))
                context.stroke(line, with: .color(ink.opacity(0.12 + 0.16 * chance(i, 4))), lineWidth: 1)
            }
        case .mist:
            for i in 0..<6 {
                let radius = size.width * (0.22 + 0.16 * chance(i, 1))
                let x = loop(chance(i, 2) + t * 0.006 * (0.5 + chance(i, 3))) * (size.width + radius * 2) - radius, y = size.height * (0.25 + 0.7 * chance(i, 4))
                context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                             with: .radialGradient(Gradient(colors: [ink.opacity(dark ? 0.10 : 0.35), ink.opacity(0)]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: radius))
            }
        case .none, .theme: break
        }
    }
}

/// Gives the window itself the colour of the theme, or makes it see-through.
private struct WindowLook: NSViewRepresentable {
    let style: Style

    final class Probe: NSView {
        var style = Style() { didSet { apply() } }
        override func viewDidMoveToWindow() { apply() }

        private func apply() {
            guard let window else { return }
            window.isOpaque = !style.isTranslucent
            window.backgroundColor = style.isTranslucent ? style.tint : style.colours[style.colours.count / 2]
            window.setBlur(style.isTranslucent)
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.style = style }
}

private extension NSWindow {
    /// Same as in Velieko: `NSVisualEffectView` adds an almost opaque tint, this only blurs. The
    /// function is undocumented, so it is looked up; without it the window gets a solid colour.
    func setBlur(_ on: Bool) {
        typealias Connection = @convention(c) () -> Int32
        typealias Blur = @convention(c) (Int32, Int32, Int32) -> Int32
        let all = UnsafeMutableRawPointer(bitPattern: -2)
        if windowNumber > 0, let connection = dlsym(all, "CGSMainConnectionID"), let blur = dlsym(all, "CGSSetWindowBackgroundBlurRadius"),
           unsafeBitCast(blur, to: Blur.self)(unsafeBitCast(connection, to: Connection.self)(), Int32(windowNumber), on ? 20 : 0) == 0 { return }
        if on { backgroundColor = backgroundColor.withAlphaComponent(0.92) }
    }
}

extension Color {
    /// Small text straight on the window: some themes are too bright there for the usual grey, which belongs in a box.
    static let onWindow = Color.primary.opacity(0.95)
}
