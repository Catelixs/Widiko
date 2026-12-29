import SwiftUI

/// Where the sun is between rising and setting, and after that how far the night is.
struct SunPath: Equatable {
    var isDay: Bool
    /// 0 where it comes up, 1 where it goes down.
    var progress: Double
    /// Seconds until the sun sets, or until it rises.
    var left: Double
    /// Seconds since the last time it rose or set.
    var passed: Double
    var from: Date, to: Date

    /// Nil when the sun does not rise or set there now, or when nothing is known.
    init?(_ days: [Forecast.Day], now: Date) {
        let known = days.compactMap { day in day.sunrise.flatMap { up in day.sunset.flatMap { down in up < down ? (up: up, down: down) : nil } } }
        if let today = known.last(where: { $0.up <= now && now < $0.down }) {
            (isDay, from, to) = (true, today.up, today.down)
        } else {
            // The first and the last day have no neighbour; a day earlier or later is a minute or two off.
            let day = 86_400.0, last = known.last { $0.down <= now }, next = known.first { $0.up > now }
            guard let before = last?.down ?? next?.down.addingTimeInterval(-day), let after = next?.up ?? last?.up.addingTimeInterval(day), before <= now, now < after else { return nil }
            (isDay, from, to) = (false, before, after)
        }
        (left, passed) = (to.timeIntervalSince(now), now.timeIntervalSince(from))
        progress = passed / max(1, left + passed)
    }

    var words: String {
        let minutes = Int((left / 60).rounded(.up)), time = minutes < 60 ? L("%lld min", minutes) : L("%lldh %lldm", minutes / 60, minutes % 60)
        return isDay ? L("%@ of light left", time) : L("Sun up in %@", time)
    }

    /// The colours of the sky, from the top to the horizon.
    var sky: [Color] {
        typealias Shade = (Double, Double, Double)
        let night: [Shade] = [(0.03, 0.04, 0.16), (0.15, 0.14, 0.36)], day: [Shade] = [(0.09, 0.36, 0.74), (0.36, 0.66, 0.93)]
        let morning: [Shade] = [(0.23, 0.29, 0.58), (0.98, 0.62, 0.42)], evening: [Shade] = [(0.22, 0.14, 0.44), (0.96, 0.43, 0.37)]
        // Before the middle of the day or of the night the last change counts, after it the next.
        let isMorning = isDay == (progress < 0.5), far = min(left, passed) / (isDay ? 5400 : 3600)
        let t = min(1, max(0, far)), smooth = t * t * (3 - 2 * t)
        return zip(isMorning ? morning : evening, isDay ? day : night).map { a, b in
            Color(red: a.0 + (b.0 - a.0) * smooth, green: a.1 + (b.1 - a.1) * smooth, blue: a.2 + (b.2 - a.2) * smooth)
        }
    }
}

/// The sun on its way through the day. At night the moon takes the same way, in the shape it has that night.
struct SunPathView: View {
    let path: SunPath?
    let now: Date
    let element: Element
    let color: Color, color2: Color
    let shape: Outline

    var body: some View {
        GeometryReader { space in
            let w = space.size.width, h = space.size.height, fills = element.natural
            // Below the horizon there is room for words.
            let ground = h * 0.62, r = min(w * 0.42, ground) * 0.15
            let wide = min(w * 0.38, (ground - r * 2) * 1.9), high = min(ground - r * 2, wide)
            let line = max(1, min(w, h) * 0.014)
            ZStack(alignment: .topLeading) {
                if fills {
                    shape.fill(LinearGradient(colors: path?.sky ?? [Color(red: 0.15, green: 0.2, blue: 0.42), Color(red: 0.35, green: 0.42, blue: 0.65)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.66)))
                    if let path, !path.isDay { Stars().fill(.white).opacity(0.7 * min(1, min(path.left, path.passed) / 3600)).frame(width: w, height: ground).clipShape(shape) }
                }
                Arc(width: wide, height: high, ground: ground).stroke(color2.opacity(0.55), style: StrokeStyle(lineWidth: line, lineCap: .round, dash: [line * 0.1, line * 3]))
                if let path { Arc(width: wide, height: high, ground: ground).trim(from: 0, to: path.progress).stroke(color, style: StrokeStyle(lineWidth: line * 1.6, lineCap: .round)) }
                if fills {
                    Ground(line: ground).fill(LinearGradient(colors: [Color(red: 0.08, green: 0.11, blue: 0.24), Color(red: 0.05, green: 0.06, blue: 0.15)], startPoint: UnitPoint(x: 0.5, y: 0.6), endPoint: .bottom)).clipShape(shape)
                } else {
                    Capsule().fill(color2.opacity(0.4)).frame(width: w * 0.94, height: line).position(x: w / 2, y: ground)
                }
                if let path {
                    let a = Double.pi * (1 - path.progress), spot = CGPoint(x: w / 2 + cos(a) * wide, y: ground - sin(a) * high)
                    if path.isDay {
                        Circle().fill(RadialGradient(colors: [color.opacity(0.55), color.opacity(0)], center: .center, startRadius: r * 0.8, endRadius: r * 2.4)).frame(width: r * 4.8, height: r * 4.8).position(spot)
                        Circle().fill(color).frame(width: r * 2, height: r * 2).position(spot)
                    } else {
                        Circle().fill(fills ? Color(red: 0.12, green: 0.12, blue: 0.3) : .clear).frame(width: r * 2, height: r * 2).position(spot)
                        MoonView(moon: Moon(now), color: fills ? Color(hex: "#F3F1EAFF") : color, color2: fills ? Color(hex: "#B9B7B0FF") : color).frame(width: r * 2, height: r * 2).position(spot)
                    }
                }
            }
            .frame(width: w, height: h)
        }
        .accessibilityElement().accessibilityLabel(path?.words ?? L("Path of the sun"))
    }

    private struct Arc: Shape {
        let width: Double, height: Double, ground: Double

        func path(in rect: CGRect) -> Path {
            Path { path in
                for step in 0...90 {
                    let a = Double.pi * (1 - Double(step) / 90), p = CGPoint(x: rect.midX + cos(a) * width, y: ground - sin(a) * height)
                    if step == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
            }
        }
    }

    private struct Ground: Shape {
        let line: Double

        func path(in rect: CGRect) -> Path {
            Path { path in
                let bend = rect.height * 0.035
                path.move(to: CGPoint(x: rect.minX, y: line + bend))
                path.addQuadCurve(to: CGPoint(x: rect.maxX, y: line + bend), control: CGPoint(x: rect.midX, y: line - bend))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }

    private struct Stars: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                let r = min(rect.width, rect.height) * 0.007
                for (x, y, size) in [(0.08, 0.16, 1.2), (0.2, 0.38, 0.8), (0.27, 0.1, 0.9), (0.42, 0.45, 0.7), (0.47, 0.07, 0.8), (0.61, 0.33, 1), (0.7, 0.12, 0.7), (0.8, 0.42, 0.8), (0.9, 0.2, 1.2), (0.95, 0.55, 0.7), (0.05, 0.6, 0.8)] {
                    path.addEllipse(in: CGRect(x: rect.width * x - r * size, y: rect.height * y - r * size, width: r * size * 2, height: r * size * 2))
                }
            }
        }
    }
}
