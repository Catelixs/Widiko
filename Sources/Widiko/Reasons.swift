import SwiftUI

// Why a setting cannot do anything at the moment. The window shows such a setting in grey with the reason,
// and `--settings-test` checks that this list is right for every ready-made widget.

// MARK: - Parts

extension Element {
    /// Draws a sky of its own, so it can be the background of a widget.
    var isSky: Bool { kind == .weather && weather == .sunPath && natural }

    /// Why settings for letters do nothing here. Nil when there are letters.
    var withoutLetters: String? {
        switch kind {
        case .stat where drawn == .bar: return L("A bar has no text.")
        case .stat where [.ring, .graph].contains(drawn) && !showsValue: return L("The number is switched off.")
        case .weather where weather == .symbol || weather == .sunPath, .moon where moon == .picture: return L("A picture has no text.")
        case .game where !showsTitle: return L("The score is switched off.")
        case .files where !showsTitle: return L("The names are switched off.")
        case .music where isSong && !song.isText && song != .progress: return L("A picture has no text.")
        case .music where song == .progress && !showsValue: return L("The times are switched off.")
        case .button where text.isEmpty: return L("This button has no text yet.")
        case .analogClock where face != .numbers: return L("Only for a dial with numbers.")
        default: return kind.usesFont || kind == .analogClock ? nil : L("A picture has no text.")
        }
    }

    /// Nothing behind it can be seen.
    func isSolid(_ theme: Theme) -> Bool {
        func full(_ tint: Tint) -> Bool { NSColor(tint.color(theme)).alphaComponent > 0.99 }
        guard opacity > 0.99 else { return false }
        switch kind {
        case .gradient: return full(color) && full(color2)
        case .shape: return full(color) && (!gradient || full(color2))
        case .weather: return isSky
        case .image: return !photos.isEmpty && !fitsImage && photos.allSatisfy(Images.isSolid)
        default: return false
        }
    }

    /// The colours that are really used to draw it.
    var tints: [Tint] {
        var all: [Tint] = []
        let isRing = kind == .stat && drawn != .text
        if !isCover, song != .buttons || buttonSet != .play, song != .progress || showsValue, kind != .image || photos.isEmpty, ![.stat, .button].contains(kind) || withoutLetters == nil { all.append(color) }
        switch kind {
        case .music where isSongText || song == .waves: if gradient { all.append(color2) }
        case .music where song == .share: break
        case .analogClock, .calendar, .gradient, .timer, .habit, .todo, .wheel, .palette, .music, .files, .clipboard, .plant, .pet, .game, .folder: all.append(color2)
        case .stat where isRing, .moon where moon == .picture, .agenda where reminders, .button where !showsOwnIcon, .weather where weather == .forecast && !natural || weather == .sunPath: all.append(color2)
        default: if gradient { all.append(color2) }
        }
        if let color3 { all.append(color3) }
        if let box { all.append(box) }
        if shadow { all.append(shadowColor) }
        if borderWidth > 0, [.image, .shape].contains(kind) || isCover { all.append(border) }
        return all
    }
}

extension Limits {
    func why(_ path: PartialKeyPath<Element>) -> String? {
        let e = element, isForecast = e.kind == .weather && e.weather == .forecast
        let covers = widget.backdrop.shape != .none && widget.isCovered(by: e)
        let letters: [PartialKeyPath<Element>] = [\.font, \.fontSize, \.weight, \.italic, \.uppercase, \.align, \.spacing, \.lineSpacing]
        if letters.contains(path), let reason = e.withoutLetters { return reason }
        switch path {
        case \Element.fontSize where e.kind == .calendar || e.kind == .analogClock || isForecast: return L("The letters grow along with this part.")
        case \Element.weight where Fonts.hasOneWeight(e.font): return L("This font has only one thickness.")
        case \Element.align where isForecast: return L("The days always use the whole width.")
        case \Element.uppercase where e.kind == .calendar && !e.showsTitle: return L("The name of the month is switched off.")
        case \Element.uppercase where ![.calendar, .button, .habit].contains(e.kind) && !isForecast && !e.isSongText && !hasSmallLetters: return L("There are no small letters here.")
        case \Element.lineSpacing where isOneLine: return L("Works when the text has more than one line.")
        case \Element.spacing where !e.isSongText && words.count < 2: return L("There is only one letter here.")

        case \Element.color where [.stat, .button].contains(e.kind): return e.withoutLetters
        case \Element.color where e.song == .buttons && e.buttonSet == .play: return L("Only the play button is shown.")
        case \Element.color where e.song == .progress && !e.showsValue: return L("The times are switched off.")
        case \Element.color2 where e.kind == .stat && e.drawn == .text: return L("Only for a ring, a bar or a graph.")
        case \Element.color2 where e.kind == .moon && e.moon == .name: return L("Only for the picture of the moon.")
        case \Element.showsNext where e.moon == .picture: return L("Only for the name of the moon.")
        case \Element.color2 where isForecast && e.natural: return L("The natural colours are switched on.")
        case \Element.color2 where e.kind == .button && e.showsOwnIcon && FileManager.default.fileExists(atPath: e.click.path): return L("The icon of an app keeps its own colours.")
        case \Element.color3:
            if e.kind == .stat || e.kind == .timer, e.trackOpacity < 0.01 { return L("The empty part is at 0%.") }
            if e.kind == .stat, ![.ring, .bar].contains(e.drawn) { return L("Only for a ring or a bar.") }
            if e.kind == .habit, !e.showsDays { return L("The last seven days are switched off.") }
            if e.kind == .analogClock, e.face == .empty { return L("There is nothing on this dial.") }
            if e.kind == .calendar, !e.showsWeekdays, !e.showsWeekNumbers { return L("The weekdays are switched off.") }
            if e.kind == .game, !e.showsTitle { return L("The score is switched off.") }
            if e.song == .progress || e.song == .volume { return e.trackOpacity < 0.01 ? L("The empty part is at 0%.") : nil }
            if e.kind == .music, !e.showsTitle { return L("The artist is switched off.") }
            if e.kind == .agenda, !e.showsWhen { return L("The day and time are switched off.") }
            return nil
        case \Element.angle where e.color == e.color2: return L("Both colours are the same.")
        case \Element.shadowSize where e.shadowStrength < 0.01, \Element.shadowColor where e.shadowStrength < 0.01: return L("The strength is at 0%.")

        case \Element.x where widget.width - e.width < 0.5: return L("This part is as wide as the widget.")
        case \Element.y where widget.height - e.height < 0.5: return L("This part is as high as the widget.")
        case \Element.ellipse where covers, \Element.cornerRadius where covers: return L("Follows the shape of the widget: see Background.")
        case \Element.ellipse where e.kind == .palette && Live.shared.palette(e.id).isEmpty, \Element.swatchSize where Live.shared.palette(e.id).isEmpty:
            return L("Pick a colour on your desktop first.")
        case \Element.ellipse where isLine, \Element.cornerRadius where isLine, \Element.borderWidth where isLine: return L("Too thin for this: it is a line.")
        case \Element.rotation where e.kind == .shape && e.ellipse && !e.gradient && abs(e.width - e.height) < 0.5: return L("A circle looks the same from every side.")
        case \Element.cornerRadius where e.kind == .music && e.song == .all && !e.showsIcon: return element.coverFills ? L("Follows the shape of the widget: see Background.") : L("The cover is switched off.")
        case \Element.cornerRadius where e.ellipse: return L("Round is switched on.")

        case \Element.roundEnds where (e.song == .progress || e.song == .volume) && e.lineWidth < 6: return L("Make the line thicker first.")
        case \Element.ellipse where e.isCover && e.coverLook == .record, \Element.cornerRadius where e.isCover && e.coverLook == .record, \Element.borderWidth where e.isCover && e.coverLook == .record: return L("A record is always round.")

        case \Element.hours where e.part == .minutes: return L("Only the minutes are shown.")
        case \Element.seconds where e.kind == .time && e.part != .all: return L("Only when the hours and minutes are shown together.")
        case \Element.statStyle where e.stat == .uptime: return L("This can only be shown as text.")
        case \Element.showsWhen where e.reminders: return L("Only for appointments.")
        case \Element.labelBeside where e.text.isEmpty: return L("This button has no text yet.")
        case \Element.labelBeside where !canPutTextBeside: return L("Make this part wider first.")
        case \Element.fitsImage where e.photos.isEmpty, \Element.saturation where e.photos.isEmpty, \Element.brightness where e.photos.isEmpty, \Element.blur where e.photos.isEmpty,
             \Element.borderWidth where e.kind == .image && e.photos.isEmpty: return L("Choose a photo first.")
        case \Element.interval where e.photos.count < 2: return L("Choose more than one photo first.")
        case \Element.duration where NSWorkspace.shared.accessibilityDisplayShouldReduceMotion: return L("Your Mac is set to reduce motion, so the colours stand still.")
        default: return nil
        }
    }

    private var isLine: Bool { [.shape, .image, .gradient].contains(element.kind) && min(element.width, element.height) < 4 }

    private var hasSmallLetters: Bool {
        var plain = self.element
        plain.uppercase = false
        let text = Limits(element: plain, widget: widget, standard: standard).words
        return text != text.uppercased()
    }

    private var isOneLine: Bool {
        guard [.text, .phrase].contains(element.kind) || element.kind == .moon && element.showsNext else { return true }
        if element.kind == .phrase, element.phrase == .greeting { return true }
        guard !words.contains("\n") else { return false }
        let wide = NSAttributedString(string: words, attributes: [.font: Fonts.measure(element, element.fontSize), .kern: element.spacing]).size().width
        return wide <= element.width
    }
}

// MARK: - The widget itself

extension Widget {
    /// White words are made for the dark ground below a sky. Without it they take the colour of the theme, and back.
    mutating func setSky(_ on: Bool, _ id: UUID) {
        guard let index = elements.firstIndex(where: { $0.id == id }) else { return }
        let white = Tint(hex: "#FFFFFFFF"), before = isCovered(by: elements[index])
        elements[index].natural = on
        guard before || isCovered(by: elements[index]) else { return }
        for other in elements.indices where elements[other].kind == .weather || elements[other].kind == .text {
            if elements[other].color == (on ? Tint(.text) : white) { elements[other].color = on ? white : Tint(.text) }
            if other == index, elements[other].color2 == (on ? Tint(.text) : white) { elements[other].color2 = on ? white : Tint(.text) }
        }
    }

    /// The part that hides the whole background: a photo or colours that fill the widget.
    func cover(_ theme: Theme) -> Element? { backdrop.shape == .none ? nil : elements.last { isCovered(by: $0) && $0.isSolid(self.theme ?? theme) } }

    /// The colours that move behind everything else.
    var movingCover: Element? { elements.first { $0.kind == .gradient && isCovered(by: $0) } }

    /// The colours of the theme that can be seen somewhere.
    func roles(_ theme: Theme) -> Set<Role> {
        let b = backdrop
        var all = elements.flatMap(\.tints)
        if b.shape != .none {
            if why(\.backdrop.fill, theme) == nil { all += b.gradient ? [b.fill, b.fill2] : [b.fill] }
            if b.borderWidth > 0 { all.append(b.border) }
            if b.shadow { all.append(b.shadowColor) }
        }
        return Set(all.compactMap(\.role))
    }

    func why(_ path: PartialKeyPath<Widget>, _ theme: Theme) -> String? {
        let b = backdrop, colours: [PartialKeyPath<Widget>] = [\.backdrop.fill, \.backdrop.fill2, \.backdrop.gradient, \.backdrop.angle]
        let paper = colours + [\.backdrop.opacity, \.backdrop.glass], photo: [PartialKeyPath<Widget>] = [\.backdrop.image, \.backdrop.imageDim, \.backdrop.imageBlur]
        if b.shape == .none, path != \Widget.backdrop.shape, path != \Widget.isBehind { return L("Choose a shape first.") }
        if paper.contains(path) || photo.contains(path), let cover = cover(theme) { return L("“%@” fills the whole widget, so nothing behind it can be seen.", cover.label) }
        if paper.contains(path), !b.image.isEmpty, Images.isSolid(b.image) { return L("The photo hides this.") }
        if colours.contains(path), b.opacity < 0.01 { return L("The opacity is at 0%.") }
        switch path {
        case \Widget.backdrop.glass where b.opacity > 0.99: return L("Can only be seen with an opacity below 100%.")
        case \Widget.backdrop.angle where b.fill == b.fill2: return L("Both colours are the same.")
        case \Widget.backdrop.cornerRadius where ![.rounded, .cut].contains(b.shape), \Widget.backdrop.corners where ![.rounded, .cut].contains(b.shape): return L("This shape has corners of its own.")
        case \Widget.backdrop.cornerRadius where !b.corners.contains(true): return L("All corners are switched off.")
        case \Widget.backdrop.corners where b.cornerRadius < 0.5: return L("The size of the corners is 0.")
        case \Widget.backdrop.shadowSize where b.shadowStrength < 0.01, \Widget.backdrop.shadowColor where b.shadowStrength < 0.01: return L("The strength is at 0%.")
        case \Widget.backdrop.edge where cover(theme) == nil && b.image.isEmpty && !b.gradient && b.opacity > 0.9 && NSColor(b.fill.color(self.theme ?? theme)).luminance > 0.95: return L("White light cannot be seen on a white background.")
        case \Widget.isBehind where !isBehind && Wallpaper.shared.searched.contains(NSScreen.with(key: screen)?.key ?? "") && !Wallpaper.shared.canHide(on: screen):
            return L("This wallpaper has no clear landscape or person that stays in its place.")
        default: return nil
        }
    }

    /// Only what the eye sees: two widgets with the same picture are equal.
    func seen(_ theme: Theme) -> Widget {
        let own = self.theme ?? theme
        func fixed(_ tint: Tint) -> Tint { Tint(hex: tint.role.map { own[$0] } ?? tint.raw) }
        var new = self
        (new.theme, new.name, new.preset) = (nil, "", "")
        let empty = Backdrop(), b = backdrop
        if b.shape == .none { (new.backdrop, new.backdrop.shape) = (empty, .none) } else {
            if why(\.backdrop.opacity, theme) != nil { (new.backdrop.fill, new.backdrop.fill2, new.backdrop.gradient, new.backdrop.angle, new.backdrop.opacity, new.backdrop.glass) = (empty.fill, empty.fill2, false, 0, 1, false) } else {
                (new.backdrop.fill, new.backdrop.fill2) = (fixed(b.fill), b.gradient ? fixed(b.fill2) : empty.fill2)
                if !b.gradient { new.backdrop.angle = 0 }
                // Glass is lighter or darker with the theme.
                if b.glass { new.name = own.isDark ? "dark" : "light" }
            }
            new.backdrop.border = b.borderWidth > 0 ? fixed(b.border) : empty.border
            if b.shadow { new.backdrop.shadowColor = fixed(b.shadowColor) } else { (new.backdrop.shadowColor, new.backdrop.shadowSize, new.backdrop.shadowStrength) = (empty.shadowColor, 0, 0) }
        }
        for index in new.elements.indices {
            let part = elements[index], used = Set(part.tints)
            new.elements[index].color = used.contains(part.color) ? fixed(part.color) : Tint(.text)
            new.elements[index].color2 = used.contains(part.color2) ? fixed(part.color2) : Tint(.accent)
            new.elements[index].color3 = part.color3.map(fixed)
            new.elements[index].box = part.box.map(fixed)
            new.elements[index].border = part.borderWidth > 0 ? fixed(part.border) : Tint(.text)
            new.elements[index].shadowColor = part.shadow ? fixed(part.shadowColor) : Tint(.text)
            if part.withoutLetters != nil { new.elements[index].font = "" }
            if !part.gradient { new.elements[index].angle = 0 }
        }
        return new
    }
}

extension Images {
    private static var solid: [String: Bool] = [:]

    /// Without see-through places. Looks at the picture itself: many files only say they could have them.
    static func isSolid(_ name: String) -> Bool {
        // Copies without see-through places are kept as this kind, see `add`. An album may have hundreds of them.
        if name.hasSuffix(".jpg") { return true }
        if let known = solid[name] { return known }
        guard let image = small(name)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        let side = 32
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data?.bindMemory(to: UInt8.self, capacity: side * side * 4) else { return false }
        solid[name] = (0..<side * side).allSatisfy { data[$0 * 4 + 3] > 250 }
        return solid[name]!
    }
}

// MARK: - In the window

/// Grey, and a short line that tells why. The setting itself stays the same view, so a drag never ends halfway.
private struct Blocked: ViewModifier {
    let why: String?

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            content.disabled(why != nil).opacity(why == nil ? 1 : 0.6)
            if let why { Reason(why) }
        }
    }
}

struct Reason: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "info.circle").labelStyle(Close()).font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private struct Close: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 4) { configuration.icon; configuration.title }
        }
    }
}

extension View {
    func blocked(_ why: String?) -> some View { modifier(Blocked(why: why)) }
}

/// Settings that are grey for the same reason: it is told once.
struct Together<Content: View>: View {
    let why: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let why { Reason(why) }
            VStack(alignment: .leading, spacing: 12) { content }.disabled(why != nil).opacity(why == nil ? 1 : 0.6)
        }
    }
}
