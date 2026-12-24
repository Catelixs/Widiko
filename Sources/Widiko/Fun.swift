import SwiftUI

// A plant that grows with your habits, a pet that sleeps at night, and a small game. Nothing here moves by itself, so it costs nothing.

// MARK: - Plant

enum Plant {
    /// From 0 to 1: how many of the last thirty days had a habit. Three weeks out of thirty days is enough for a flower.
    static func growth(_ habits: some Collection<Set<String>>, now: Date) -> Double {
        let days = habits.reduce(into: Set<String>()) { $0.formUnion($1) }
        return min(1, Double((0..<30).filter { days.contains(Live.day(now, $0)) }.count) / 21)
    }

    /// Nothing done for three whole days.
    static func isThirsty(_ habits: some Collection<Set<String>>, now: Date) -> Bool {
        let days = habits.reduce(into: Set<String>()) { $0.formUnion($1) }
        return !days.isEmpty && !(0...3).contains { days.contains(Live.day(now, $0)) }
    }
}

struct PlantView: View {
    let element: Element
    let color: Color, color2: Color, pot: Color
    let growth: Double
    let isThirsty: Bool

    var body: some View {
        Canvas { context, size in
            // Drawn in a box of 100 by 120.
            let s = min(size.width / 100, size.height / 120)
            context.translateBy(x: (size.width - 100 * s) / 2, y: size.height - 120 * s)
            context.scaleBy(x: s, y: s)
            let height = 14 + 62 * growth, foot = CGPoint(x: 50, y: 92), lean = isThirsty ? 16.0 : 3
            func spot(_ t: Double) -> CGPoint {
                // Along a soft curve; without water the top hangs over.
                let x = foot.x + sin(t * .pi * 0.9) * lean * (isThirsty ? 1 : 0.8), y = foot.y - height * (isThirsty ? sin(t * 1.9) * 0.86 : t)
                return CGPoint(x: x, y: y)
            }
            var stem = Path()
            stem.move(to: foot)
            for step in 1...24 { stem.addLine(to: spot(Double(step) / 24)) }
            context.stroke(stem, with: .color(color2), style: StrokeStyle(lineWidth: 2 + growth * 1.6, lineCap: .round, lineJoin: .round))

            func leaf(_ at: CGPoint, _ angle: Double, _ length: Double, _ shade: Double) {
                var part = context
                part.translateBy(x: at.x, y: at.y)
                part.rotate(by: .degrees(angle))
                var path = Path()
                path.move(to: .zero)
                path.addCurve(to: CGPoint(x: length, y: 0), control1: CGPoint(x: length * 0.25, y: -length * 0.42), control2: CGPoint(x: length * 0.75, y: -length * 0.34))
                path.addCurve(to: .zero, control1: CGPoint(x: length * 0.75, y: length * 0.2), control2: CGPoint(x: length * 0.25, y: length * 0.26))
                part.fill(path, with: .color(color2))
                part.fill(path, with: .color(.black.opacity(shade)))
                var vein = Path()
                vein.move(to: CGPoint(x: length * 0.08, y: 0))
                vein.addQuadCurve(to: CGPoint(x: length * 0.84, y: 0), control: CGPoint(x: length * 0.5, y: -length * 0.05))
                part.stroke(vein, with: .color(.white.opacity(0.28)), lineWidth: 0.8)
            }
            let pairs = 1 + Int((growth * 4.99).rounded(.down)), droop = isThirsty ? 38.0 : 0
            for pair in 0..<pairs {
                let t = 0.24 + 0.72 * Double(pair + 1) / Double(pairs + (growth >= 1 ? 1 : 0)), length = (10 + 17 * growth) * (1.12 - 0.42 * Double(pair) / Double(max(1, pairs - 1) + 1)), at = spot(min(1, t))
                leaf(at, -34 + droop + Double(pair) * 2, length, pair % 2 == 0 ? 0 : 0.1)
                leaf(spot(max(0.12, min(1, t) - 0.06)), 214 - droop - Double(pair) * 2, length * 0.94, pair % 2 == 0 ? 0.14 : 0.04)
            }
            if growth >= 1 {
                let middle = spot(1)
                for petal in 0..<6 {
                    var part = context
                    part.translateBy(x: middle.x, y: middle.y)
                    part.rotate(by: .degrees(Double(petal) * 60 + 15))
                    part.fill(Path(ellipseIn: CGRect(x: -4.6, y: -14.5, width: 9.2, height: 13)), with: .color(color))
                    part.fill(Path(ellipseIn: CGRect(x: -4.6, y: -14.5, width: 9.2, height: 13)), with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.16)]), startPoint: CGPoint(x: 0, y: -14), endPoint: CGPoint(x: 0, y: 0)))
                }
                context.fill(Path(ellipseIn: CGRect(x: middle.x - 4.6, y: middle.y - 4.6, width: 9.2, height: 9.2)), with: .color(Color(hex: "#FFC845FF")))
            }
            var body = Path()
            body.move(to: CGPoint(x: 31, y: 94))
            body.addLine(to: CGPoint(x: 69, y: 94))
            body.addLine(to: CGPoint(x: 64.5, y: 115))
            body.addQuadCurve(to: CGPoint(x: 60.5, y: 118), control: CGPoint(x: 63.8, y: 118))
            body.addLine(to: CGPoint(x: 39.5, y: 118))
            body.addQuadCurve(to: CGPoint(x: 35.5, y: 115), control: CGPoint(x: 36.2, y: 118))
            body.closeSubpath()
            let rim = Path(roundedRect: CGRect(x: 28, y: 88, width: 44, height: 8.5), cornerRadius: 2.6)
            context.fill(body, with: .color(pot))
            context.fill(body, with: .linearGradient(Gradient(colors: [.black.opacity(0.22), .clear, .black.opacity(0.1)]), startPoint: CGPoint(x: 31, y: 100), endPoint: CGPoint(x: 69, y: 100)))
            context.fill(rim, with: .color(pot))
            context.fill(rim, with: .color(.white.opacity(0.16)))
        }
    }
}

// MARK: - Pet

enum PetKind: String, Codable, CaseIterable {
    case cat, dog, bunny, bear

    var title: String {
        switch self {
        case .cat: return L("Cat")
        case .dog: return L("Dog")
        case .bunny: return L("Rabbit")
        case .bear: return L("Bear")
        }
    }
}

struct PetView: View {
    let element: Element
    let color: Color, color2: Color
    let k: Double
    let sample: Bool
    @Local private var isHappy = false
    @Local private var visits = 0

    static func sleeps(_ now: Date, calendar: Calendar = .current) -> Bool { let hour = calendar.component(.hour, from: now); return hour >= 22 || hour < 7 }

    var body: some View {
        TimelineView(.everyMinute) { time in
            // It looks around a little: another side every few minutes.
            let minute = Calendar.current.component(.minute, from: time.date), sleeps = !sample && !isHappy && Self.sleeps(time.date), look = sample ? 0.0 : [0, 1.6, 0, -1.6][minute / 3 % 4]
            Button(action: stroke) {
                Canvas { context, size in draw(&context, size, sleeps: sleeps, look: look) }.contentShape(Rectangle())
                    .scaleEffect(isHappy ? 1.05 : 1, anchor: .bottom)
                    .overlay(alignment: .topTrailing) {
                        if isHappy { Image(systemName: "heart.fill").font(.system(size: element.width * 0.13 * k)).foregroundColor(Color(hex: "#FF5C7AFF")).transition(.scale.combined(with: .opacity)) }
                    }
            }
            .buttonStyle(.plain).accessibilityLabel(L("Stroke the %@", element.pet.title.lowercased()))
        }
    }

    private func stroke() {
        visits += 1
        let visit = visits
        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { isHappy = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if visit == visits { withAnimation(.easeOut(duration: 0.3)) { isHappy = false } } }
    }

    /// In a box of 100 by 100.
    private func draw(_ context: inout GraphicsContext, _ size: CGSize, sleeps: Bool, look: Double) {
        let s = min(size.width, size.height) / 100
        context.translateBy(x: (size.width - 100 * s) / 2, y: (size.height - 100 * s) / 2)
        context.scaleBy(x: s, y: s)
        // Never the same darkness as the fur.
        let isDark = NSColor(color).luminance < 0.35, ink: Color = isDark ? .white : Color(hex: "#2A2426FF"), inside = Color(hex: "#FF9DA8FF")
        let muzzle: Color = isDark ? .white.opacity(0.16) : .white.opacity(0.6)
        func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Path { Path(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)) }
        func mirrored(_ body: (inout GraphicsContext) -> Void) {
            for side in [1.0, -1.0] {
                var half = context
                half.translateBy(x: 50, y: 0)
                half.scaleBy(x: side, y: 1)
                body(&half)
            }
        }
        // Ears
        mirrored { half in
            switch element.pet {
            case .cat:
                func ear(_ inset: Double) -> Path {
                    var path = Path()
                    path.move(to: CGPoint(x: 10 + inset, y: 34))
                    path.addQuadCurve(to: CGPoint(x: 31.5, y: 9 + inset * 1.7), control: CGPoint(x: 19 + inset * 0.6, y: 17 + inset))
                    path.addQuadCurve(to: CGPoint(x: 39 - inset, y: 44), control: CGPoint(x: 39 - inset * 0.8, y: 20 + inset))
                    path.closeSubpath()
                    return path
                }
                half.fill(ear(0), with: .color(color))
                half.fill(ear(5), with: .color(inside.opacity(0.75)))
            case .dog:
                var path = Path()
                path.move(to: CGPoint(x: 20, y: 24))
                path.addCurve(to: CGPoint(x: 45, y: 62), control1: CGPoint(x: 42, y: 14), control2: CGPoint(x: 52, y: 44))
                path.addCurve(to: CGPoint(x: 30, y: 48), control1: CGPoint(x: 40, y: 72), control2: CGPoint(x: 31, y: 62))
                path.closeSubpath()
                half.fill(path, with: .color(color))
                half.fill(path, with: .color(isDark ? .white.opacity(0.14) : .black.opacity(0.22)))
            case .bunny:
                half.rotate(by: .degrees(9))
                half.fill(oval(18, 21, 17, 44), with: .color(color))
                half.fill(oval(18, 23, 8, 32), with: .color(inside.opacity(0.75)))
            case .bear:
                half.fill(oval(27, 25, 24, 24), with: .color(color))
                half.fill(oval(27, 26, 13, 13), with: .color(inside.opacity(0.7)))
            }
        }
        let head = Path(roundedRect: CGRect(x: 12, y: 25, width: 76, height: 66), cornerSize: CGSize(width: 36, height: 32), style: .continuous)
        context.fill(head, with: .color(color))
        context.fill(head, with: .linearGradient(Gradient(colors: [.white.opacity(0.1), .clear, .black.opacity(0.1)]), startPoint: CGPoint(x: 50, y: 25), endPoint: CGPoint(x: 50, y: 91)))
        if element.pet == .dog { context.fill(oval(66, 53, 25, 27), with: .color(isDark ? .white.opacity(0.14) : .black.opacity(0.14))) }
        context.fill(oval(50, 72, 36, 26), with: .color(muzzle))
        // Eyes
        for x in [33.0, 67.0] {
            if sleeps || isHappy {
                var lid = Path()
                lid.move(to: CGPoint(x: x - 6, y: 55))
                lid.addQuadCurve(to: CGPoint(x: x + 6, y: 55), control: CGPoint(x: x, y: isHappy ? 46 : 62))
                context.stroke(lid, with: .color(ink), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
            } else {
                context.fill(oval(x + look, 55, 10.5, 12), with: .color(ink))
                context.fill(oval(x + look + 2, 52.4, 3.6, 3.6), with: .color(isDark ? .black.opacity(0.8) : .white))
            }
        }
        for x in [24.0, 76.0] { context.fill(oval(x, 66, 10, 6), with: .color(inside.opacity(0.5))) }
        // Nose and mouth
        var nose = Path()
        nose.move(to: CGPoint(x: 45.4, y: 65))
        nose.addQuadCurve(to: CGPoint(x: 54.6, y: 65), control: CGPoint(x: 50, y: 62.6))
        nose.addQuadCurve(to: CGPoint(x: 50, y: 70.5), control: CGPoint(x: 54, y: 69.6))
        nose.addQuadCurve(to: CGPoint(x: 45.4, y: 65), control: CGPoint(x: 46, y: 69.6))
        context.fill(nose, with: .color(element.pet == .cat || element.pet == .bunny ? inside : ink))
        var mouth = Path()
        mouth.move(to: CGPoint(x: 43, y: 74))
        mouth.addQuadCurve(to: CGPoint(x: 50, y: 74), control: CGPoint(x: 46.5, y: 78.5))
        mouth.addQuadCurve(to: CGPoint(x: 57, y: 74), control: CGPoint(x: 53.5, y: 78.5))
        context.stroke(mouth, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        if element.pet == .cat {
            for (y, tilt) in [(68.0, -2.0), (73, 2)] {
                for side in [-1.0, 1] {
                    var hair = Path()
                    hair.move(to: CGPoint(x: 50 + side * 21, y: y))
                    hair.addLine(to: CGPoint(x: 50 + side * 37, y: y + tilt))
                    context.stroke(hair, with: .color(ink.opacity(0.45)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                }
            }
        }
        // A collar in the second colour
        var collar = Path()
        collar.move(to: CGPoint(x: 29, y: 88.6))
        collar.addQuadCurve(to: CGPoint(x: 71, y: 88.6), control: CGPoint(x: 50, y: 95.5))
        context.stroke(collar, with: .color(color2), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        context.fill(oval(50, 94, 8, 8), with: .color(Color(hex: "#FFC845FF")))
        if sleeps {
            for (index, place) in [(81.0, 24.0, 9.0), (90, 13, 12)].enumerated() {
                context.draw(Text("z").font(.system(size: place.2, weight: .bold, design: .rounded)).foregroundColor(color2.opacity(index == 0 ? 0.7 : 1)), at: CGPoint(x: place.0, y: place.1))
            }
        }
    }
}

// MARK: - Game

/// Three in a row, against your Mac.
struct Board: Equatable {
    /// 0 is empty, 1 is you, 2 is the Mac.
    var cells = [Int](repeating: 0, count: 9)

    static let lines = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]]
    var line: [Int]? { Self.lines.first { cells[$0[0]] != 0 && cells[$0[0]] == cells[$0[1]] && cells[$0[1]] == cells[$0[2]] } }
    var winner: Int { line.map { cells[$0[0]] } ?? 0 }
    var isFull: Bool { !cells.contains(0) }
    var isOver: Bool { winner != 0 || isFull }
    var free: [Int] { cells.indices.filter { cells[$0] == 0 } }

    /// Sees what wins and what has to be stopped, but does not look further ahead: it can be beaten.
    func reply() -> Int? {
        func finish(_ who: Int) -> Int? { free.first { var new = self; new.cells[$0] = who; return new.winner == who } }
        return finish(2) ?? finish(1) ?? (cells[4] == 0 && Bool.random() ? 4 : free.randomElement())
    }
}

struct GameView: View {
    let element: Element
    let color: Color, color2: Color, soft: Color
    let k: Double
    let sample: Bool
    @Local private var board = Board()
    @Local private var score = [0, 0]
    @Local private var isThinking = false
    /// Who begins changes every game.
    @Local private var games = 0

    var body: some View {
        let board = sample ? Board(cells: [1, 0, 2, 0, 1, 0, 2, 0, 1]) : board, size = element.fontSize * k
        VStack(spacing: size * 0.35) {
            if element.showsTitle {
                HStack {
                    Text(L("You %@", String(sample ? 3 : score[0]))).foregroundColor(color2)
                    Spacer(minLength: 4)
                    Text(L("Mac %@", String(sample ? 1 : score[1]))).foregroundColor(soft)
                }
                .font(Fonts.font(element, k)).lineLimit(1).minimumScaleFactor(0.6)
            }
            GeometryReader { space in
                let side = min(space.size.width, space.size.height), gap = side * 0.035, cell = (side - gap * 2) / 3
                VStack(spacing: gap) {
                    ForEach(0..<3, id: \.self) { row in
                        HStack(spacing: gap) { ForEach(0..<3, id: \.self) { square(row * 3 + $0, board, cell) } }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func square(_ index: Int, _ board: Board, _ side: Double) -> some View {
        let who = board.cells[index], wins = board.line?.contains(index) == true
        return Button { choose(index) } label: {
            RoundedRectangle(cornerRadius: side * 0.2, style: .continuous).fill(wins ? (who == 1 ? color2 : color).opacity(0.3) : color.opacity(0.1))
                .overlay {
                    if who == 1 { Image(systemName: "xmark").font(.system(size: side * 0.52, weight: .bold)).foregroundColor(color2) }
                    if who == 2 { Image(systemName: "circle").font(.system(size: side * 0.52, weight: .bold)).foregroundColor(color) }
                }
                .opacity(board.isOver && board.line != nil && !wins ? 0.5 : 1).frame(width: side, height: side)
        }
        .buttonStyle(Pressed()).accessibilityLabel(L("Square %@", String(index + 1))).accessibilityValue(who == 1 ? "X" : who == 2 ? "O" : L("Empty"))
    }

    private func choose(_ index: Int) {
        guard !isThinking else { return }
        guard !board.isOver else {
            // A click after the end begins again.
            board = Board()
            games += 1
            if games % 2 == 1 { answer() }
            return
        }
        guard board.cells[index] == 0 else { return }
        board.cells[index] = 1
        if board.winner == 1 { score[0] += 1 }
        if !board.isOver { answer() }
    }

    private func answer() {
        isThinking = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            isThinking = false
            guard let index = board.reply() else { return }
            board.cells[index] = 2
            if board.winner == 2 { score[1] += 1 }
        }
    }
}
