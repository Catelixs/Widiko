import AppKit
import AVFoundation
import CryptoKit
import ImageIO
import Vision

/// What someone painted as standing in front of the widgets, per wallpaper file. It goes before what Widiko finds itself.
/// Every painting is a PNG over the whole picture: white where something stands in front, see-through everywhere else.
/// Velieko keeps the same kind of paintings for its clock; those count here as long as there is none of Widiko's own.
enum Fronts {
    /// The self-test has one of its own.
    static var folder = AppInfo.support.appendingPathComponent("Fronts", isDirectory: true)

    static func file(_ wallpaper: URL) -> URL {
        let name = SHA256.hash(data: Data(wallpaper.standardizedFileURL.path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".png")
    }

    /// Velieko tells in a list which painting belongs to which wallpaper. Only read, never written.
    static func veliekoFile(_ wallpaper: URL, settings: URL = Velieko.file) -> URL? {
        struct List: Decodable { let fronts: [String: String] }
        if settings == Velieko.file, Hook.value("WIDIKO_HOME") != nil, Hook.value("WIDIKO_VELIEKO") == nil { return nil }
        let folder = settings.deletingLastPathComponent().appendingPathComponent("Fronts", isDirectory: true)
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("index.json")), let list = try? JSONDecoder().decode(List.self, from: data),
              let name = list.fronts[wallpaper.standardizedFileURL.path], !name.contains("/"), name.hasSuffix(".png") else { return nil }
        return folder.appendingPathComponent(name)
    }

    static func read(_ file: URL?) -> CGImage? {
        guard let file, let source = CGImageSourceCreateWithURL(file as CFURL, nil), Images.isWithinReason(source) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func own(_ wallpaper: URL) -> CGImage? { read(file(wallpaper)) }
    static func velieko(_ wallpaper: URL) -> CGImage? { read(veliekoFile(wallpaper)) }

    /// Changes when a painting does, so the widgets know when to look again.
    static func stamp(_ wallpaper: URL?) -> String {
        guard let wallpaper else { return "" }
        return [file(wallpaper), veliekoFile(wallpaper)].map { file in
            guard let file, let facts = try? FileManager.default.attributesOfItem(atPath: file.path) else { return "-" }
            return "\(facts[.size] ?? 0) \((facts[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0)"
        }.joined(separator: "|")
    }

    /// Nil goes back to what was found. False when it could not be written.
    @discardableResult static func save(_ painting: CGImage?, for wallpaper: URL) -> Bool {
        let file = file(wallpaper), files = FileManager.default
        guard let painting else {
            if files.fileExists(atPath: file.path) { return (try? files.removeItem(at: file)) != nil }
            return true
        }
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = NSBitmapImageRep(cgImage: painting).representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: file, options: .atomic)) != nil
    }

    // MARK: Pictures

    /// White everywhere but where `mask` is: what is in front becomes what is free, and the other way around.
    static func inverted(_ mask: CGImage) -> CGImage? {
        guard let context = canvas(mask.width, mask.height) else { return nil }
        let area = CGRect(x: 0, y: 0, width: mask.width, height: mask.height)
        context.setFillColor(.white)
        context.fill(area)
        context.setBlendMode(.destinationOut)
        context.draw(mask, in: area)
        return context.makeImage()
    }

    /// Nothing is in front: then there is nothing to stand behind.
    static func isEmpty(_ mask: CGImage) -> Bool {
        guard let small = alpha(mask.width, mask.height) else { return true }
        small.draw(mask, in: CGRect(x: 0, y: 0, width: mask.width, height: mask.height))
        guard let data = small.data else { return true }
        let bytes = UnsafeRawBufferPointer(start: data, count: small.bytesPerRow * small.height)
        return !bytes.contains { $0 > 8 }
    }

    static func canvas(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Only how much, one byte a pixel.
    static func alpha(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
    }

    /// The wallpaper to paint on; of a video a moment in the middle of what is played. Not on the main thread.
    static func picture(_ source: Wallpaper.Source) -> CGImage? {
        guard case .video(let url, let start, let end) = source else { return Wallpaper.image(source, 1600) }
        let asset = AVURLAsset(url: url), whole = asset.duration.seconds, last = end > start ? min(end, whole.isFinite ? whole : end) : whole
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1600, height: 1600)
        guard last.isFinite, last > start, let middle = try? generator.copyCGImage(at: CMTime(seconds: (start + last) / 2, preferredTimescale: 600), actualTime: nil) else { return Wallpaper.image(source, 1600) }
        return middle
    }

    // MARK: Magic wand

    /// The colours of a picture, four bytes a pixel, rows from the top.
    struct Pixels {
        let width: Int, height: Int, data: [UInt8]

        init?(_ image: CGImage, width: Int, height: Int) {
            var data = [UInt8](repeating: 0, count: width * height * 4)
            let isDrawn = data.withUnsafeMutableBytes { bytes -> Bool in
                guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard isDrawn else { return nil }
            (self.width, self.height, self.data) = (width, height, data)
        }
    }

    /// 255 where the colour looks like the one at a place, rows from the top. `tolerance` is the distance between the colours, 1 is from black to white.
    /// `touching` takes only the part around that place, otherwise that colour everywhere.
    static func wand(_ pixels: Pixels, x: Int, y: Int, tolerance: Double, touching: Bool) -> [UInt8] {
        let width = pixels.width, height = pixels.height, count = width * height
        var chosen = [UInt8](repeating: 0, count: count)
        guard (0..<width).contains(x), (0..<height).contains(y) else { return chosen }
        let most = Int((max(0.005, tolerance) * 441.7).rounded()), limit = most * most, start = y * width + x
        pixels.data.withUnsafeBufferPointer { data in
            chosen.withUnsafeMutableBufferPointer { chosen in
                let r = Int(data[start * 4]), g = Int(data[start * 4 + 1]), b = Int(data[start * 4 + 2])
                func fits(_ index: Int) -> Bool {
                    let dr = Int(data[index * 4]) - r, dg = Int(data[index * 4 + 1]) - g, db = Int(data[index * 4 + 2]) - b
                    return dr * dr + dg * dg + db * db <= limit
                }
                guard touching else {
                    for index in 0..<count where fits(index) { chosen[index] = 255 }
                    return
                }
                var stack = [start]
                chosen[start] = 255
                func visit(_ index: Int) {
                    guard chosen[index] == 0, fits(index) else { return }
                    chosen[index] = 255
                    stack.append(index)
                }
                while let index = stack.popLast() {
                    let column = index % width
                    if column > 0 { visit(index - 1) }
                    if column < width - 1 { visit(index + 1) }
                    if index >= width { visit(index - width) }
                    if index < count - width { visit(index + width) }
                }
            }
        }
        return chosen
    }

    /// Makes what the wand chose a picture.
    static func image(_ chosen: [UInt8], _ width: Int, _ height: Int) -> CGImage? {
        guard chosen.count == width * height, let context = alpha(width, height), let data = context.data else { return nil }
        chosen.withUnsafeBytes { data.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        return context.makeImage()
    }

    // MARK: Objects

    /// Finding one person, animal or thing came with macOS 14.
    static var findsObjects: Bool { if #available(macOS 14, *) { return true } else { return false } }

    /// The people, animals and things macOS sees in a picture. Everything stays on this Mac.
    final class Objects {
        private let handler: VNImageRequestHandler, found: AnyObject
        /// Which object is where, 0 for none; rows from the top.
        private let labels: [UInt8], width: Int, height: Int

        init?(_ picture: CGImage) {
            guard #available(macOS 14, *) else { return nil }
            let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: picture)
            guard (try? handler.perform([request])) != nil, let found = request.results?.first, !found.allInstances.isEmpty else { return nil }
            let map = found.instanceMask
            CVPixelBufferLockBaseAddress(map, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
            guard let start = CVPixelBufferGetBaseAddress(map)?.assumingMemoryBound(to: UInt8.self) else { return nil }
            let row = CVPixelBufferGetBytesPerRow(map), wide = CVPixelBufferGetWidth(map), high = CVPixelBufferGetHeight(map)
            labels = (0..<high).flatMap { y in UnsafeBufferPointer(start: start + y * row, count: wide) }
            (width, height, self.handler, self.found) = (wide, high, handler, found)
        }

        /// The object at a place, in parts of the picture from the lower left corner. Takes a moment.
        func object(at place: CGPoint) -> CGImage? {
            guard #available(macOS 14, *), let found = found as? VNInstanceMaskObservation else { return nil }
            let x = min(max(Int(place.x * Double(width)), 0), width - 1), y = min(max(height - 1 - Int(place.y * Double(height)), 0), height - 1), label = Int(labels[y * width + x])
            guard label > 0, found.allInstances.contains(label), let buffer = try? found.generateScaledMaskForImage(forInstances: IndexSet(integer: label), from: handler) else { return nil }
            let grey = CIImage(cvPixelBuffer: buffer)
            return WallpaperSky.context.createCGImage(grey.applyingFilter("CIMaskToAlpha"), from: grey.extent)
        }
    }
}
