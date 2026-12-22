#if DEBUG
import AppKit
import SwiftUI

/// `--plan-test <folder> <wallpapers…>`: draws what Widiko would make of every photo or video, to judge by eye,
/// and checks what can be measured. `WIDIKO_PLAN` limits it to one goal.
enum PlanTest {
    /// Every kind of screen, also next to another one, with and without a wallpaper that is known.
    static func screens() -> Int {
        var problems: [String: Int] = [:]
        let grey = CGContext(data: nil, width: 64, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        grey.setFillColor(NSColor.gray.cgColor)
        grey.fill(CGRect(x: 0, y: 0, width: 64, height: 40))
        for (w, h) in [(1024.0, 640.0), (1280, 800), (1512, 982), (1920, 1080), (3440, 1440), (1080, 1920), (5120, 2880), (800, 600)] {
            for x in [0.0, -w] {
                let frame = CGRect(x: x, y: 100, width: w, height: h), visible = CGRect(x: x + 60, y: 100, width: w - 60, height: h - 30)
                let clock = CGRect(x: frame.midX - w * 0.15, y: 100 + h * 0.58, width: w * 0.3, height: h * 0.2)
                for clocks in [[], [clock]] {
                    for scene in [nil, WallpaperScene([grey.makeImage()!], aspect: w / h)] {
                        for goal in Goal.allCases {
                            for amount in 0..<3 {
                                let name = "\(Int(w))x\(Int(h))", ideas = Arranger(key: "", frame: frame, visible: visible, clock: clocks, taken: [], scene: scene, focus: nil).ideas(goal, amount)
                                if ideas.isEmpty { problems["nothing for \(name)", default: 0] += 1 }
                                for idea in ideas {
                                    let all = idea.widgets.map { CGRect(x: x + $0.centerX * w - $0.width * $0.scale / 2, y: 100 + $0.centerY * h - $0.height * $0.scale / 2, width: $0.width * $0.scale, height: $0.height * $0.scale) }
                                    if !all.allSatisfy(visible.insetBy(dx: -1, dy: -1).contains) { problems["outside \(name)", default: 0] += 1 }
                                    if all.indices.contains(where: { i in all.indices.contains { i < $0 && all[i].insetBy(dx: 2, dy: 2).intersects(all[$0]) } }) { problems["on each other \(name) \(idea.title)", default: 0] += 1 }
                                    if all.contains(where: { area in clocks.contains { $0.intersects(area) } }) { problems["on the clock \(name)", default: 0] += 1 }
                                    if Set(idea.widgets.map(\.preset)).count < idea.widgets.count { problems["the same widget twice \(goal) \(amount)", default: 0] += 1 }
                                    if idea.widgets.contains(where: { $0.scale < 0.4 }) { problems["too small \(name)", default: 0] += 1 }
                                    // A widget that is added later gets these colours.
                                    let paper = NSColor(hex: idea.theme.background)
                                    if [idea.theme.accent, idea.theme.accent2, idea.theme.muted].contains(where: { Widget.contrast(NSColor(hex: $0), paper) < 3 }) { problems["colours for later cannot be read", default: 0] += 1 }
                                }
                            }
                        }
                    }
                }
            }
        }
        problems.sorted { $0.key < $1.key }.forEach { print("FAILED", $0.key, $0.value) }
        return problems.count
    }

    @MainActor static func run(_ arguments: [String]) {
        guard ProcessInfo.processInfo.environment["WIDIKO_HOME"] != nil, let folder = arguments.first else { exit(1) }
        let size = CGSize(width: 1512, height: 982), frame = CGRect(origin: .zero, size: size), visible = CGRect(x: 0, y: 75, width: 1512, height: 875)
        let clocks: [(String, [CGRect])] = [("clock", [CGRect(x: 526, y: 560, width: 460, height: 190), CGRect(x: 676, y: 800, width: 160, height: 40)]), ("none", [])]
        var failed = 0
        for path in arguments.dropFirst() {
            let url = URL(fileURLWithPath: path), isPhoto = ["jpg", "jpeg", "png", "heic"].contains(url.pathExtension.lowercased()), source: Wallpaper.Source = isPhoto ? .picture(url) : .video(url, 0, 0)
            guard let image = Wallpaper.image(source, 1512) else { print("cannot open", path); continue }
            var now = Date()
            let moments = Wallpaper.moments(source, or: image), scene = WallpaperScene(moments, aspect: size.width / size.height)!
            let a = Date().timeIntervalSince(now)
            now = Date()
            let focus = WallpaperFocus(Wallpaper.moments(source, or: image, 3), aspect: size.width / size.height), b = Date().timeIntervalSince(now)
            let name = String(url.deletingPathExtension().lastPathComponent.prefix(14)).replacingOccurrences(of: " ", with: "-")
            print(name, "moments", moments.count, String(format: "%.2fs focus %.2fs", a, b))
            for (kind, clock) in clocks {
                for goal in Goal.allCases where ProcessInfo.processInfo.environment["WIDIKO_PLAN"].map({ $0 == goal.rawValue }) ?? true {
                    for amount in 0..<3 {
                        let ideas = Arranger(key: "", frame: frame, visible: visible, clock: clock, taken: [], scene: scene, focus: focus).ideas(goal, amount)
                        func place(_ widget: Widget) -> CGRect { CGRect(x: widget.centerX * size.width - widget.width * widget.scale / 2, y: widget.centerY * size.height - widget.height * widget.scale / 2, width: widget.width * widget.scale, height: widget.height * widget.scale) }
                        for idea in ideas {
                            let all = idea.widgets.map(place)
                            let apart = all.indices.allSatisfy { i in all.indices.allSatisfy { i == $0 || !all[i].intersects(all[$0]) } && visible.insetBy(dx: -1, dy: -1).contains(all[i]) && !clock.contains(where: all[i].intersects) }
                            if !apart { failed += 1; print("FAILED overlap", name, kind, goal, amount, idea.title) }
                        }
                        if ideas.count < 2 { failed += 1; print("FAILED few ideas", name, kind, goal, amount, ideas.count) }
                        guard amount == 1 else { continue }
                        let page = HStack(spacing: 8) {
                            ForEach(ideas.prefix(4)) { idea in
                                ZStack(alignment: .topLeading) {
                                    Image(nsImage: NSImage(cgImage: image, size: .zero)).resizable().scaledToFill().frame(width: 756, height: 491).clipped()
                                    ForEach(Array(clock.enumerated()), id: \.0) { index, area in
                                        Text(index == 0 ? "17:42" : "Tue 22 Dec").font(.system(size: index == 0 ? 88 : 15, weight: .semibold)).foregroundColor(.white).frame(width: area.width / 2, height: area.height / 2)
                                            .offset(x: area.minX / 2, y: (size.height - area.maxY) / 2)
                                    }
                                    ForEach(idea.widgets) { widget in
                                        WidgetView(widget: widget, theme: widget.theme ?? idea.theme, k: widget.scale / 2, stage: .sample).offset(x: place(widget).minX / 2, y: (size.height - place(widget).maxY) / 2)
                                    }
                                    Text(idea.title).font(.system(size: 16, weight: .bold)).padding(4).background(Color.white).foregroundColor(.black)
                                }
                                .frame(width: 756, height: 491)
                            }
                        }
                        let renderer = ImageRenderer(content: page)
                        if let picture = renderer.cgImage { try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(kind)-\(goal).png")) }
                    }
                }
            }
        }
        failed += screens()
        print(failed == 0 ? "All good" : "\(failed) failed")
        exit(0)
    }
}
#endif
