import AppKit

/// Draws the clock the way Velieko does (its `ClockDrawing` and `ClockFace`), so the preview shows what is really on
/// the desktop. Something changed there? Then change it here too.
struct VeliekoDrawing {
    let clock: VeliekoClock
    let now: Date

    private var colour: NSColor { NSColor(hex: clock.colour) }
    private var isOutlined: Bool { clock.isOutlined }

    // MARK: Texts

    private var time: String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate((clock.hours == "mac" ? "j" : clock.hours == "twelve" ? "h" : "H") + "mm" + (clock.showsSeconds ? "ss" : ""))
        // Only the digits: "AM" next to large digits looks messy.
        formatter.dateFormat = formatter.dateFormat.filter { !"abB".contains($0) }.trimmingCharacters(in: .whitespaces)
        return formatter.string(from: now).trimmingCharacters(in: .whitespaces)
    }

    /// In the language of Velieko.
    static func date(_ clock: VeliekoClock, _ now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: VeliekoClock.language)
        formatter.setLocalizedDateFormatFromTemplate(["full": "EEEEdMMMM", "short": "EEEdMMM", "numbers": "ddMMyyyy"][clock.dateForm] ?? "EEEE")
        let text = formatter.string(from: now)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// To the nearest five minutes, the way people say it.
    static func words(_ hour: Int, _ minute: Int, _ language: String) -> [String] {
        let step = (minute + 2) / 5, isDutch = language == "nl", next = step == 12
        let hours = isDutch ? ["twaalf", "één", "twee", "drie", "vier", "vijf", "zes", "zeven", "acht", "negen", "tien", "elf"]
                            : ["twelve", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven"]
        let dutch = ["", "vijf over", "tien over", "kwart over", "tien voor half", "vijf voor half", "half", "vijf over half", "tien over half", "kwart voor", "tien voor", "vijf voor"]
        let english = ["", "five past", "ten past", "quarter past", "twenty past", "twenty-five past", "half past", "twenty-five to", "twenty to", "quarter to", "ten to", "five to"]
        let part = step % 12, name = hours[(hour + (next || part >= (isDutch ? 4 : 7) ? 1 : 0)) % 12]
        let lines = part == 0 ? [name, isDutch ? "uur" : "o'clock"] : [(isDutch ? dutch : english)[part], name]
        return [lines[0].prefix(1).uppercased() + lines[0].dropFirst(), lines[1]]
    }

    // MARK: Letters

    private func font(_ size: Double, _ thickness: Int) -> NSFont {
        let weights: [NSFont.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
        let thickness = min(max(thickness, 0), 8), plain = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weights[thickness]), chosen: NSFont
        if let family = clock.family {
            chosen = NSFontManager.shared.font(withFamily: family, traits: [], weight: [2, 3, 4, 5, 6, 8, 9, 10, 12][thickness], size: size) ?? plain
        } else {
            let designs: [String: NSFontDescriptor.SystemDesign] = ["rounded": .rounded, "serif": .serif, "mono": .monospaced]
            chosen = designs[clock.letters].flatMap { plain.fontDescriptor.withDesign($0) }.flatMap { NSFont(descriptor: $0, size: size) } ?? plain
        }
        let even = chosen.fontDescriptor.addingAttributes([.featureSettings: [[NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType, NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector]]])
        return NSFont(descriptor: even, size: size) ?? chosen
    }

    private func text(_ string: String, _ font: NSFont, _ extra: [NSAttributedString.Key: Any] = [:]) -> NSAttributedString {
        NSAttributedString(string: string, attributes: extra.merging([.font: font, .foregroundColor: colour]) { first, _ in first })
    }

    /// The date and the battery. The weather is of Velieko's own town, so it is left out here.
    func line(_ size: Double) -> NSAttributedString {
        let ink = (clock.dateColour.map { NSColor(hex: $0) } ?? colour).withAlphaComponent(0.92), font = font(size, min(max(clock.thickness, 3), 4))
        let whole = NSMutableAttributedString(string: clock.showsDate ? Self.date(clock, now) : "", attributes: [.font: font, .foregroundColor: ink])
        if clock.showsBattery, let level = SystemStats.battery() {
            whole.append(NSAttributedString(string: (whole.length > 0 ? "   " : "") + "\(Int((level * 100).rounded()))%", attributes: [.font: font, .foregroundColor: ink]))
        }
        return whole
    }

    // MARK: The digits or the hands

    private typealias Layout = (size: CGSize, draw: (CGContext) -> Void)

    private func edge(_ height: Double) -> Double { ceil(height * (clock.plate == "none" ? 0.14 : 0.22)) }

    private func layout(_ height: Double) -> Layout {
        let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        switch clock.kind {
        case "stacked": return lines(time.split { !$0.isNumber }.map(String.init), font(height, clock.thickness), height, gap: 0.2)
        case "words": return lines(Self.words(parts.hour ?? 0, parts.minute ?? 0, VeliekoClock.language), font(height * 0.6, clock.thickness), height, gap: 0.26)
        case "hands", "numbers":
            let side = ceil(height * 2.1)
            return (CGSize(width: side, height: side), { dial(side, parts, $0) })
        default:
            let font = font(height, clock.thickness), time = time, size = text(time, font).size()
            return (CGSize(width: ceil(size.width), height: ceil(size.height)), { draw([time], font, width: size.width, first: -font.descender, $0) })
        }
    }

    private func lines(_ lines: [String], _ font: NSFont, _ height: Double, gap: Double) -> Layout {
        let width = ceil(lines.map { text($0, font).size().width }.max() ?? 0), space = height * 0.1
        let high = Double(lines.count) * font.capHeight + Double(max(lines.count - 1, 0)) * height * gap
        return (CGSize(width: width, height: ceil(high + 2 * space)), { draw(lines, font, width: width, first: space, step: font.capHeight + height * gap, $0) })
    }

    private func draw(_ lines: [String], _ font: NSFont, width: Double, first: Double, step: Double = 0, _ context: CGContext) {
        func all(_ extra: [NSAttributedString.Key: Any]) {
            for (index, line) in lines.reversed().enumerated() {
                let string = text(line, font, extra)
                string.draw(at: CGPoint(x: (width - string.size().width) / 2, y: first + Double(index) * step + font.descender))
            }
        }
        guard isOutlined else { return all([:]) }
        all([.strokeColor: colour, .strokeWidth: -(2.5 + Double(clock.thickness) * 0.6)])
        context.setBlendMode(.destinationOut)
        all([.foregroundColor: NSColor.black])
        context.setBlendMode(.normal)
    }

    private func dial(_ side: Double, _ parts: DateComponents, _ context: CGContext) {
        let middle = side / 2, thick = side * (0.012 + 0.0045 * Double(clock.thickness))
        func point(_ turn: Double, _ part: Double) -> CGPoint { CGPoint(x: middle + sin(turn * 2 * .pi) * side * part, y: middle + cos(turn * 2 * .pi) * side * part) }
        func line(_ turn: Double, _ from: Double, _ to: Double, _ width: Double) {
            context.setLineCap(.round)
            context.setLineWidth(width)
            context.move(to: point(turn, from))
            context.addLine(to: point(turn, to))
            guard isOutlined, width > side * 0.012 else { return context.strokePath() }
            context.replacePathWithStrokedPath()
            context.setLineWidth(side * 0.007)
            context.strokePath()
        }
        context.setStrokeColor(colour.cgColor)
        context.setFillColor(colour.cgColor)
        let numbers = clock.kind == "numbers"
        if numbers {
            let font = font(side * 0.115, max(clock.thickness, 2))
            for hour in 1...12 {
                let string = text("\(hour)", font), size = string.size(), place = point(Double(hour) / 12, 0.425)
                string.draw(at: CGPoint(x: place.x - size.width / 2, y: place.y + font.descender - font.capHeight / 2))
            }
        } else {
            for hour in 0..<12 { line(Double(hour) / 12, hour % 3 == 0 ? 0.41 : 0.445, 0.48, thick * (hour % 3 == 0 ? 0.7 : 0.45)) }
        }
        let reach = numbers ? 0.335 : 0.39, minutes = Double(parts.minute ?? 0) / 60
        line((Double((parts.hour ?? 0) % 12) + minutes) / 12, isOutlined ? 0.05 : 0, 0.235, thick * 1.25)
        line(minutes, isOutlined ? 0.05 : 0, reach, thick * 0.9)
        if clock.showsSeconds { line(Double(parts.second ?? 0) / 60, -0.07, reach + 0.03, side * 0.007) }
        let dot = thick * 1.1
        context.fillEllipse(in: CGRect(x: middle - dot, y: middle - dot, width: 2 * dot, height: 2 * dot))
    }

    // MARK: On a screen

    struct Places {
        /// Only the digits, and only the line; from the lower left corner.
        var digits = CGRect.zero, date: CGRect?
        /// What is dragged as one: the digits, with the line when that belongs to them.
        var whole = CGRect.zero
        var height = 0.0, small = 0.0, edge = 0.0
    }

    func places(in screen: CGSize) -> Places {
        var places = Places()
        places.height = screen.height * clock.size
        let wish = layout(places.height).size, fits = min(screen.width * 0.96 / max(wish.width, 1), screen.height * 0.96 / max(wish.height, 1))
        if fits < 1 { places.height *= fits }
        let big = layout(places.height).size
        places.small = max(screen.height * min(clock.size, 0.34) * 0.2 * clock.dateSize, 5)
        var words = line(places.small)
        if words.size().width > screen.width * 0.96 {
            places.small *= screen.width * 0.96 / words.size().width
            words = line(places.small)
        }
        let under = words.length > 0 ? words.size() : .zero
        func place(_ x: Double, _ y: Double, _ size: CGSize) -> CGRect {
            func inside(_ part: Double, _ length: Double, _ whole: Double) -> Double { length >= whole ? (whole - length) / 2 : min(max(part * whole - length / 2, 0), whole - length) }
            return CGRect(origin: CGPoint(x: inside(x, size.width, screen.width), y: inside(y, size.height, screen.height)), size: size)
        }
        places.edge = edge(places.height)
        let isLoose = clock.datePlace == "own"
        let room = isLoose || under.height == 0 ? 0 : under.height * 0.9 + (clock.plate != "none" ? places.edge : clock.hasHands ? places.height * 0.12 : 0)
        let whole = place(clock.x, clock.y, CGSize(width: ceil(max(big.width, isLoose ? 0 : under.width)) + 4, height: ceil(big.height + room)))
        places.whole = whole
        places.digits = CGRect(x: whole.midX - big.width / 2, y: clock.datePlace == "below" ? whole.maxY - big.height : whole.minY, width: big.width, height: big.height)
        guard words.length > 0 else { return places }
        places.date = isLoose ? place(clock.dateX, clock.dateY, CGSize(width: ceil(under.width), height: ceil(under.height)))
            : CGRect(x: whole.midX - under.width / 2, y: clock.datePlace == "above" ? whole.maxY - ceil(under.height) : whole.minY, width: under.width, height: under.height)
        return places
    }

    // MARK: Pictures

    /// The digits with `edge` around them, because glows and thick lines come out of their box.
    func digits(_ height: Double, scale: Double) -> NSImage? {
        let layout = layout(height), edge = edge(height), whole = CGRect(x: 0, y: 0, width: layout.size.width + 2 * edge, height: layout.size.height + 2 * edge)
        return Self.picture(whole.size, scale) { context in
            context.translateBy(x: edge, y: edge)
            layout.draw(context)
            context.translateBy(x: -edge, y: -edge)
            if let second = clock.fadesTo, let fade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [colour.cgColor, NSColor(hex: second).cgColor] as CFArray, locations: nil) {
                context.setBlendMode(.sourceIn)
                context.drawLinearGradient(fade, start: CGPoint(x: 0, y: whole.maxY - edge), end: CGPoint(x: 0, y: edge), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            if clock.plate != "none" {
                context.setBlendMode(.destinationOver)
                context.setFillColor(NSColor(white: clock.plate == "dark" ? 0 : 1, alpha: 0.32).cgColor)
                let corner = clock.hasHands ? whole.width / 2 : min(whole.width, whole.height) * 0.18
                context.addPath(CGPath(roundedRect: whole, cornerWidth: corner, cornerHeight: corner, transform: nil))
                context.fillPath()
            }
        }
    }

    func date(_ small: Double, scale: Double) -> NSImage? {
        let words = line(small)
        return Self.picture(words.size(), scale) { _ in words.draw(at: .zero) }
    }

    private static func picture(_ size: CGSize, _ scale: Double, _ draw: (CGContext) -> Void) -> NSImage? {
        let wide = Int(ceil(size.width * scale)), high = Int(ceil(size.height * scale))
        guard wide > 0, high > 0, wide < 10_000, high < 10_000,
              let context = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        draw(context)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage().map { NSImage(cgImage: $0, size: size) }
    }
}
