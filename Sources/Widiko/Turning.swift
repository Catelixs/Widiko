import AppKit
import SwiftUI

/// Turning a whole widget. It turns around its middle, so its place stays the same; `Desktop.frame` is the
/// upright rectangle around it, which is what lining up and finding a free place work with.
extension Widget {
    /// Its size on the desktop, without the turn.
    var size: CGSize { CGSize(width: width * scale, height: height * scale) }
    /// The room it takes there.
    var box: CGSize { Self.box(size, rotation) }

    static func box(_ size: CGSize, _ degrees: Double) -> CGSize {
        guard degrees != 0 else { return size }
        let a = degrees * .pi / 180, c = abs(cos(a)), s = abs(sin(a))
        return CGSize(width: size.width * c + size.height * s, height: size.width * s + size.height * c)
    }

    /// The same direction between -180 and 180, so 270 and -90 are both right.
    static func direction(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return 0 }
        let rest = degrees.remainder(dividingBy: 360)
        // Half a turn is written as 180, not as -180.
        return rest == -180 ? 180 : rest == 0 ? 0 : rest
    }

    /// The direction to draw it in. macOS cannot measure its own views (a note, moving colours) when they are turned
    /// exactly 45 or 135 degrees and stops the app, so then it is a thousandth beside it, which nobody can see.
    /// `parts` are the directions of what is turned once more inside it.
    static func drawn(_ degrees: Double, parts: [Double] = []) -> Double {
        ([0] + parts).contains { abs(abs((degrees + $0).remainder(dividingBy: 90)) - 45) < 0.0005 } ? degrees + 0.001 : degrees
    }

    /// Where the mouse turns it to: whole degrees, and a little pull towards straight and slanting.
    static func turned(_ start: Double, by degrees: Double, keys: NSEvent.ModifierFlags) -> Double {
        let wish = start + degrees
        if keys.contains(.shift) { return direction((wish / 15).rounded() * 15) }
        let near = (wish / 45).rounded() * 45
        return direction(!keys.contains(.command) && abs(wish - near) <= 3 ? near : wish.rounded())
    }
}

extension Desktop {
    /// Whether the widget itself is there, and not only an empty corner next to a turned one.
    static func covers(_ widget: Widget, _ point: CGPoint, room: Double = 0) -> Bool {
        let frame = frame(of: widget), a = widget.rotation * .pi / 180, x = point.x - frame.midX, y = frame.midY - point.y
        return abs(x * cos(a) + y * sin(a)) <= widget.size.width / 2 + room && abs(y * cos(a) - x * sin(a)) <= widget.size.height / 2 + room
    }

    /// The angle of a point around the middle, clockwise. `y` counts from the top.
    static func angle(_ point: CGPoint, around middle: CGPoint) -> Double { atan2(point.y - middle.y, point.x - middle.x) * 180 / .pi }
}

/// Puts a widget in the rectangle around it when it is turned.
struct Turned: ViewModifier {
    let widget: Widget
    let theme: Theme
    let k: Double
    let stage: Stage
    let degrees: Double
    let sky: SkyMask?

    func body(content: Content) -> some View {
        let size = CGSize(width: widget.width * k, height: widget.height * k), box = Widget.box(size, degrees), backdrop = widget.backdrop
        content.rotationEffect(.degrees(degrees))
            .background {
                // macOS makes the glass and only does that upright, so here its outline is turned instead.
                if degrees != 0, sky == nil, backdrop.glass, backdrop.shape != .none, stage == .desktop || stage == .canvas {
                    Glass(outline: Outline(shape: backdrop.shape, radius: backdrop.cornerRadius * k, corners: backdrop.corners), dark: theme.isDark, behindWindow: stage == .desktop, inner: size, degrees: degrees)
                        .frame(width: box.width, height: box.height).opacity(widget.opacity)
                }
            }
            .frame(width: box.width, height: box.height)
            // The landscape stays upright.
            .modifier(BehindLandscape(sky: degrees != 0 ? sky : nil))
    }
}

/// The round button at the corner that turns a widget.
struct TurnButton: View {
    @Environment(\.style) private var style

    var body: some View {
        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 9, weight: .bold)).foregroundColor(style.onAccent)
            .frame(width: 18, height: 18).background(Circle().fill(style.accentColor)).overlay(Circle().stroke(Color.white, lineWidth: 1.5))
            .padding(3).contentShape(Circle())
    }
}

/// How far it is turned, while turning.
struct Degrees: View {
    let value: Double
    static func text(_ value: Double) -> String { "\(value.whole)°" }

    var body: some View {
        Text(Self.text(value)).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundColor(.white)
            .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Color.black.opacity(0.8))).fixedSize().allowsHitTesting(false)
    }
}

/// A quarter to the left or the right, or straight again.
enum QuarterTurn: CaseIterable {
    case right, left, straight

    var title: String { switch self { case .right: return L("A quarter to the right"); case .left: return L("A quarter to the left"); case .straight: return L("Straight") } }
    func from(_ degrees: Double) -> Double { switch self { case .right: return Widget.direction(degrees + 90); case .left: return Widget.direction(degrees - 90); case .straight: return 0 } }
}

struct TurnMenu: View {
    let widget: Widget
    var body: some View {
        Menu(L("Rotate")) { ForEach(QuarterTurn.allCases, id: \.self) { turn in Button(turn.title) { Store.shared.changeWidget(widget.id) { $0.rotation = turn.from($0.rotation) } } } }
    }
}

/// The slider for it, with a field to type the degrees in.
struct RotationAmount: View {
    let widget: Widget
    var body: some View {
        Amount(title: L("Rotation"), value: Binding(get: { Store.shared.widget(widget.id)?.rotation ?? widget.rotation }, set: { new in Store.shared.changeWidget(widget.id, group: "turn\(widget.id)") { $0.rotation = Widget.direction(new) } }),
               range: -180...180, degrees: true, reset: widget.rotation == 0 ? nil : { Store.shared.changeWidget(widget.id) { $0.rotation = 0 } })
    }
}
