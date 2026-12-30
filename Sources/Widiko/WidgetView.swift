import SwiftUI

/// Where a widget is drawn. Real glass only exists in a window.
/// A sample is a ready-made widget to choose from: it shows examples, not real data.
enum Stage { case desktop, canvas, picture, sample }

/// Draws a widget. `k` is the number of screen points per canvas point; everything is
/// drawn at its final size (not scaled afterwards), so text stays sharp.
struct WidgetView: View {
    let widget: Widget
    let theme: Theme
    let k: Double
    var stage = Stage.desktop
    /// Set when the widget stands behind the landscape.
    var sky: SkyMask?
    /// Other windows are in front of it: seconds nobody sees do not have to tick.
    var isCovered = false
    /// On a desktop or a picture of one, where it can be turned. In a list and while editing it is upright.
    var isPlaced = false
    private var degrees: Double { isPlaced && widget.rotation != 0 ? Widget.drawn(widget.rotation, parts: widget.elements.map(\.rotation)) : 0 }
    /// Shadows always fall down on the screen, also when the widget is turned.
    private func fall(_ length: Double) -> CGSize { CGSize(width: length * sin(degrees * .pi / 180), height: length * cos(degrees * .pi / 180)) }

    var body: some View { content.environment(\.isCovered, isCovered) }

    @ViewBuilder private var content: some View {
        if let song = widget.elements.first(where: { $0.kind == .music && ($0.coverFills || $0.coverColours != .off || $0.coverGlow > 0) }) {
            Watch(Music.shared) { drawn(song, $0.art(song, stage)) }
        } else {
            drawn(nil, nil)
        }
    }

    private func drawn(_ song: Element?, _ art: Art?) -> some View {
        let own = art?.theme(song?.coverColours ?? .off) ?? widget.theme ?? theme, fills = art != nil && song?.coverFills == true, theme = fills ? own.onCover : own, outline = Outline(shape: widget.backdrop.shape, radius: widget.backdrop.cornerRadius * k, corners: widget.backdrop.corners)
        // A photo or colours that fill the widget stay below its edge and border.
        let covers = widget.backdrop.shape == .none ? 0 : widget.elements.prefix(while: widget.isCovered).count, low = Set(widget.elements.prefix(covers).map(\.id))
        return ZStack(alignment: .topLeading) {
            if let art, let song, song.coverGlow > 0 {
                let edge = 16 * k / max(widget.scale, 0.1)
                // Not further than the room around a widget on the desktop, whatever its size.
                Image(nsImage: art.image).resizable().interpolation(.low).frame(width: widget.width * k + edge, height: widget.height * k + edge).clipShape(outline)
                    .blur(radius: 8 * k / max(widget.scale, 0.1)).saturation(1.6).brightness(0.08).opacity(song.coverGlow).frame(width: widget.width * k, height: widget.height * k).allowsHitTesting(false).accessibilityHidden(true)
            }
            // Not drawn below a part that hides it. An album needs it while one photo fades into the next.
            BackdropView(backdrop: widget.backdrop, theme: own, k: k, stage: stage, isHidden: sky != nil || degrees != 0, isCovered: widget.cover(own).map { $0.photos.count < 2 } ?? false, size: CGSize(width: widget.width * k, height: widget.height * k), fall: fall(widget.backdrop.shadowSize * 0.43 * k))
            BackdropEdge(backdrop: widget.backdrop, theme: theme, k: k).zIndex(1)
            if let song, song.coverFills { CoverBehind(art: art, element: song, outline: outline, k: k) }
            ForEach(widget.elements) { element in
                let fall = fall(element.shadow ? element.shadowSize * 0.375 * k : 0)
                if let box = element.box {
                    RoundedRectangle(cornerRadius: element.boxRadius * k, style: .continuous).fill(box.color(theme).opacity(element.boxOpacity * element.opacity))
                        .frame(width: max(0, element.width + element.boxPadding * 2) * k, height: max(0, element.height + element.boxPadding * 2) * k)
                        .rotationEffect(.degrees(degrees == 0 ? Widget.drawn(element.rotation) : element.rotation))
                        .position(x: (element.x + element.width / 2) * k, y: (element.y + element.height / 2) * k)
                        .zIndex(low.contains(element.id) ? 0 : 2)
                }
                ElementView(element: element, theme: theme, k: k, stage: stage, outline: widget.backdrop.shape != .none && widget.isCovered(by: element) ? outline : nil)
                    .frame(width: element.width * k, height: element.height * k)
                    .rotationEffect(.degrees(degrees == 0 ? Widget.drawn(element.rotation) : element.rotation))
                    .shadow(color: element.shadowColor.color(theme).opacity(element.shadow ? element.shadowStrength : 0), radius: element.shadow ? element.shadowSize * k : 0, x: fall.width, y: fall.height)
                    .opacity(element.opacity)
                    .position(x: (element.x + element.width / 2) * k, y: (element.y + element.height / 2) * k)
                    .zIndex(low.contains(element.id) ? 0 : 2)
            }
            if stage == .desktop || stage == .canvas, widget.elements.contains(where: { $0.kind == .weather }) { OfflineSign(widget: widget, theme: theme, k: k).zIndex(3) }
        }
        .frame(width: widget.width * k, height: widget.height * k)
        // The letters of the window (App style) are not those of the widgets.
        .fontDesign(nil)
        .opacity(widget.opacity)
        .modifier(BehindLandscape(sky: degrees == 0 ? sky : nil))
        .contentShape(Rectangle())
        .modifier(DesktopMenu(widget: widget, isOn: stage == .desktop))
        // Buttons and notes in the widget go first.
        .gesture(TapGesture().onEnded { if widget.isFolder { Bundles.shared.click(widget.id) } else { widget.open() } }, including: stage == .desktop && (widget.opensOnClick || widget.isFolder) ? .all : .subviews)
        .modifier(Turned(widget: widget, theme: own, k: k, stage: stage, degrees: degrees, sky: sky))
    }
}

private struct IsCovered: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var isCovered: Bool { get { self[IsCovered.self] } set { self[IsCovered.self] = newValue } } }

/// Draws something again every second (or every few), counted from a moment, as long as it can be seen.
struct EverySecond<Content: View>: View {
    var from = Date(timeIntervalSinceReferenceDate: 0)
    var by = 1.0
    @ViewBuilder let content: (Date) -> Content
    @Environment(\.isCovered) private var isCovered

    var body: some View { TimelineView(Seconds(from: from, by: by, isPaused: isCovered)) { content($0.date) } }
}

struct Seconds: TimelineSchedule, Equatable {
    let from: Date
    var by = 1.0
    let isPaused: Bool

    func entries(from start: Date, mode: Mode) -> AnySequence<Date> {
        isPaused ? AnySequence([start]) : AnySequence(PeriodicTimelineSchedule(from: from, by: by).entries(from: start, mode: mode))
    }
}

/// The weather in this widget is the last that was known.
private struct OfflineSign: View {
    let widget: Widget
    let theme: Theme
    let k: Double
    @ObservedObject private var weather = Weather.shared

    var body: some View {
        if weather.isOffline || weather.isOld {
            // In the middle of the top: every shape has room there, and no ready-made widget has text so high.
            Image(systemName: weather.isOffline ? "wifi.slash" : "clock.arrow.circlepath").font(.system(size: 9 * k, weight: .semibold)).foregroundColor(Color(hex: theme[.muted]))
                .position(x: widget.width / 2 * k, y: 9 * k)
                .allowsHitTesting(false).accessibilityLabel(weather.isOffline ? L("You are offline") : L("The last known weather"))
        }
    }
}

/// The outline of a widget, also with only some round corners, cut corners or six sides.
struct Outline: InsettableShape, Equatable {
    var shape: BackdropShape
    var radius: Double
    var corners = [true, true, true, true]
    var inset = 0.0

    func inset(by amount: CGFloat) -> Outline {
        var new = self
        new.inset += amount
        return new
    }

    func path(in whole: CGRect) -> Path {
        let rect = whole.insetBy(dx: min(inset, whole.width / 2), dy: min(inset, whole.height / 2)), half = min(rect.width, rect.height) / 2
        // Cut off further than this, a square would become a diamond without room inside.
        let r = min(max(0, radius - inset), shape == .cut ? half * 0.6 : half)
        func corner(_ index: Int) -> Double { corners[index] ? r : 0 }
        func lines(_ points: [(Double, Double)]) -> Path {
            var path = Path()
            path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
            return path
        }
        switch shape {
        case .none, .rounded:
            if !corners.contains(false) { return Path(roundedRect: rect, cornerRadius: r, style: .continuous) }
            return UnevenRoundedRectangle(topLeadingRadius: corner(0), bottomLeadingRadius: corner(3), bottomTrailingRadius: corner(2), topTrailingRadius: corner(1), style: .continuous).path(in: rect)
        case .capsule:
            return Path(roundedRect: rect, cornerRadius: half, style: .circular)
        case .cut:
            let (a, b, c, d) = (corner(0), corner(1), corner(2), corner(3))
            return lines([(rect.minX + a, rect.minY), (rect.maxX - b, rect.minY), (rect.maxX, rect.minY + b), (rect.maxX, rect.maxY - c),
                          (rect.maxX - c, rect.maxY), (rect.minX + d, rect.maxY), (rect.minX, rect.maxY - d), (rect.minX, rect.minY + a)])
        case .hexagon:
            let side = min(rect.width / 4, rect.height / 2 / 3.0.squareRoot())
            return lines([(rect.minX + side, rect.minY), (rect.maxX - side, rect.minY), (rect.maxX, rect.midY), (rect.maxX - side, rect.maxY), (rect.minX + side, rect.maxY), (rect.minX, rect.midY)])
        }
    }
}

private struct BackdropView: View {
    let backdrop: Backdrop
    let theme: Theme
    let k: Double
    let stage: Stage
    /// Turned, then the glass lies behind it, or partly behind the landscape. Glass is made by macOS itself and would still show there.
    let isHidden: Bool
    let isCovered: Bool
    let size: CGSize
    /// Where its shadow falls.
    let fall: CGSize

    var body: some View {
        if backdrop.shape != .none {
            let shape = Outline(shape: backdrop.shape, radius: backdrop.cornerRadius * k, corners: backdrop.corners)
            let first = backdrop.fill.color(theme), second = backdrop.gradient ? backdrop.fill2.color(theme) : first
            ZStack {
                if backdrop.shadow {
                    // Only outside the shape, otherwise it darkens a see-through widget.
                    shape.fill(.black).shadow(color: backdrop.shadowColor.color(theme).opacity(backdrop.shadowStrength), radius: backdrop.shadowSize * k, x: fall.width, y: fall.height)
                        .overlay(shape.blendMode(.destinationOut))
                        .compositingGroup()
                }
                if !isCovered { paper(shape, first, second) }
            }
        }
    }

    @ViewBuilder private func paper(_ shape: Outline, _ first: Color, _ second: Color) -> some View {
        if backdrop.glass && !isHidden && (stage == .desktop || stage == .canvas) {
            Glass(outline: shape, dark: theme.isDark, behindWindow: stage == .desktop)
        }
        // Below a photo it would only show as a line along the corners.
        if !Images.isSolid(backdrop.image) || backdrop.imageBlur > 0 { shape.fill(LinearGradient(colors: [first, second], angle: backdrop.angle)).opacity(backdrop.opacity) }
        if let image = Images.load(backdrop.image, filling: size) {
            Color.clear.overlay(Image(nsImage: image).resizable().interpolation(.high).scaledToFill().blur(radius: backdrop.imageBlur * k))
                .overlay(Color.black.opacity(backdrop.imageDim)).clipShape(shape)
        }
    }
}

private struct BackdropEdge: View {
    let backdrop: Backdrop
    let theme: Theme
    let k: Double

    var body: some View {
        if backdrop.shape != .none {
            let shape = Outline(shape: backdrop.shape, radius: backdrop.cornerRadius * k, corners: backdrop.corners)
            ZStack {
                if backdrop.edge > 0 {
                    shape.strokeBorder(LinearGradient(colors: [.white.opacity(backdrop.edge * 1.6), .white.opacity(backdrop.edge * 0.4)], startPoint: .top, endPoint: .bottom), lineWidth: max(0.5, 0.8 * k))
                }
                if backdrop.borderWidth > 0 {
                    shape.strokeBorder(backdrop.border.color(theme), lineWidth: backdrop.borderWidth * k)
                }
            }
        }
    }
}

extension LinearGradient {
    /// 0 goes down, 90 to the right; 45 from corner to corner.
    init(colors: [Color], angle: Double) {
        let a = angle * .pi / 180, x = sin(a), y = cos(a), reach = 0.5 / max(abs(x), abs(y))
        self.init(colors: colors, startPoint: UnitPoint(x: 0.5 - x * reach, y: 0.5 - y * reach), endPoint: UnitPoint(x: 0.5 + x * reach, y: 0.5 + y * reach))
    }
}

/// Blurs what is behind the widget.
struct Glass: NSViewRepresentable {
    let outline: Outline
    let dark: Bool
    let behindWindow: Bool
    /// Turned inside a larger rectangle.
    var inner: CGSize?
    var degrees = 0.0

    final class GlassView: NSVisualEffectView {
        var outline = Outline(shape: .rounded, radius: 0) { didSet { if outline != oldValue { updateMask() } } }
        var turn: (inner: CGSize?, degrees: Double) = (nil, 0) { didSet { if turn != oldValue { updateMask() } } }
        private var maskedSize = CGSize.zero

        override func layout() {
            super.layout()
            if bounds.size != maskedSize { updateMask() }
        }

        private func updateMask() {
            maskedSize = bounds.size
            guard bounds.width > 0, bounds.height > 0 else { return }
            let outline = outline, turn = turn
            maskImage = NSImage(size: bounds.size, flipped: false) { rect in
                NSColor.black.setFill()
                // Pictures count from the bottom, shapes from the top.
                let whole = turn.inner.map { CGRect(x: rect.midX - $0.width / 2, y: rect.midY - $0.height / 2, width: $0.width, height: $0.height) } ?? rect
                let around = CGAffineTransform(translationX: -rect.midX, y: -rect.midY).concatenating(CGAffineTransform(rotationAngle: turn.degrees * .pi / 180)).concatenating(CGAffineTransform(translationX: rect.midX, y: rect.midY))
                outline.path(in: whole).applying(turn.degrees == 0 ? .identity : around).applying(CGAffineTransform(scaleX: 1, y: -1).concatenating(CGAffineTransform(translationX: 0, y: rect.height))).fillInContext()
                return true
            }
        }
    }

    func makeNSView(context: Context) -> GlassView {
        let view = GlassView()
        view.state = .active
        view.material = .hudWindow
        return view
    }

    func updateNSView(_ view: GlassView, context: Context) {
        view.blendingMode = behindWindow ? .behindWindow : .withinWindow
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        view.outline = outline
        view.turn = (inner, degrees)
    }
}

private extension Path {
    func fillInContext() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.addPath(cgPath)
        context.fillPath()
    }
}

// MARK: - Elements

private struct ElementView: View {
    let element: Element
    let theme: Theme
    let k: Double
    let stage: Stage
    /// The shape of the widget, for a part that fills it completely.
    let outline: Outline?
    private var sample: Bool { stage == .sample }

    private var color: Color { element.color.color(theme) }
    private var color2: Color { element.color2.color(theme) }
    private var paint: LinearGradient {
        LinearGradient(colors: [color, element.gradient ? color2 : color], angle: element.angle)
    }

    private var color3: Color? { element.color3?.color(theme) }
    private var border: Color { element.border.color(theme) }
    private var rounded: Outline { outline ?? Outline(shape: element.ellipse ? .capsule : .rounded, radius: element.cornerRadius * k) }

    var body: some View {
        switch element.kind {
        case .time:
            clock(seconds: element.seconds) { words(Formats.time($0, element)) }
        case .date:
            clock(seconds: false) { words(Formats.date($0, element)) }
        case .analogClock:
            clock(seconds: element.seconds) { AnalogClock(date: $0, element: element, color: color, color2: color2, dial: color3 ?? color) }
        case .calendar:
            clock(seconds: false) { MonthView(date: $0, element: element, color: color, color2: color2, soft: color3, k: k) }
        case .stat:
            clock(seconds: false) { now in
                Watch(SystemStats.shared) { StatView(element: element, color: color, color2: color2, empty: color3 ?? color2, k: k, reading: $0.reading(element.stat, now: now, sample: sample), graph: element.drawn == .graph ? $0.graph(element.stat, sample: sample) : []) }
            }
        case .weather:
            clock(seconds: false) { now in Watch(Weather.shared) { weather(sample ? .sample : $0.current, now) } }
        case .agenda:
            clock(seconds: false) { now in AgendaView(agenda: .shared, sample: sample, live: stage == .desktop, now: now, element: element, color: color, color2: color2, soft: color3 ?? color.opacity(0.65), k: k) }
        case .countdown:
            clock(seconds: false) { words(Countdown.text(element, now: $0)) }
        case .moon:
            clock(seconds: false) { now in
                if element.moon == .name { words(Moon(now).text(element), lines: element.showsNext ? 2 : 1) } else { MoonView(moon: Moon(now), color: color, color2: color2) }
            }
        case .phrase:
            clock(seconds: false) { words(Phrases.text(element, $0), lines: element.phrase == .greeting ? 1 : nil) }
        case .text:
            // Empty text would be impossible to find again in the editor.
            if element.text.isEmpty, stage == .canvas { words(L("Text"), lines: nil).opacity(0.4) } else { words(element.text, lines: nil) }
        case .image:
            picture
        case .symbol:
            Image(systemName: element.symbol).resizable().scaledToFit().foregroundStyle(paint)
        case .shape:
            if element.ellipse, outline == nil {
                Ellipse().fill(paint).overlay(Ellipse().strokeBorder(border, lineWidth: element.borderWidth * k))
            } else {
                rounded.fill(paint).overlay(rounded.strokeBorder(border, lineWidth: element.borderWidth * k))
            }
        case .gradient:
            if stage == .desktop || stage == .canvas {
                MovingGradient(colours: [color, color2], seconds: element.duration, radius: outline == nil ? element.cornerRadius * k : 0, ellipse: outline == nil && element.ellipse)
                    .clipShape(outline ?? Outline(shape: .rounded, radius: 0))
            } else {
                rounded.fill(LinearGradient(colors: [color, color2], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        case .plant:
            clock(seconds: false) { now in
                Watch(Live.shared) { live in
                    let habits = live.contents.habits.values
                    PlantView(element: element, color: color, color2: color2, pot: color3 ?? Color(hex: "#C9764FFF"), growth: sample ? 1 : Plant.growth(habits, now: Live.habitDay(now)), isThirsty: !sample && Plant.isThirsty(habits, now: Live.habitDay(now)))
                }
            }
        case .music where element.song.isText:
            Watch(Music.shared) { words($0.text(element, stage), lines: max(1, min(4, Int(element.height / (element.fontSize * 1.15)))), least: 0.65) }
        case .music where element.song != .all:
            SongPartView(music: .shared, element: element, color: color, color2: color2, empty: color3 ?? color2, shape: rounded, border: border, k: k, stage: stage).allowsHitTesting(stage == .desktop)
        case .button, .note, .timer, .habit, .todo, .wheel, .palette, .music, .files, .clipboard, .pet, .game, .folder:
            InteractiveView(element: element, color: color, color2: color2, color3: color3, k: k, stage: stage)
        }
    }

    @ViewBuilder private func weather(_ forecast: Forecast?, _ now: Date) -> some View {
        switch element.weather {
        case .symbol:
            if element.natural, let forecast {
                WeatherSymbol(code: forecast.code, isDay: forecast.isDay, cloud: color)
            } else {
                Image(systemName: forecast.map { Forecast.symbol($0.code, day: $0.isDay) } ?? "cloud").resizable().scaledToFit().foregroundStyle(paint)
            }
        case .sunPath:
            // In a picture of the widget it is always a nice moment of the day.
            let path = forecast.flatMap { SunPath($0.days, now: sample ? ($0.days.first?.sunrise ?? now).addingTimeInterval(9 * 3600) : now) }
            SunPathView(path: path, now: now, element: element, color: color, color2: color2, shape: outline ?? Outline(shape: .rounded, radius: element.cornerRadius * k))
        case .forecast:
            ForecastView(forecast: forecast, now: now, element: element, color: color, color2: color2, soft: color3 ?? color.opacity(0.65))
        default:
            words(forecast?.text(element.weather, now: now) ?? (element.weather == .place ? AppSettings.shared.values.place?.name : nil) ?? "–")
        }
    }

    @ViewBuilder private func clock<Content: View>(seconds: Bool, @ViewBuilder _ content: @escaping (Date) -> Content) -> some View {
        if seconds {
            // Starts at a whole second, so it ticks together with the menu bar.
            EverySecond(from: Date(timeIntervalSinceReferenceDate: 0)) { content($0) }
        } else {
            TimelineView(.everyMinute) { content($0.date) }
        }
    }

    private func words(_ text: String, lines: Int? = 1, least: Double = 0.2) -> some View {
        let text = element.kind == .text ? text : element.before + text + element.after
        return Text(element.uppercase ? text.uppercased() : text)
            .font(Fonts.font(element, k))
            .monospacedDigit()
            .kerning(element.spacing * k)
            .lineSpacing(element.lineSpacing * k)
            .foregroundStyle(paint)
            .multilineTextAlignment(element.align.text)
            .lineLimit(lines)
            .minimumScaleFactor(least)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: element.align.alignment)
    }

    @ViewBuilder private var picture: some View {
        let shape = rounded
        if !element.photos.isEmpty {
            PhotoView(element: element, shape: shape, border: border, k: k, stage: stage)
        } else if sample {
            SampleLandscape().clipShape(shape).overlay(shape.strokeBorder(border, lineWidth: element.borderWidth * k))
                .overlay(alignment: .topTrailing) {
                    // What makes this one different from an ordinary photo.
                    if !element.text.isEmpty {
                        Text(element.text).font(.system(size: 17 * k, weight: .bold)).foregroundColor(.white).padding(.horizontal, 10 * k).padding(.vertical, 4 * k)
                            .background(Capsule().fill(Color.black.opacity(0.6))).padding(14 * k)
                    }
                }
        } else {
            shape.fill(color.opacity(0.12)).overlay(
                Image(systemName: "photo").font(.system(size: min(element.width, element.height) * k * 0.3)).foregroundColor(color.opacity(0.6))
            )
        }
    }
}

private struct AnalogClock: View {
    let date: Date
    let element: Element
    let color: Color, color2: Color, dial: Color

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height), radius = side / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = Formats.zone(element)
            let now = calendar.dateComponents([.hour, .minute, .second], from: date)
            let second = Double(now.second ?? 0), minute = Double(now.minute ?? 0), hour = Double(now.hour ?? 0)

            func line(_ turn: Double, from: Double, to: Double, width: Double, _ paint: Color) {
                let angle = turn * 2 * .pi - .pi / 2
                var path = Path()
                path.move(to: CGPoint(x: center.x + cos(angle) * radius * from, y: center.y + sin(angle) * radius * from))
                path.addLine(to: CGPoint(x: center.x + cos(angle) * radius * to, y: center.y + sin(angle) * radius * to))
                context.stroke(path, with: .color(paint), style: StrokeStyle(lineWidth: width * radius, lineCap: .round))
            }
            if element.face == .numbers {
                for hour in 1...12 {
                    let angle = Double(hour) / 12 * 2 * .pi - .pi / 2
                    let text = Text("\(hour)").font(Fonts.font(element, 1, size: radius * 0.24)).foregroundColor(dial)
                    context.draw(text, at: CGPoint(x: center.x + cos(angle) * radius * 0.8, y: center.y + sin(angle) * radius * 0.8))
                }
            }
            for tick in 0..<60 where element.face == .ticks || element.face == .hours && tick % 5 == 0 {
                let big = tick % 5 == 0
                line(Double(tick) / 60, from: big ? 0.87 : 0.94, to: 0.96, width: big ? 0.03 : 0.012, dial.opacity(big ? 0.9 : 0.35))
            }
            line((hour.truncatingRemainder(dividingBy: 12) + minute / 60) / 12, from: 0, to: 0.52, width: 0.075 * element.handWidth, color)
            line((minute + (element.seconds ? second / 60 : 0)) / 60, from: 0, to: 0.78, width: 0.05 * element.handWidth, color)
            if element.seconds { line(second / 60, from: -0.16, to: 0.86, width: 0.018 * element.handWidth, color2) }
            let dot = radius * 0.06 * max(1, element.handWidth)
            context.fill(Path(ellipseIn: CGRect(x: center.x - dot, y: center.y - dot, width: dot * 2, height: dot * 2)), with: .color(color2))
        }
    }
}

private struct MonthView: View {
    let date: Date
    let element: Element
    let color: Color, color2: Color, soft: Color?
    let k: Double

    private var calendar: Calendar {
        var calendar = Calendar.current
        if element.weekStart != .system { calendar.firstWeekday = element.weekStart == .monday ? 2 : 1 }
        return calendar
    }

    var body: some View {
        let month = Month(date, calendar: calendar), extra = element.showsWeekNumbers ? 1 : 0
        let row = element.height * k / Double(month.weeks.count + (element.showsTitle ? 1 : 0) + (element.showsWeekdays ? 1 : 0))
        let column = element.width * k / Double(7 + extra)
        let size = min(row * 0.6, column * 0.5)
        VStack(spacing: 0) {
            if element.showsTitle {
                Text(element.uppercase ? month.title.uppercased() : month.title)
                    .font(Fonts.font(element, 1, size: size * 1.15, bolder: true)).foregroundColor(color2)
                    .frame(width: element.width * k - column * 0.3, height: row, alignment: .leading)
            }
            if element.showsWeekdays {
                HStack(spacing: 0) {
                    if extra > 0 { Color.clear.frame(width: column, height: row) }
                    ForEach(0..<7, id: \.self) { small(month.weekdays[$0], size).frame(width: column, height: row) }
                }
            }
            ForEach(month.weeks.indices, id: \.self) { week in
                HStack(spacing: 0) {
                    if extra > 0 { small("\(month.weekNumbers[week])", size * 0.9).frame(width: column, height: row) }
                    ForEach(0..<7, id: \.self) { day in
                        let number = month.weeks[week][day]
                        cell(number, today: month.today, size, column, row).opacity(element.fadesWeekend && month.weekend.contains(day) && number != month.today ? 0.5 : 1)
                    }
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }

    private func small(_ text: String, _ size: Double) -> some View {
        Text(text).font(Fonts.font(element, 1, size: size * 0.85)).foregroundColor(soft ?? color.opacity(0.55))
    }

    private func cell(_ number: Int, today: Int, _ size: Double, _ column: Double, _ row: Double) -> some View {
        let isToday = number == today, isFilled = element.todayMark == .circle || element.todayMark == .square, box = min(column, row) * 0.98
        let paint = !isToday ? color : isFilled ? Color(nsColor: NSColor(color2).luminance > 0.55 ? .black : .white) : color2
        return Text(number > 0 ? "\(number)" : "")
            .font(Fonts.font(element, 1, size: size, bolder: isToday))
            .foregroundColor(paint)
            .frame(width: column, height: row)
            .background {
                if isToday {
                    switch element.todayMark {
                    case .circle: Circle().fill(color2).frame(width: box)
                    case .square: RoundedRectangle(cornerRadius: box * 0.28, style: .continuous).fill(color2).frame(width: box, height: box)
                    case .ring: Circle().strokeBorder(color2, lineWidth: max(1, box * 0.08)).frame(width: box)
                    case .colour: EmptyView()
                    }
                }
            }
    }
}

/// The days of one month in rows of a week; 0 is an empty place.
struct Month {
    let title: String
    let weekdays: [String]
    let weeks: [[Int]]
    let today: Int
    /// The columns of the weekend.
    let weekend: Set<Int>
    let weekNumbers: [Int]

    init(_ date: Date, calendar: Calendar = .current) {
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
        let empty = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        var days = Array(repeating: 0, count: empty) + Array(1...count)
        while days.count % 7 != 0 { days.append(0) }
        weeks = stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<$0 + 7]) }
        today = calendar.component(.day, from: date)
        weekNumbers = weeks.map { week in
            let day = week.first { $0 > 0 } ?? 1
            return calendar.component(.weekOfYear, from: calendar.date(byAdding: .day, value: day - 1, to: first) ?? first)
        }
        weekend = Set((0..<7).filter { [1, 7].contains(($0 + calendar.firstWeekday - 1) % 7 + 1) })
        let names = Formats.formatter("LLLL").veryShortStandaloneWeekdaySymbols ?? []
        weekdays = (0..<7).map { names.isEmpty ? "" : names[($0 + calendar.firstWeekday - 1) % 7] }
        let month = Formats.formatter("LLLL").string(from: date)
        title = month.prefix(1).uppercased() + month.dropFirst()
    }
}

/// Draws again when the object changes.
struct Watch<Object: ObservableObject, Content: View>: View {
    @ObservedObject private var object: Object
    private let content: (Object) -> Content

    init(_ object: Object, @ViewBuilder content: @escaping (Object) -> Content) {
        self.object = object
        self.content = content
    }

    var body: some View { content(object) }
}

private struct ForecastView: View {
    let forecast: Forecast?
    let now: Date
    let element: Element
    let color: Color, color2: Color, soft: Color

    var body: some View {
        GeometryReader { space in
            let days = Array((forecast?.days ?? []).filter { $0.date > now }.prefix(element.dayCount)), lines = 6.2 - (element.showsLow ? 0 : 1.45) + (element.showsRain ? 1.45 : 0)
            let size = min(space.size.height / lines, space.size.width / Double(element.dayCount) / 2.6)
            if days.isEmpty {
                Text("–").font(Fonts.font(element, 1, size: size)).foregroundColor(color).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    ForEach(days.indices, id: \.self) { index in
                        let day = days[index]
                        VStack(spacing: size * 0.35) {
                            let name = Formats.formatter("EEE", zone: TimeZone(secondsFromGMT: forecast?.offset ?? 0) ?? .current).string(from: day.date)
                            Text(element.uppercase ? name.uppercased() : name).font(Fonts.font(element, 1, size: size * 0.9)).foregroundColor(soft)
                            Group {
                                if element.natural { WeatherSymbol(code: day.code, isDay: true, cloud: color) } else { Image(systemName: Forecast.symbol(day.code)).resizable().scaledToFit().foregroundColor(color2) }
                            }
                            .frame(height: size * 1.4)
                            Text(Forecast.degrees(day.high)).font(Fonts.font(element, 1, size: size, bolder: true)).foregroundColor(color)
                            if element.showsLow { Text(Forecast.degrees(day.low)).font(Fonts.font(element, 1, size: size * 0.9)).foregroundColor(soft) }
                            if element.showsRain { Text(day.rain.map { "\($0)%" } ?? "–").font(Fonts.font(element, 1, size: size * 0.9)).foregroundColor(Color(hex: "#4AA8FF")) }
                        }
                        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }
}

/// The colours people expect: a yellow sun, blue rain, and clouds in a colour that fits the widget.
private struct WeatherSymbol: View {
    let code: Int
    let isDay: Bool
    let color: Color

    init(code: Int, isDay: Bool, cloud: Color) {
        (self.code, self.isDay, color) = (code, isDay, cloud)
    }

    var body: some View {
        // A nearly black cloud would announce a storm.
        let cloud = NSColor(color).luminance < 0.3 ? Color(hex: "#98A2B3") : color
        let sun = Color(hex: "#FFB62E"), rain = Color(hex: "#4AA8FF"), image = Image(systemName: Forecast.symbol(code, day: isDay)).resizable().symbolRenderingMode(.palette).scaledToFit()
        switch code {
        case 0: if isDay { image.foregroundStyle(sun) } else { image.foregroundStyle(cloud, sun) }
        case 1, 2, 95...99: image.foregroundStyle(cloud, isDay || code > 2 ? sun : cloud.opacity(0.7), rain)
        case 51...86: image.foregroundStyle(cloud, rain)
        default: image.foregroundStyle(cloud, cloud.opacity(0.6))
        }
    }
}

struct MoonView: View {
    let moon: Moon
    let color: Color, color2: Color

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2, c = CGPoint(x: size.width / 2, y: size.height / 2)
            context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(color.opacity(0.16)))
            // The lit side: half a circle, and an edge that moves from one side to the other.
            let waxing = moon.phase < 0.5, side = waxing ? 1.0 : -1.0, edge = cos(moon.phase * 2 * .pi) * (waxing ? 1 : -1)
            var lit = Path()
            for step in 0...60 {
                let a = -Double.pi / 2 + Double.pi * Double(step) / 60, p = CGPoint(x: c.x + side * cos(a) * r, y: c.y + sin(a) * r)
                if step == 0 { lit.move(to: p) } else { lit.addLine(to: p) }
            }
            for step in 0...60 {
                let a = Double.pi / 2 - Double.pi * Double(step) / 60
                lit.addLine(to: CGPoint(x: c.x + cos(a) * r * edge, y: c.y + sin(a) * r))
            }
            context.fill(lit, with: .linearGradient(Gradient(colors: [color, color2]), startPoint: CGPoint(x: c.x - r, y: c.y - r), endPoint: CGPoint(x: c.x + r, y: c.y + r * 2.4)))
            // The dark plains, roughly where they are for someone in the north.
            var plains = context
            plains.clip(to: lit)
            plains.addFilter(.blur(radius: r * 0.035))
            for (x, y, wide, high) in [(-0.38, -0.42, 0.5, 0.42), (0.12, -0.38, 0.38, 0.34), (0.32, -0.1, 0.4, 0.34), (0.68, -0.3, 0.2, 0.26), (-0.62, 0.02, 0.42, 0.62),
                                       (-0.3, 0.36, 0.34, 0.28), (0.58, 0.14, 0.24, 0.3), (0.05, 0.68, 0.12, 0.12), (-0.18, 0.05, 0.16, 0.14)] {
                plains.fill(Path(ellipseIn: CGRect(x: c.x + (x - wide / 2) * r, y: c.y + (y - high / 2) * r, width: wide * r, height: high * r)), with: .color(.black.opacity(0.13)))
            }
        }
    }
}

private struct AgendaView: View {
    @ObservedObject var agenda: Agenda
    let sample: Bool, live: Bool
    let now: Date
    let element: Element
    let color: Color, color2: Color, soft: Color
    let k: Double

    var body: some View {
        let refused = !sample && agenda.refused.contains(element.reminders ? .reminder : .event)
        let items = sample ? (element.reminders ? Agenda.sampleReminders : Agenda.sample) : Agenda.shown(element.reminders ? agenda.reminders : agenda.events, now: now, without: element.hiddenCalendars)
        let size = element.fontSize * k, row = size * (element.reminders || !element.showsWhen ? 1.75 : 2.7) * element.rowSpace, room = max(1, Int(element.height * k / row))
        VStack(alignment: .leading, spacing: 0) {
            if element.reminders, !refused, element.canAdd || live {
                TickList(items: items, row: row, live: live, newest: agenda.newest, adder: element.canAdd ? AddLine(title: L("Add a reminder"), start: 0.85, element: element, color: color, color2: color2, k: k, live: live) { agenda.add($0, to: element.newList, without: element.hiddenCalendars) } : nil) { line($0, size) }
                    .overlay(alignment: .topLeading) { if items.isEmpty, !element.canAdd { Text(L("Nothing to do")).font(Fonts.font(element, k)).foregroundColor(soft) } }
            } else if refused || items.isEmpty {
                Text(refused ? L("No access yet. Click this part in the editor.") : element.reminders ? L("Nothing to do") : L("No appointments"))
                    .font(Fonts.font(element, k)).foregroundColor(soft)
            } else {
                ForEach(items.prefix(room).indices, id: \.self) { index in line(items[index], size).frame(height: row) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func line(_ item: Agenda.Item, _ size: Double) -> some View {
        if element.reminders {
            let isDone = agenda.ticked.contains(item.id) && !item.id.isEmpty
            // The words as well as the circle: that is what people click.
            Button { agenda.tick(item.id) } label: {
                HStack(spacing: size * 0.55) {
                    Circle().stroke(color2, lineWidth: max(1, size * 0.11)).background(Circle().fill(color2.opacity(isDone ? 1 : 0)).padding(isDone ? size * 0.17 : 0)).frame(width: size * 0.85, height: size * 0.85)
                    Text(item.title).font(Fonts.font(element, k)).foregroundColor(color).strikethrough(isDone).lineLimit(1)
                }
                .padding(.vertical, size * 0.3).contentShape(Rectangle())
            }
            .buttonStyle(.plain).allowsHitTesting(live).accessibilityLabel(L("Tick off “%@”", item.title)).accessibilityAddTraits(isDone ? .isSelected : [])
        } else {
            HStack(spacing: size * 0.55) {
                Capsule().fill(Color(hex: item.colour)).frame(width: max(2, size * 0.22)).padding(.vertical, size * 0.25)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title).font(Fonts.font(element, k)).foregroundColor(color)
                    if element.showsWhen { Text(when(item)).font(Fonts.font(element, k, size: element.fontSize * 0.82)).foregroundColor(soft) }
                }
                .lineLimit(1)
            }
        }
    }

    private func when(_ item: Agenda.Item) -> String {
        guard let date = item.date else { return "" }
        let calendar = Calendar.current
        // Something that lasts several days may have started before today.
        let day = date <= now || calendar.isDate(date, inSameDayAs: now) ? L("Today")
            : calendar.date(byAdding: .day, value: 1, to: now).map { calendar.isDate(date, inSameDayAs: $0) } == true ? L("Tomorrow") : Formats.formatter("EEEdMMM", template: true).string(from: date)
        return item.isAllDay ? day : "\(day), \(Formats.formatter("jmm", template: true).string(from: date))"
    }
}

private struct StatView: View {
    let element: Element
    let color: Color, color2: Color, empty: Color
    let k: Double
    let reading: (part: Double?, text: String)
    var graph: [Double] = []

    var body: some View {
        let value = reading.part, text = element.before + reading.text + element.after
        let line = element.lineWidth * k
        switch element.drawn {
        case .graph: GraphView(element: element, color: color, color2: color2, k: k, values: graph, text: text)
        case .text:
            label(text).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: element.align.alignment)
        case .ring:
            ZStack {
                // An open ring leaves out the bottom quarter.
                let whole = element.openRing ? 0.75 : 1, style = StrokeStyle(lineWidth: line, lineCap: element.roundEnds ? .round : .butt)
                Group {
                    Circle().trim(from: 0, to: whole).stroke(empty.opacity(element.trackOpacity), style: style)
                    Circle().trim(from: 0, to: whole * min(1, value ?? 0)).stroke(color2, style: style)
                }
                .rotationEffect(.degrees(element.openRing ? 135 : -90))
                if element.showsValue { label(text).padding(line) }
            }
            .padding(line / 2)
        case .bar:
            GeometryReader { space in
                let shape = RoundedRectangle(cornerRadius: element.roundEnds ? 10_000 : min(2 * k, space.size.height / 4))
                if element.segments > 1 {
                    HStack(spacing: max(1, min(3 * k, space.size.width / Double(element.segments) * 0.25))) {
                        ForEach(0..<element.segments, id: \.self) { index in
                            let full = min(max((value ?? 0) * Double(element.segments) - Double(index), 0), 1)
                            shape.fill(empty.opacity(element.trackOpacity)).overlay(shape.fill(color2.opacity(full)))
                        }
                    }
                } else {
                    ZStack(alignment: .leading) {
                        shape.fill(empty.opacity(element.trackOpacity))
                        shape.fill(color2).frame(width: max(min(space.size.height, space.size.width), space.size.width * min(1, value ?? 0)))
                            .opacity(value == nil ? 0 : 1)
                    }
                }
            }
            // A bar stays a bar, also in a square box.
            .frame(maxHeight: max(6 * k, element.width * 0.14 * k)).frame(maxHeight: .infinity)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Fonts.font(element, k)).monospacedDigit().foregroundColor(color).lineLimit(1).minimumScaleFactor(0.2)
    }
}

/// The last two minutes as a line, with the newest on the right.
private struct GraphView: View {
    let element: Element
    let color: Color, color2: Color
    let k: Double
    let values: [Double]
    let text: String

    var body: some View {
        let size = element.fontSize * k, top = element.showsValue ? size * 1.45 : 0
        ZStack(alignment: .topLeading) {
            Canvas { context, whole in
                let line = min(element.lineWidth * k, whole.height / 6), area = CGRect(x: line / 2, y: line / 2 + top, width: whole.width - line, height: max(1, whole.height - line - top)), step = area.width / Double(SystemStats.moments - 1)
                guard values.count > 1 else {
                    // Nothing measured yet: a quiet line instead of an empty place.
                    let path = Path { $0.move(to: CGPoint(x: area.minX, y: area.maxY)); $0.addLine(to: CGPoint(x: area.maxX, y: area.maxY)) }
                    return context.stroke(path, with: .color(color2.opacity(0.35)), style: StrokeStyle(lineWidth: line, lineCap: .round))
                }
                let points = values.enumerated().map { CGPoint(x: area.maxX - Double(values.count - 1 - $0) * step, y: area.maxY - $1 * area.height) }
                var path = Path()
                path.move(to: points[0])
                // Halfway between two points, so there are no sharp corners and no peaks that were not measured.
                for (a, b) in zip(points, points.dropFirst()) { let x = (a.x + b.x) / 2; path.addCurve(to: b, control1: CGPoint(x: x, y: a.y), control2: CGPoint(x: x, y: b.y)) }
                var below = path
                below.addLine(to: CGPoint(x: points[points.count - 1].x, y: whole.height))
                below.addLine(to: CGPoint(x: points[0].x, y: whole.height))
                below.closeSubpath()
                context.fill(below, with: .linearGradient(Gradient(colors: [color2.opacity(element.trackOpacity * 1.6), color2.opacity(element.trackOpacity * 0.2)]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: whole.height)))
                context.stroke(path, with: .color(color2), style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
            }
            if element.showsValue { Text(text).font(Fonts.font(element, k)).monospacedDigit().foregroundColor(color).lineLimit(1).minimumScaleFactor(0.4).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}

// MARK: - Text

enum Fonts {
    /// Without the ones that only have pictures or miss our letters: those would show empty boxes.
    static let families = NSFontManager.shared.availableFontFamilies.filter { family in
        guard !family.hasPrefix("."), let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 12) else { return false }
        return !font.fontDescriptor.symbolicTraits.contains(.classSymbolic) && "aZ09é:%".unicodeScalars.allSatisfy(font.coveredCharacterSet.contains)
    }
    static let designs = ["system", "rounded", "serif", "mono"]
    static let weights: [Font.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]

    static func title(_ font: String) -> String {
        switch font {
        case "system": return L("Standard")
        case "rounded": return L("Rounded")
        case "serif": return L("Book")
        case "mono": return L("Typewriter")
        default: return font
        }
    }

    /// The same font for measuring.
    static func measure(_ element: Element, _ size: Double) -> NSFont {
        let values: [NSFont.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
        let index = min(max(element.weight, 0), values.count - 1), system = NSFont.systemFont(ofSize: size, weight: values[index])
        let design: NSFontDescriptor.SystemDesign? = ["system": .default, "rounded": .rounded, "serif": .serif, "mono": .monospaced][element.font]
        if let design { return system.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? system }
        return NSFontManager.shared.font(withFamily: element.font, traits: index > 5 ? .boldFontMask : [], weight: [1, 2, 3, 5, 6, 8, 9, 11, 13][index], size: size) ?? system
    }

    static func font(_ element: Element, _ k: Double, size: Double? = nil, bolder: Bool = false) -> Font {
        let size = (size ?? element.fontSize) * k
        let weight = weights[min(max(element.weight + (bolder ? 2 : 0), 0), weights.count - 1)]
        var font: Font
        switch element.font {
        case "system": font = .system(size: size, design: .default)
        case "rounded": font = .system(size: size, design: .rounded)
        case "serif": font = .system(size: size, design: .serif)
        case "mono": font = .system(size: size, design: .monospaced)
        default: font = .custom(element.font, fixedSize: size)
        }
        font = font.weight(weight)
        guard element.italic else { return font }
        return hasItalic(element.font) ? font.italic() : slanted(element, size, bolder)
    }

    private static var italics: [String: Bool] = [:], single: [String: Bool] = [:]

    /// The rounded letters of macOS, and quite some other fonts, have no slanted version.
    static func hasItalic(_ font: String) -> Bool {
        if designs.contains(font) { return font != "rounded" }
        if let known = italics[font] { return known }
        let found = (NSFontManager.shared.availableMembers(ofFontFamily: font) ?? []).contains { ($0.last as? NSNumber).map { NSFontTraitMask(rawValue: $0.uintValue).contains(.italicFontMask) } ?? false }
        italics[font] = found
        return found
    }

    static func hasOneWeight(_ font: String) -> Bool {
        if designs.contains(font) { return false }
        if let known = single[font] { return known }
        let weights = Set((NSFontManager.shared.availableMembers(ofFontFamily: font) ?? []).compactMap { $0.count > 2 ? ($0[2] as? NSNumber)?.intValue : nil })
        single[font] = weights.count < 2
        return weights.count < 2
    }

    /// Those are made slanted here.
    private static func slanted(_ element: Element, _ size: Double, _ bolder: Bool) -> Font {
        var heavier = element
        if bolder { heavier.weight = min(element.weight + 2, weights.count - 1) }
        var slant = CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)
        return Font(CTFontCreateCopyWithAttributes(measure(heavier, size) as CTFont, size, &slant, nil))
    }
}

enum Formats {
    /// Also used as the order of the menu in the editor.
    static let dates = ["EEEEdMMMM", "EEEE", "EEE", "d", "dMMMM", "dMMM", "MMMM", "MMM", "y", "dMMMMy", "yMd", "w"]
    private static var cache: [String: DateFormatter] = [:]

    static func zone(_ element: Element) -> TimeZone { TimeZone(identifier: element.timeZone) ?? .autoupdatingCurrent }

    static func formatter(_ format: String, template: Bool = false, zone: TimeZone = .autoupdatingCurrent) -> DateFormatter {
        let key = "\(format)|\(template)|\(zone.identifier)"
        if let found = cache[key] { return found }
        let new = DateFormatter()
        // "j" is the hour as set on the Mac (12 or 24), which another language would lose.
        new.locale = format.hasPrefix("j") ? .autoupdatingCurrent : locale
        new.timeZone = zone
        if template { new.setLocalizedDateFormatFromTemplate(format) } else { new.dateFormat = format }
        cache[key] = new
        return new
    }

    /// The language of the app, in the region of the Mac.
    private static var locale: Locale {
        guard let language = Translations.chosen else { return .autoupdatingCurrent }
        return Locale(identifier: "\(language)_\(Locale.current.region?.identifier ?? "NL")")
    }
    /// The region, language or time zone of the Mac was changed.
    static func reset() { cache.removeAll() }

    static func time(_ date: Date, _ element: Element) -> String {
        // Hours or minutes on their own, for clocks with the parts below each other.
        if element.part == .minutes { return formatter("mm", zone: zone(element)).string(from: date) }
        if element.part == .hours {
            let isShort = element.hours == .h12 || element.hours == .system && DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .autoupdatingCurrent)?.contains("a") == true
            return formatter(isShort ? "hh" : "HH", zone: zone(element)).string(from: date)
        }
        let end = element.seconds ? ":ss" : ""
        switch element.hours {
        case .h24: return formatter("HH:mm" + end, zone: zone(element)).string(from: date)
        case .h12: return formatter("h:mm" + end, zone: zone(element)).string(from: date)
        case .system: return formatter(element.seconds ? "jmmss" : "jmm", template: true, zone: zone(element)).string(from: date)
        }
    }

    static func date(_ date: Date, _ element: Element) -> String {
        if element.dateFormat == "custom" { return element.pattern.isEmpty ? "" : formatter(element.pattern, zone: zone(element)).string(from: date) }
        if element.dateFormat == "w" { return L("Week %@", formatter("w", zone: zone(element)).string(from: date)) }
        return formatter(element.dateFormat, template: true, zone: zone(element)).string(from: date)
    }
}
