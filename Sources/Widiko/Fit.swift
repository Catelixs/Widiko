import CoreGraphics
import Foundation

/// Which part of a wallpaper Velieko shows: zoomed in, and moved to the part someone wants to see. The same sums as in
/// Velieko, so a widget stands behind what is really there. Without it a wallpaper fills the screen from its middle.
struct WallpaperFit: Decodable, Equatable {
    let zoom: Double
    /// Of what does not fit: 0 shows the left or the bottom, 1 the right or the top.
    let x: Double, y: Double

    init(zoom: Double = 1, x: Double = 0.5, y: Double = 0.5) {
        func inside(_ value: Double, _ range: ClosedRange<Double>, _ usual: Double) -> Double { value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : usual }
        (self.zoom, self.x, self.y) = (inside(zoom, 1...3, 1), inside(x, 0...1, 0.5), inside(y, 0...1, 0.5))
    }

    private enum Key: CodingKey { case zoom, x, y }

    /// Whatever is in the file: a wrong number is as if it was not there.
    init(from decoder: Decoder) {
        let all = try? decoder.container(keyedBy: Key.self)
        func value(_ key: Key, _ usual: Double) -> Double { (try? all?.decode(Double.self, forKey: key)) ?? usual }
        self.init(zoom: value(.zoom, 1), x: value(.x, 0.5), y: value(.y, 0.5))
    }

    var isStandard: Bool { self == WallpaperFit() }

    /// The part that is seen, in parts of the whole picture from its lower left corner. Both shapes are the width divided by the height.
    func seen(of picture: Double, on screen: Double) -> CGRect {
        guard picture > 0, screen > 0, picture.isFinite, screen.isFinite else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let width = min(1, screen / picture) / zoom, height = min(1, picture / screen) / zoom
        return CGRect(x: (1 - width) * x, y: (1 - height) * y, width: width, height: height)
    }

    /// Where the whole picture lies when that part fills the screen.
    func frame(of picture: Double, in screen: CGRect) -> CGRect {
        guard screen.width > 0, screen.height > 0 else { return screen }
        let part = seen(of: picture, on: screen.width / screen.height), size = CGSize(width: screen.width / part.width, height: screen.height / part.height)
        return CGRect(x: screen.minX - part.minX * size.width, y: screen.minY - part.minY * size.height, width: size.width, height: size.height)
    }

    /// Only the part that is seen. A new picture of its own, so the large one does not stay in the memory.
    func cut(_ image: CGImage, for screen: Double, _ longest: Int) -> CGImage {
        guard !isStandard, image.width > 0, image.height > 0 else { return image }
        let part = seen(of: Double(image.width) / Double(image.height), on: screen), wide = part.width * Double(image.width), high = part.height * Double(image.height)
        let scale = min(1, Double(longest) / max(wide, high)), width = max(1, Int((wide * scale).rounded())), height = max(1, Int((high * scale).rounded()))
        guard let context = Fronts.canvas(width, height) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: frame(of: Double(image.width) / Double(image.height), in: CGRect(x: 0, y: 0, width: width, height: height)))
        return context.makeImage() ?? image
    }

    /// The list in Velieko's settings. When it cannot be read, everything else there still can.
    struct List: Decodable {
        let all: [String: WallpaperFit]
        init(from decoder: Decoder) { all = (try? [String: WallpaperFit](from: decoder)) ?? [:] }
    }
}

extension Velieko {
    /// How it shows its wallpaper on a screen.
    func fit(for key: String) -> WallpaperFit { choice(for: key).flatMap { fits?.all["\(key)|\($0)"] } ?? WallpaperFit() }
}
