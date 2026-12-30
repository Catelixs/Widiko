import SwiftUI

// Freedom without accidents: every setting has a range that suits this widget, the parts move along when
// the widget changes, and everything can go back to how it was designed.

// MARK: - Changing the size or shape of a widget

extension Element {
    /// Fills its box as a circle, so the corners of the box do not matter.
    var isRound: Bool {
        switch kind {
        case .analogClock, .wheel, .timer: return true
        case .moon: return moon == .picture
        case .stat: return drawn == .ring
        case .shape, .image, .gradient: return ellipse
        default: return false
        }
    }

    /// Letters, lines and everything else that is not the box itself.
    fileprivate mutating func scaleDetails(_ s: Double) {
        fontSize *= s; spacing *= s; lineSpacing *= s; lineWidth *= s; cornerRadius *= s
        borderWidth *= s; shadowSize *= s; boxRadius *= s; boxPadding *= s; blur *= s
    }
}

extension Widget {
    /// A photo or colour below everything else: it takes the shape of the widget.
    func isCovered(by element: Element) -> Bool {
        ([.image, .shape, .gradient].contains(element.kind) || element.isSky) && element.rotation == 0
            && element.frame.insetBy(dx: -1, dy: -1).contains(CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// The parts follow the new size, and the letters grow or shrink with them.
    func resized(width newWidth: Double, height newHeight: Double) -> Widget {
        guard newWidth != width || newHeight != height else { return self }
        var new = self
        new.scaleParts(1 / inset)
        new.inset = 1
        let original = Presets.original(self), a = (original?.width ?? 1) / (original?.height ?? 1)
        // Only depends on the size, not on the way there: back to the old size gives the old widget.
        let s = min(newWidth, newHeight * a) / min(width, height * a), x = newWidth / width, y = newHeight / height
        for index in new.elements.indices {
            let old = new.elements[index].frame
            var frame = CGRect(x: old.minX * x, y: old.minY * y, width: old.width * x, height: old.height * y)
            // A circle stays a circle.
            if new.elements[index].ellipse, abs(old.width - old.height) < 0.5, !isCovered(by: elements[index]) {
                let side = min(old.width, old.height) * s
                frame = CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
            }
            new.elements[index].frame = frame
            new.elements[index].scaleDetails(s)
        }
        (new.width, new.height) = (newWidth, newHeight)
        new.fitShape()
        return new
    }

    /// Everything moves inwards when round or cut corners would take a piece off.
    mutating func fitShape() {
        var free = self
        free.scaleParts(1 / inset)
        let fit = free.room()
        guard abs(fit - inset) > 0.001 else { return }
        free.scaleParts(fit)
        free.inset = fit
        self = free
    }

    /// How large the parts can be, from 0.5 to 1, to stay inside the outline.
    private func room() -> Double {
        guard backdrop.shape != .none else { return 1 }
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        // A few points of tolerance: letters never fill their box up to the corner.
        let path = Outline(shape: backdrop.shape, radius: backdrop.cornerRadius, corners: backdrop.corners).path(in: whole.insetBy(dx: -3, dy: -3))
        let points = elements.filter { !isCovered(by: $0) && whole.contains($0.frame) }.flatMap { part -> [CGPoint] in
            let f = part.frame
            guard part.isRound else { return [CGPoint(x: f.minX, y: f.minY), CGPoint(x: f.maxX, y: f.minY), CGPoint(x: f.minX, y: f.maxY), CGPoint(x: f.maxX, y: f.maxY)] }
            // The button of a timer is in the corner of its box.
            let r = min(f.width, f.height) / 2, corner = part.kind == .timer ? [CGPoint(x: f.midX + r * 0.84, y: f.midY + r * 0.84)] : []
            return corner + (0..<12).map { let a = Double($0) * .pi / 6; return CGPoint(x: f.midX + cos(a) * r, y: f.midY + sin(a) * r) }
        }
        return stride(from: 1.0, through: 0.5, by: -0.02).first { s in
            points.allSatisfy { path.contains(CGPoint(x: width / 2 + ($0.x - width / 2) * s, y: height / 2 + ($0.y - height / 2) * s)) }
        } ?? 0.5
    }

    /// All parts smaller or larger around the middle.
    fileprivate mutating func scaleParts(_ s: Double) {
        guard s != 1 else { return }
        for index in elements.indices where !isCovered(by: elements[index]) {
            let old = elements[index].frame
            elements[index].frame = CGRect(x: width / 2 + (old.minX - width / 2) * s, y: height / 2 + (old.minY - height / 2) * s, width: old.width * s, height: old.height * s)
            elements[index].scaleDetails(s)
        }
    }

    // MARK: Going back

    /// How this widget was designed, in the size and shape it has now.
    var reference: Widget? {
        guard var new = Presets.original(self)?.resized(width: width, height: height) else { return nil }
        new.scaleParts(inset / new.inset)
        new.inset = inset
        return new
    }

    /// The design of one part, to go back to.
    func original(of element: Element, in reference: Widget?) -> Element {
        if let origin = element.origin {
            if let reference, reference.elements.indices.contains(origin), reference.elements[origin].kind == element.kind { return reference.elements[origin] }
        } else if let reference {
            // From before parts knew where they came from: the first text is the first text.
            let place = elements.filter { $0.kind == element.kind }.firstIndex { $0.id == element.id } ?? 0
            let same = reference.elements.filter { $0.kind == element.kind }
            if same.indices.contains(place) { return same[place] }
        }
        return Presets.fresh(element.kind, in: self)
    }
}

extension Element {
    /// This design, with what someone filled in themselves.
    func keepingContent(of mine: Element) -> Element {
        var new = self
        new.id = mine.id
        (new.text, new.image, new.target, new.action, new.symbol, new.usesFileIcon) = (mine.text, mine.image, mine.target, mine.action, mine.symbol, mine.usesFileIcon)
        new.hiddenCalendars = mine.hiddenCalendars
        (new.more, new.interval, new.shuffles) = (mine.more, mine.interval, mine.shuffles)
        (new.moment, new.yearly, new.timeZone, new.before, new.after) = (mine.moment, mine.yearly, mine.timeZone, mine.before, mine.after)
        return new
    }
}

extension Element {
    /// The same for the eye; numbers may differ a little after another size and back.
    func looksLike(_ other: Element) -> Bool {
        var mine = self
        for path: WritableKeyPath<Element, Double> in [\.x, \.y, \.width, \.height, \.fontSize, \.spacing, \.lineSpacing, \.lineWidth, \.cornerRadius, \.borderWidth, \.shadowSize, \.boxRadius, \.boxPadding, \.blur]
            where abs(mine[keyPath: path] - other[keyPath: path]) < 0.15 { mine[keyPath: path] = other[keyPath: path] }
        mine.origin = other.origin
        return mine == other
    }
}

extension Widget {
    func looksLike(_ other: Widget) -> Bool {
        var a = self, b = other
        (a.elements, b.elements, a.preset, b.preset) = ([], [], "", "")
        return a == b && elements.count == other.elements.count && zip(elements, other.elements).allSatisfy { $0.looksLike($1) }
    }
}

// MARK: - Ranges

/// What still looks right, for one part of one widget.
struct Limits {
    let element: Element
    let widget: Widget
    /// The design of this part: always within the range.
    let standard: Element

    private var side: Double { min(element.width, element.height) }

    private func range(_ low: Double, _ high: Double, _ path: KeyPath<Element, Double>) -> ClosedRange<Double> {
        let own = standard[keyPath: path], low = min(low, own)
        return low...max(high, own, low + 0.1)
    }

    var x: ClosedRange<Double> { range(0, widget.width - element.width, \.x) }
    var y: ClosedRange<Double> { range(0, widget.height - element.height, \.y) }
    var width: ClosedRange<Double> { range(min(12, widget.width / 4), widget.width, \.width) }
    var height: ClosedRange<Double> { range(standard.height < 4 ? 1 : min(8, widget.height / 4), widget.height, \.height) }
    var corner: ClosedRange<Double> { 0...max(1, side / 2) }
    var border: ClosedRange<Double> { range(0, max(1, side * 0.12), \.borderWidth) }
    var blur: ClosedRange<Double> { range(0, max(2, side * 0.12), \.blur) }
    var shadow: ClosedRange<Double> { range(0, max(3, min(14, side * 0.15)), \.shadowSize) }
    var boxRadius: ClosedRange<Double> { range(0, max(1, (side + element.boxPadding * 2) / 2), \.boxRadius) }
    /// Up to the edge of the widget.
    var boxPadding: ClosedRange<Double> {
        range(0, max(4, min(30, element.x, element.y, widget.width - element.x - element.width, widget.height - element.y - element.height)), \.boxPadding)
    }
    var spacing: ClosedRange<Double> { range(-0.06 * element.fontSize, 0.3 * element.fontSize, \.spacing) }
    var lineSpacing: ClosedRange<Double> { range(-0.15 * element.fontSize, 0.8 * element.fontSize, \.lineSpacing) }
    /// Hairlines disappear in small letters.
    var weight: ClosedRange<Double> { Double(min(standard.weight, element.fontSize < 16 ? 3 : element.fontSize < 32 ? 2 : 0))...Double(Fonts.weights.count - 1) }
    var lineWidth: ClosedRange<Double> {
        range(1, max(2, side * (element.kind == .timer ? 0.12 : element.isSong ? 0.5 : element.showsValue ? 0.17 : 0.4)), \.lineWidth)
    }
    var segments: ClosedRange<Double> { 0...Double(max(standard.segments, min(60, Int(element.width / 5)))) }
    var days: ClosedRange<Double> { 1...Double(max(standard.dayCount, min(7, Int(element.width / 28)))) }
    var rowSpace: ClosedRange<Double> { range(0.85, 1.8, \.rowSpace) }
    var hands: ClosedRange<Double> { range(0.5, 1.8, \.handWidth) }
    var icon: ClosedRange<Double> { range(0.4, 1.1, \.iconSize) }
    var fileIcon: ClosedRange<Double> { range(0.6, max(0.7, min(2.2, (element.height - element.fontSize * 1.7) / (element.fontSize * 3))), \.iconSize) }
    var swatch: ClosedRange<Double> { range(0.6, max(0.7, min(2, (element.height - element.fontSize * 2.6) / (element.fontSize * 2))), \.swatchSize) }

    /// A ring needs a square, a row of days needs width: what does not fit is grey.
    var tooLargeStyles: [StatStyle] { side >= 34 || element.drawn == .ring ? [] : [.ring] }
    var tooLargeWeather: [WeatherPart] {
        (element.weather == .forecast || element.width >= 110 && element.height >= 48 ? [] : [.forecast]) + (element.weather == .sunPath || element.width >= 60 && element.height >= 36 ? [] : [.sunPath])
    }
    var tooLargeSongs: [SongPart] { element.song == .all || element.width >= 110 && element.height >= 60 ? [] : [.all] }
    var canPutTextBeside: Bool { element.labelBeside || element.width >= element.height * 1.7 }

    /// The largest letters that fit in the box.
    var fontSize: ClosedRange<Double> {
        let e = element, inner: Double
        var high: Double
        switch e.kind {
        case .agenda: high = min(e.height / 2 / (e.reminders || !e.showsWhen ? 1.75 : 2.7) / e.rowSpace, e.width / 11)
        case .note: high = min(e.height / 3.5, e.width / 7)
        case .button: high = min(e.height * (e.labelBeside ? 0.6 : 0.26), Self.fitting(e.text, e, CGSize(width: e.labelBeside ? max(10, e.width - e.height) : e.width, height: e.height), lines: 1))
        case .todo: high = min(e.height / 2 / 1.75 / e.rowSpace, e.width / 11)
        case .habit: high = min(e.height / 1.5, e.width / 13)
        case .wheel: high = side * 0.11
        case .palette: high = min(e.height / 5, e.width / 9.5)
        case .timer:
            inner = side - e.lineWidth * 4
            high = min(inner / 2.6, inner / (1.25 + (e.showsTitle ? 0.55 : 0) + (e.showsIcon ? 0.5 : 0)))
        case .music where e.isSongText: high = e.height / 1.2
        case .music where e.isSong: high = min(e.height * 0.55, e.width / 7)
        case .music: high = e.width > e.height * 1.35 ? min(e.height / 6.2, e.width / 13) : min(e.height / (e.showsIcon ? 9 : 5.5), e.width / 8)
        case .files: high = min(e.height / 5.2, e.width / 6)
        case .game: high = min(e.height / 7, e.width / 7.5)
        case .clipboard: high = min(e.height / 3.9 / e.rowSpace, e.width / 11)
        case .stat where e.drawn == .graph: high = min(e.height * 0.4, e.width / 5)
        case .stat where e.drawn == .ring: high = Self.fitting(words, e, CGSize(width: (side - e.lineWidth * 3) * 0.92, height: side), lines: 1)
        default: high = Self.fitting(words, e, CGSize(width: e.width, height: e.height), lines: [.text, .phrase].contains(e.kind) && e.phrase != .greeting || e.kind == .moon && e.showsNext ? 0 : 1)
        }
        high = max(high, 7)
        return range(min(6, high - 1), min(300, high.rounded(.down)), \.fontSize)
    }

    /// What is shown now, with the widest digits.
    var words: String {
        let e = element, now = Date(), text: String
        switch e.kind {
        case .time: text = Formats.time(now, e)
        case .date: text = Formats.date(now, e)
        case .countdown: text = Countdown.text(e, now: now)
        case .weather: text = (Weather.shared.current ?? .sample).text(e.weather, now: now)
        case .stat: text = SystemStats.shared.reading(e.stat).part == nil ? SystemStats.shared.reading(e.stat).text : "88%"
        case .moon: text = Moon(now).text(e)
        case .phrase: text = Phrases.text(e, now)
        case .music: text = Music.shared.text(e, .desktop)
        default: text = e.text
        }
        let all = (e.kind == .text ? text : e.before + text + e.after).map { $0.isNumber ? "8" : $0 }
        return e.uppercase ? String(all).uppercased() : String(all)
    }

    static func fitting(_ text: String, _ element: Element, _ box: CGSize, lines: Int) -> Double {
        guard !text.isEmpty else { return box.height * 0.8 }
        var low = 4.0, high = 300.0
        for _ in 0..<12 {
            let size = (low + high) / 2, ratio = size / max(1, element.fontSize)
            let style = NSMutableParagraphStyle()
            style.lineSpacing = element.lineSpacing * ratio
            let attributes: [NSAttributedString.Key: Any] = [.font: Fonts.measure(element, size), .kern: element.spacing * ratio, .paragraphStyle: style]
            let string = NSAttributedString(string: text, attributes: attributes)
            // A word that does not fit on a line would be broken in two.
            let words = lines == 1 ? [text] : text.components(separatedBy: .whitespacesAndNewlines)
            let widest = words.map { NSAttributedString(string: $0, attributes: attributes).size().width }.max() ?? 0
            let height = lines == 1 ? size : string.boundingRect(with: CGSize(width: box.width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
            if widest <= box.width, height <= box.height { low = size } else { high = size }
        }
        return low
    }
}

extension Widget {
    /// From readable to nearly the whole screen.
    var scaleRange: ClosedRange<Double> {
        let screen = NSScreen.with(key: self.screen)?.frame.size ?? CGSize(width: 1440, height: 900)
        let high = min(Self.scales.upperBound, min(screen.width / width, screen.height / height) * 0.95)
        return 0.4...max(1, high)
    }
    var widthRange: ClosedRange<Double> { let own = Presets.original(self)?.width ?? 200; return own == 200 ? 60...600 : own * 0.7...own * 1.8 }
    var heightRange: ClosedRange<Double> { let own = Presets.original(self)?.height ?? 200; return own == 200 ? 50...600 : own * 0.75...own * 1.5 }
    var cornerRange: ClosedRange<Double> { 0...min(width, height) * (backdrop.shape == .cut ? 0.3 : 0.5) }
    var borderRange: ClosedRange<Double> { 0...max(2, min(12, min(width, height) * 0.05)) }
    /// A larger shadow would be cut off at the edge of its window.
    var shadowRange: ClosedRange<Double> { 0...max(4, min(20, 12 / scale)) }

    /// A part can stick out a bit, but never disappear.
    func keepInside(_ element: inout Element) {
        element.x = min(max(element.x, -element.width / 2), width - element.width / 2)
        element.y = min(max(element.y, -element.height / 2), height - element.height / 2)
    }

    /// Whether letters in this colour can hardly be read here. Only when the background is certain.
    func isHardToRead(_ element: Element, _ theme: Theme) -> Bool {
        let ink = NSColor(element.color.color(theme)), paper: NSColor
        if let box = element.box, element.boxOpacity > 0.6 { paper = NSColor(box.color(theme)) } else {
            guard element.box == nil, backdrop.shape != .none, backdrop.opacity > 0.6, backdrop.image.isEmpty, !elements.contains(where: isCovered) else { return false }
            paper = NSColor(backdrop.fill.color(theme))
        }
        return Self.contrast(ink, paper) < 1.8
    }

    static func contrast(_ a: NSColor, _ b: NSColor) -> Double {
        let (x, y) = (WidgetStyle.contrastWithWhite(a), WidgetStyle.contrastWithWhite(b))
        return max(x, y) / min(x, y)
    }
}
