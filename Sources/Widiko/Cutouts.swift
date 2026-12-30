import AppKit
import Compression
import CryptoKit
import ImageIO

/// What Velieko found in front in a photo. It cuts out hair and fur better than macOS does, and keeps its answers in a
/// folder that macOS may empty. Only read, never written: then a widget and Velieko's clock stand behind exactly the same.
enum Cutouts {
    /// Its masks are squares of this size, whatever the shape of the photo.
    static let side = 1024
    private static let count = side * side
    /// Changes in Velieko when its answers get another form; then these are simply not found.
    private static let version = 1

    /// Nil in tests that bring no Velieko. The self-test has one of its own.
    static var folder: URL? = {
        if Hook.value("WIDIKO_VELIEKO") != nil { return Velieko.file.deletingLastPathComponent().appendingPathComponent("Cutouts", isDirectory: true) }
        if Hook.value("WIDIKO_HOME") != nil { return nil }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(Velieko.bundleID + "/Cutouts", isDirectory: true)
    }()

    /// The same name as Velieko gives it. Another photo in the same place has another name.
    static func file(_ photo: URL) -> URL? {
        guard let folder, let facts = try? FileManager.default.attributesOfItem(atPath: photo.path), let size = facts[.size] as? Int, let date = facts[.modificationDate] as? Date else { return nil }
        let name = "\(version)|\(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)|\(photo.standardizedFileURL.path)|\(size)|\(date.timeIntervalSince1970)"
        return folder.appendingPathComponent(SHA256.hash(data: Data(name.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() + ".mask")
    }

    /// Another one for every new answer; nil when there is none. Velieko changes the date of an answer when it uses it, so that says nothing.
    static func stamp(_ source: Wallpaper.Source) -> String? {
        guard case .picture(let photo) = source, let folder, FileManager.default.fileExists(atPath: folder.path), let file = file(photo),
              let facts = try? FileManager.default.attributesOfItem(atPath: file.path), facts[.type] as? FileAttributeType == .typeRegular,
              let size = facts[.size] as? Int, (1..<count * 2).contains(size) else { return nil }
        return "\(file.lastPathComponent) \(size) \(facts[.systemFileNumber] ?? 0)"
    }

    /// How much of each place is in front, rows from the top. Empty: there is no person, animal or thing. Nil: no answer that can be read.
    static func mask(_ source: Wallpaper.Source) -> [UInt8]? {
        guard case .picture(let photo) = source, stamp(source) != nil, let packed = file(photo).flatMap({ try? Data(contentsOf: $0) }), !packed.isEmpty, packed.count < count * 2 else { return nil }
        // Never more than there should be, whatever the file says.
        var bytes = [UInt8](repeating: 0, count: count + 1)
        let size = packed.withUnsafeBytes { compression_decode_buffer(&bytes, count + 1, $0.bindMemory(to: UInt8.self).baseAddress!, packed.count, nil, COMPRESSION_LZFSE) }
        return size == 1 ? [] : size == count ? Array(bytes.prefix(count)) : nil
    }

    /// White where nothing is in front, in the shape of the photo. Nil when it covers nothing.
    static func free(_ mask: [UInt8], _ photo: URL) -> CGImage? {
        guard let front = Fronts.image(mask, side, side), !Fronts.isEmpty(front), let shape = shape(photo) else { return nil }
        // The shortest side keeps all there is, so hair stays fine.
        let k = Double(side) / min(shape.width, shape.height), wide = min(Int(shape.width * k), side * 3), high = min(Int(shape.height * k), side * 3)
        guard let context = Fronts.canvas(wide, high) else { return nil }
        let area = CGRect(x: 0, y: 0, width: wide, height: high)
        context.interpolationQuality = .high
        context.setFillColor(.white)
        context.fill(area)
        context.setBlendMode(.destinationOut)
        context.draw(front, in: area)
        return context.makeImage()
    }

    /// As it is seen: photos of a phone often lie on their side in the file.
    private static func shape(_ photo: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(photo as CFURL, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let wide = facts[kCGImagePropertyPixelWidth] as? Double, let high = facts[kCGImagePropertyPixelHeight] as? Double, wide > 0, high > 0 else { return nil }
        return (facts[kCGImagePropertyOrientation] as? Int ?? 1) > 4 ? CGSize(width: high, height: wide) : CGSize(width: wide, height: high)
    }
}
