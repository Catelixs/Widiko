import AppKit
import SwiftUI

// A music widget in loose parts. Each has its own place, size and colours, like all other parts.

enum SongPart: String, Codable, CaseIterable {
    case all, cover, title, artist, album, progress, buttons, volume, waves, share

    var title: String {
        switch self {
        case .all: return L("Everything together")
        case .cover: return L("Cover")
        case .title: return L("Title")
        case .artist: return L("Artist")
        case .album: return L("Album")
        case .progress: return L("How far the song is")
        case .buttons: return L("Buttons")
        case .volume: return L("Volume")
        case .waves: return L("Sound waves")
        case .share: return L("Share button")
        }
    }

    var isText: Bool { [.title, .artist, .album].contains(self) }
}

/// The colours of a widget made from the cover.
enum CoverColours: String, Codable, CaseIterable {
    case off, dark, light, bright

    var title: String {
        switch self {
        case .off: return L("Off")
        case .dark: return L("Dark")
        case .light: return L("Light")
        case .bright: return L("Bright")
        }
    }
}

enum CoverLook: String, Codable, CaseIterable {
    case picture, record

    var title: String { self == .picture ? L("Picture") : L("Record") }
}

enum ButtonLook: String, Codable, CaseIterable {
    case plain, disc, ring, discs

    var title: String {
        switch self {
        case .plain: return L("Loose")
        case .disc: return L("Play in a circle")
        case .ring: return L("Play in a ring")
        case .discs: return L("All in a circle")
        }
    }
}

enum ButtonSet: String, Codable, CaseIterable {
    case play, three, five

    var title: String {
        switch self {
        case .play: return L("Only play")
        case .three: return L("Play and skip")
        case .five: return L("Also shuffle and repeat")
        }
    }
}

enum WaveLook: String, Codable, CaseIterable {
    case bars, middle

    var title: String { self == .bars ? L("From the bottom") : L("From the middle") }
}

extension Element {
    /// One loose part of a music widget.
    var isSong: Bool { kind == .music && song != .all }
    var isSongText: Bool { kind == .music && song.isText }
    var isCover: Bool { kind == .music && song == .cover }
    /// Whether a cover has to be loaded for it.
    var wantsCover: Bool { kind == .music && (coverFills || coverColours != .off || song == .cover || song == .all && showsIcon) }
    /// Whether it shows more than the song and whether it plays.
    var wantsDetails: Bool { kind == .music && (song == .progress || song == .volume || song == .buttons && buttonSet == .five) }

    /// The same look in loose parts, on the same place.
    func inParts() -> [Element] {
        guard kind == .music, song == .all else { return [self] }
        func part(_ song: SongPart, _ frame: CGRect, _ change: (inout Element) -> Void = { _ in }) -> Element {
            var new = self
            (new.id, new.origin, new.song, new.frame, new.box) = (UUID(), -1, song, frame, nil)
            change(&new)
            return new
        }
        let isWide = width > height * 1.35, gap = fontSize * (isWide ? 0.9 : 0.5), side = !showsIcon ? 0 : isWide ? min(height, width * 0.6) : min(width, height * 0.48)
        let left = isWide && showsIcon ? x + side + gap : x, room = x + width - left, align: Side = isWide ? .leading : .center
        let title = fontSize * 1.35, artist = showsTitle ? fontSize * 1.2 : 0, buttons = fontSize * 2, all = title + artist + buttons + fontSize * 0.5
        // At the bottom of a cover, otherwise in the middle or below the picture.
        var top = coverFills && !showsIcon ? y + height - all : isWide ? y + (height - all) / 2 : y + side + max(gap, (height - side - all) / 2)
        top = max(y, min(top, y + height - all))
        var parts: [Element] = []
        if showsIcon { parts.append(part(.cover, CGRect(x: isWide ? x : x + (width - side) / 2, y: isWide ? y + (height - side) / 2 : y, width: side, height: side))) }
        parts.append(part(.title, CGRect(x: left, y: top, width: room, height: title)) { $0.align = align; $0.weight = min(weight + 2, Fonts.weights.count - 1) })
        if showsTitle { parts.append(part(.artist, CGRect(x: left, y: top + title, width: room, height: artist)) { $0.align = align; $0.fontSize = fontSize * 0.85; $0.color = color3 ?? Tint(.muted); $0.color3 = nil }) }
        parts.append(part(.buttons, CGRect(x: left, y: top + all - buttons, width: min(room, fontSize * 8.5), height: buttons)) { new in
            if !isWide { new.x = x + (width - new.width) / 2 }
            new.color = color2
        })
        return parts
    }
}

/// Where a song is. The Mac only tells it now and then; in between the clock goes on by itself.
struct SongClock: Equatable {
    var position = 0.0, length = 0.0, isPlaying = false
    var since = Date()

    func now(_ date: Date = Date()) -> Double { min(max(0, position + (isPlaying ? date.timeIntervalSince(since) : 0)), length > 0 ? length : .infinity) }

    static let sample = SongClock(position: 112, length: 300)

    static func text(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < 360_000 else { return "–:––" }
        let all = Int(seconds), rest = String(format: "%02d", all % 60)
        return all >= 3600 ? "\(all / 3600):\(String(format: "%02d", all / 60 % 60)):\(rest)" : "\(all / 60):\(rest)"
    }
}

/// What a player only tells with permission.
struct PlayerState: Equatable {
    var volume = 50.0, shuffles = false, repeats = false
    static let sample = PlayerState(volume: 60, shuffles: true, repeats: false)
}

// MARK: - Views

struct SongPartView: View {
    @ObservedObject var music: Music
    let element: Element
    let color: Color, color2: Color, empty: Color
    let shape: Outline
    let border: Color
    let k: Double
    let stage: Stage

    private var sample: Bool { stage == .sample }
    private var player: MusicPlayer { music.player(element.player) }
    private var track: Music.Track? { sample ? Music.sample : music.tracks[player] }

    var body: some View {
        switch element.song {
        case .cover: cover
        case .progress: SongProgress(clock: sample ? .sample : music.clocks[player], isKnown: sample || music.tracks[player] != nil, element: element, color: color, color2: color2, empty: empty, k: k, runs: !sample) { music.perform(.seek($0), element.player) }
        case .buttons:
            if !sample, music.refused.contains(player) {
                Button(L("Allow the buttons…")) { Music.openPrivacy() }.buttonStyle(.plain).font(.system(size: 13 * k)).foregroundColor(color2).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { SongButtons(state: sample ? .sample : music.states[player], isPlaying: track?.isPlaying == true, element: element, color: color, color2: color2, k: k) { music.perform($0, element.player) } }
        case .volume: SongVolume(volume: sample ? 60 : music.states[player]?.volume, element: element, color: color, color2: color2, empty: empty, k: k) { music.perform(.volume($0), element.player) }
        case .waves: SongWaves(element: element, color: color, color2: element.gradient ? color2 : color, k: k, isPlaying: track?.isPlaying == true, isLive: stage == .desktop || stage == .canvas)
        case .share: ShareSong(track: track, element: element, color: color, k: k, isLive: stage == .desktop)
        default: EmptyView()
        }
    }

    @ViewBuilder private var cover: some View {
        let image = sample || stage != .desktop && track == nil ? Art.sample.image : music.covers[player]
        ZStack {
            if element.coverLook == .record {
                RecordView(image: image, colour: color2, side: min(element.width, element.height) * k, turns: element.spins && track?.isPlaying == true, isLive: stage == .desktop || stage == .canvas)
            } else {
                if let image { Color.clear.overlay(Image(nsImage: image).resizable().interpolation(.high).scaledToFill()).clipShape(shape) } else {
                    shape.fill(LinearGradient(colors: [color2.opacity(0.85), color2.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(Image(systemName: "music.note").font(.system(size: min(element.width, element.height) * k * 0.42, weight: .semibold)).foregroundColor(Color(nsColor: NSColor(color2).luminance > 0.55 ? .black : .white).opacity(0.75)))
                }
                shape.strokeBorder(border, lineWidth: element.borderWidth * k)
            }
            if !sample, music.locked.contains(player) {
                Button { music.unlock(player) } label: {
                    Text(L("Show the cover…")).font(.system(size: 11 * k, weight: .semibold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 9 * k).padding(.vertical, 4 * k).background(Capsule().fill(Color.black.opacity(0.65)))
                }
                .buttonStyle(Pressed()).padding(4 * k).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }
}

/// A line that can be clicked and dragged, from 0 to 1.
private struct SongLine: View {
    let part: Double
    let element: Element
    let color: Color, empty: Color
    let k: Double
    let choose: (Double) -> Void
    @Local private var held: Double?

    var body: some View {
        GeometryReader { space in
            let width = space.size.width, middle = space.size.height / 2, thick = min(element.lineWidth * k, space.size.height), knob = element.showsKnob ? min(max(thick * 2.6, 7 * k), space.size.height) : 0
            let part = min(max(0, held ?? part), 1), x = knob / 2 + (width - knob) * part, ends = element.roundEnds ? thick / 2 : 0
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: ends).fill(empty.opacity(element.trackOpacity)).frame(width: width, height: thick).position(x: width / 2, y: middle)
                if x > 0.5 { RoundedRectangle(cornerRadius: ends).fill(color).frame(width: x, height: thick).position(x: x / 2, y: middle) }
                if knob > 0 { Circle().fill(color).frame(width: knob, height: knob).position(x: x, y: middle) }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { held = place($0.location.x, width, knob) }.onEnded { value in
                choose(place(value.location.x, width, knob))
                held = nil
            })
        }
    }

    private func place(_ x: Double, _ width: Double, _ knob: Double) -> Double { min(max(0, (x - knob / 2) / max(1, width - knob)), 1) }
}

private struct SongProgress: View {
    let clock: SongClock?
    /// Something plays, but nobody knows yet how far it is.
    let isKnown: Bool
    let element: Element
    let color: Color, color2: Color, empty: Color
    let k: Double
    let runs: Bool
    let seek: (Double) -> Void

    var body: some View {
        if runs, let clock, clock.isPlaying {
            EverySecond(from: clock.since) { drawn($0) }
        } else { drawn(Date()) }
    }

    private func drawn(_ date: Date) -> some View {
        let length = clock?.length ?? 0, now = clock?.now(date) ?? 0
        return VStack(spacing: 0) {
            SongLine(part: length > 0 ? now / length : 0, element: element, color: color2, empty: empty, k: k) { if length > 0 { seek($0 * length) } }
            if element.showsValue {
                HStack {
                    Text(SongClock.text(clock == nil ? .infinity : now))
                    Spacer(minLength: 0)
                    Text(SongClock.text(length > 0 ? length : .infinity))
                }
                .font(Fonts.font(element, k)).monospacedDigit().foregroundColor(color).lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(L("How far the song is")).accessibilityValue(SongClock.text(now))
    }
}

private struct SongVolume: View {
    let volume: Double?
    let element: Element
    let color: Color, color2: Color, empty: Color
    let k: Double
    let choose: (Double) -> Void

    var body: some View {
        let size = min(element.height * 0.62, element.width * 0.12) * k
        HStack(spacing: size * 0.7) {
            icon("speaker.fill", size, L("Silent"), 0)
            SongLine(part: (volume ?? 0) / 100, element: element, color: color2, empty: empty, k: k) { choose($0 * 100) }
            icon("speaker.wave.2.fill", size, L("As loud as possible"), 100)
        }
        .frame(maxHeight: .infinity)
    }

    private func icon(_ name: String, _ size: Double, _ title: String, _ volume: Double) -> some View {
        Button { choose(volume) } label: { Image(systemName: name).font(.system(size: size)).foregroundColor(color).fixedSize() }.buttonStyle(Pressed()).accessibilityLabel(title)
    }
}

/// Opens the share menu of macOS with the song that plays now. Nothing leaves the Mac before someone chooses where to.
private struct ShareSong: View {
    let track: Music.Track?
    let element: Element
    let color: Color
    let k: Double
    /// A picture of the widget has no place for a menu, and could not draw one.
    let isLive: Bool
    @Local private var anchor = Anchor()

    /// Where the menu opens.
    final class Anchor { weak var view: NSView? }
    private struct Spot: NSViewRepresentable {
        let anchor: Anchor
        func makeNSView(context: Context) -> NSView { let view = NSView(); anchor.view = view; return view }
        func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
    }

    var body: some View {
        let side = min(element.width, element.height) * k, isFilled = element.buttonLook == .disc, isRound = isFilled || element.buttonLook == .ring || element.buttonLook == .discs
        Button {
            guard let track, !track.title.isEmpty, let view = anchor.view else { return NSSound.beep() }
            NSSharingServicePicker(items: Music.shared(track)).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        } label: {
            ZStack {
                if isFilled { Circle().fill(color) }
                if element.buttonLook == .discs { Circle().fill(color.opacity(0.16)) }
                if element.buttonLook == .ring { Circle().strokeBorder(color, lineWidth: max(1, side * 0.05)) }
                Image(systemName: "square.and.arrow.up").font(.system(size: side * (isRound ? 0.42 : 0.68), weight: .medium)).offset(y: side * (isRound ? -0.03 : -0.02))
                    .foregroundColor(isFilled ? Color(nsColor: NSColor(color).luminance > 0.45 ? NSColor(white: 0.08, alpha: 1) : .white) : color)
            }
            .frame(width: side, height: side).background { if isLive { Spot(anchor: anchor) } }
        }
        .buttonStyle(Pressed()).opacity(track == nil ? 0.45 : 1).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel(L("Share this song"))
    }
}

private struct SongButtons: View {
    let state: PlayerState?
    let isPlaying: Bool
    let element: Element
    let color: Color, color2: Color
    let k: Double
    let perform: (Music.Command) -> Void

    var body: some View {
        let count = element.buttonSet == .play ? 1.0 : element.buttonSet == .three ? 3 : 5, gaps = (count - 1) * 0.3 * element.rowSpace
        // The largest that fits both ways.
        let side = min(element.height, element.width / (count == 1 ? 1 : 1 + (count - 1) * 0.72 + gaps)) * k
        HStack(spacing: side * 0.3 * element.rowSpace) {
            if element.buttonSet == .five { small("shuffle", side, L("Shuffle"), .shuffle, 0.3, isOn: state?.shuffles == true) }
            if element.buttonSet != .play { small(element.endIcons ? "backward.end.fill" : "backward.fill", side, L("Previous song"), .back, 0.38) }
            main(side)
            if element.buttonSet != .play { small(element.endIcons ? "forward.end.fill" : "forward.fill", side, L("Next song"), .next, 0.38) }
            if element.buttonSet == .five { small("repeat", side, L("Repeat"), .loop, 0.3, isOn: state?.repeats == true) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func main(_ side: Double) -> some View {
        let isFilled = element.buttonLook == .disc || element.buttonLook == .discs, isBare = element.buttonLook == .plain
        let ink = isFilled ? Color(nsColor: NSColor(color2).luminance > 0.45 ? NSColor(white: 0.08, alpha: 1) : .white) : color2
        return Button { perform(.toggle) } label: {
            ZStack {
                if isFilled { Circle().fill(color2) }
                if element.buttonLook == .ring { Circle().strokeBorder(color2, lineWidth: max(1, side * 0.05)) }
                Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.system(size: side * (isBare ? 0.78 : 0.42))).foregroundColor(ink)
                    // A triangle looks to be in the middle a bit to the right of it.
                    .offset(x: isPlaying || isBare ? 0 : side * 0.03)
            }
            .frame(width: side, height: side)
        }
        .buttonStyle(Pressed()).accessibilityLabel(isPlaying ? L("Pause") : L("Play"))
    }

    private func small(_ icon: String, _ side: Double, _ title: String, _ command: Music.Command, _ size: Double, isOn: Bool? = nil) -> some View {
        let box = side * 0.72
        return Button { perform(command) } label: {
            ZStack {
                if element.buttonLook == .discs { Circle().fill(color.opacity(0.16)) }
                Image(systemName: icon).font(.system(size: side * size * (element.buttonLook == .discs ? 0.85 : 1.1), weight: isOn == nil ? .regular : .semibold)).foregroundColor(isOn == true ? color2 : color.opacity(isOn == nil ? 1 : 0.6))
                if isOn == true { Circle().fill(color2).frame(width: side * 0.07, height: side * 0.07).offset(y: side * 0.27) }
            }
            .frame(width: box, height: box)
        }
        .buttonStyle(Pressed()).accessibilityLabel(title).accessibilityAddTraits(isOn == true ? .isSelected : [])
    }
}

// MARK: - A record

/// A record with the cover in the middle. macOS turns the finished picture, so it costs Widiko nothing.
private struct RecordView: View {
    let image: NSImage?
    let colour: Color
    let side: Double
    let turns: Bool
    let isLive: Bool

    var body: some View {
        ZStack {
            if isLive { TurningRecord(image: image, colour: NSColor(colour), side: side, turns: turns) } else if let picture = Self.picture(image, NSColor(colour), side) { Image(decorative: picture, scale: 1).resizable().interpolation(.high) }
            // The light stays in its place while the record turns.
            Circle().fill(AngularGradient(colors: [.white.opacity(0.13), .clear, .clear, .white.opacity(0.13), .clear, .clear, .white.opacity(0.13)], center: .center))
                .mask(Circle().strokeBorder(lineWidth: side * 0.235)).allowsHitTesting(false)
        }
        .frame(width: side, height: side).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static func picture(_ image: NSImage?, _ colour: NSColor, _ side: Double) -> CGImage? {
        let pixels = min(max(16, side * 2), 1200), all = CGRect(x: 0, y: 0, width: pixels, height: pixels), middle = CGPoint(x: pixels / 2, y: pixels / 2)
        guard let context = CGContext(data: nil, width: Int(pixels), height: Int(pixels), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func circle(_ part: Double) -> CGRect { CGRect(x: middle.x - pixels * part / 2, y: middle.y - pixels * part / 2, width: pixels * part, height: pixels * part) }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(gray: 0.06, alpha: 1))
        context.fillEllipse(in: all.insetBy(dx: 1, dy: 1))
        context.setLineWidth(max(0.6, pixels * 0.0025))
        for line in 0..<14 {
            context.setStrokeColor(CGColor(gray: 1, alpha: line % 4 == 0 ? 0.13 : 0.06))
            context.strokeEllipse(in: circle(0.58 + Double(line) * 0.029))
        }
        context.saveGState()
        context.addEllipse(in: circle(0.53))
        context.clip()
        if let cover = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let scale = pixels * 0.53 / Double(min(cover.width, cover.height)), size = CGSize(width: Double(cover.width) * scale, height: Double(cover.height) * scale)
            context.draw(cover, in: CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height))
        } else {
            context.setFillColor(colour.cgColor)
            context.fill(all)
            // Without a cover something has to show that it turns.
            context.setFillColor(CGColor(gray: 0, alpha: 0.18))
            context.fill(CGRect(x: 0, y: 0, width: pixels / 2, height: pixels))
        }
        context.restoreGState()
        context.setFillColor(CGColor(gray: 0.06, alpha: 1))
        context.fillEllipse(in: circle(0.05))
        return context.makeImage()
    }
}

private struct TurningRecord: NSViewRepresentable {
    let image: NSImage?
    let colour: NSColor
    let side: Double
    let turns: Bool

    final class RecordLayerView: NSView {
        private let disc = CALayer()
        private var state: (image: NSImage?, colour: NSColor, side: Double)?
        private var turns = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.addSublayer(disc)
            disc.speed = 0
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // A frame means nothing for a layer that is turned.
            (disc.bounds, disc.position) = (CGRect(origin: .zero, size: bounds.size), CGPoint(x: bounds.midX, y: bounds.midY))
            CATransaction.commit()
        }

        func show(_ image: NSImage?, _ colour: NSColor, _ side: Double, _ turns: Bool) {
            if state == nil || state?.image !== image || state?.colour != colour || state?.side != side {
                state = (image, colour, side)
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                disc.contents = RecordView.picture(image, colour, side)
                CATransaction.commit()
            }
            let turns = turns && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            guard turns != self.turns else { return }
            self.turns = turns
            if turns {
                if disc.animation(forKey: "turn") == nil {
                    let turn = CABasicAnimation(keyPath: "transform.rotation.z")
                    (turn.fromValue, turn.toValue, turn.duration, turn.repeatCount, turn.isRemovedOnCompletion) = (0, -2 * Double.pi, 8, .infinity, false)
                    turn.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                    disc.add(turn, forKey: "turn")
                }
                let stopped = disc.timeOffset
                (disc.speed, disc.timeOffset, disc.beginTime) = (1, 0, 0)
                disc.beginTime = disc.convertTime(CACurrentMediaTime(), from: nil) - stopped
            } else {
                // Stands still where it was, and goes on from there.
                disc.timeOffset = disc.convertTime(CACurrentMediaTime(), from: nil)
                disc.speed = 0
            }
        }
    }

    func makeNSView(context: Context) -> RecordLayerView { RecordLayerView() }
    func updateNSView(_ view: RecordLayerView, context: Context) { view.show(image, colour, side, turns) }
}

// MARK: - Waves

/// Bars that move while a song plays. Only for the look: Widiko never listens to the sound of the Mac.
private struct SongWaves: View {
    let element: Element
    let color: Color, color2: Color
    let k: Double
    let isPlaying: Bool, isLive: Bool

    var body: some View {
        if isLive {
            MovingWaves(count: element.waveCount, look: element.waveLook, round: element.roundEnds, colours: [NSColor(color), NSColor(color2)], angle: element.angle, plays: isPlaying)
        } else {
            LinearGradient(colors: [color, color2], angle: element.angle).mask(Canvas { context, size in
                for bar in Self.bars(element.waveCount, element.waveLook, size) { context.fill(Path(roundedRect: bar, cornerRadius: element.roundEnds ? bar.width / 2 : 0), with: .color(.black)) }
            })
        }
    }

    /// Always the same "random" height for a bar, higher in the middle.
    static func height(_ index: Int, _ count: Int) -> Double {
        let value = sin(Double(index) * 12.9898 + 4.1) * 43758.5453, chance = value - floor(value), middle = 1 - abs(Double(index) + 0.5 - Double(count) / 2) / (Double(count) / 2)
        return min(1, 0.18 + chance * 0.55 + middle * 0.3)
    }

    static func bars(_ count: Int, _ look: WaveLook, _ size: CGSize) -> [CGRect] {
        let step = size.width / Double(max(1, count)), width = step * 0.6
        return (0..<count).map { index in
            let high = max(min(width, size.height), size.height * height(index, count))
            return CGRect(x: step * (Double(index) + 0.2), y: look == .bars ? size.height - high : (size.height - high) / 2, width: width, height: high)
        }
    }

    private struct MovingWaves: NSViewRepresentable {
        let count: Int
        let look: WaveLook
        let round: Bool
        let colours: [NSColor]
        let angle: Double
        let plays: Bool

        final class WavesView: NSView {
            private let gradient = CAGradientLayer(), shape = CALayer()
            private var waves: MovingWaves?
            private var drawnSize = CGSize.zero

            override init(frame: NSRect) {
                super.init(frame: frame)
                wantsLayer = true
                layer?.addSublayer(gradient)
                gradient.mask = shape
            }

            @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

            override func hitTest(_ point: NSPoint) -> NSView? { nil }

            override func layout() {
                super.layout()
                if bounds.size != drawnSize { build() }
            }

            func show(_ new: MovingWaves) {
                let old = waves
                waves = new
                if let old, (old.count, old.look, old.round, old.plays) == (new.count, new.look, new.round, new.plays) { colour() } else { build() }
            }

            private func colour() {
                guard let waves else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                let a = waves.angle * .pi / 180, x = sin(a), y = cos(a), reach = 0.5 / max(abs(x), abs(y))
                gradient.colors = waves.colours.map(\.cgColor)
                // Layers count from the bottom.
                (gradient.startPoint, gradient.endPoint) = (CGPoint(x: 0.5 - x * reach, y: 0.5 + y * reach), CGPoint(x: 0.5 + x * reach, y: 0.5 - y * reach))
                CATransaction.commit()
            }

            private func build() {
                guard let waves, bounds.width > 0, bounds.height > 0 else { return }
                drawnSize = bounds.size
                colour()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                (gradient.frame, shape.frame) = (bounds, bounds)
                shape.sublayers = nil
                let moves = waves.plays && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                for (index, bar) in SongWaves.bars(waves.count, waves.look, bounds.size).enumerated() {
                    let layer = CALayer(), low = max(bar.width, bar.height * 0.25)
                    layer.backgroundColor = .black
                    layer.cornerRadius = waves.round ? bar.width / 2 : 0
                    layer.anchorPoint = CGPoint(x: 0.5, y: waves.look == .bars ? 0 : 0.5)
                    layer.bounds = CGRect(x: 0, y: 0, width: bar.width, height: waves.plays ? bar.height : low)
                    layer.position = CGPoint(x: bar.midX, y: waves.look == .bars ? 0 : bounds.midY)
                    shape.addSublayer(layer)
                    guard moves else { continue }
                    let jump = CABasicAnimation(keyPath: "bounds.size.height")
                    (jump.fromValue, jump.toValue, jump.autoreverses, jump.repeatCount, jump.isRemovedOnCompletion) = (low, bar.height, true, .infinity, false)
                    jump.duration = 0.45 + SongWaves.height(index * 7 + 3, waves.count) * 0.55
                    jump.timeOffset = SongWaves.height(index * 3 + 1, waves.count) * 2
                    jump.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    jump.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 24)
                    layer.add(jump, forKey: "jump")
                }
                CATransaction.commit()
            }
        }

        func makeNSView(context: Context) -> WavesView { WavesView() }
        func updateNSView(_ view: WavesView, context: Context) { view.show(self) }
    }
}
