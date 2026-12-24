import Foundation

/// A picture that moves is kept as it is, because saving it again would cost quality. What it tells besides the picture,
/// such as where and with what it was made, is left out. Nil when the file is not built as it should be.
enum Moving {
    static func plain(_ data: Data, _ ending: String) -> Data? {
        let bytes = [UInt8](data)
        switch ending {
        case "png": return png(bytes)
        case "gif": return gif(bytes)
        case "webp": return webp(bytes)
        default: return nil
        }
    }

    private static func png(_ bytes: [UInt8]) -> Data? {
        guard bytes.count > 8 else { return nil }
        // Everything about the picture and its colours; not eXIf, tEXt, zTXt, iTXt and tIME, or what nobody knows.
        let kept: Set<String> = ["IHDR", "PLTE", "IDAT", "IEND", "acTL", "fcTL", "fdAT", "tRNS", "gAMA", "cHRM", "sRGB", "iCCP", "cICP", "sBIT", "bKGD", "pHYs"]
        var new = Data(bytes[0..<8]), place = 8
        while place + 12 <= bytes.count {
            let size = bytes[place..<place + 4].reduce(0) { $0 << 8 | Int($1) }, end = place + 12 + size
            guard end <= bytes.count else { return nil }
            let kind = String(decoding: bytes[place + 4..<place + 8], as: UTF8.self)
            if kept.contains(kind) { new.append(contentsOf: bytes[place..<end]) }
            if kind == "IEND" { return new }
            place = end
        }
        return nil
    }

    private static func gif(_ bytes: [UInt8]) -> Data? {
        func table(_ flags: UInt8) -> Int { flags & 0x80 == 0 ? 0 : 3 << (Int(flags & 7) + 1) }
        guard bytes.count > 13 else { return nil }
        var place = 13 + table(bytes[10])
        guard place < bytes.count else { return nil }
        var new = Data(bytes[0..<place])
        /// The end of a row of small blocks.
        func after(_ start: Int) -> Int? {
            var place = start
            while place < bytes.count { if bytes[place] == 0 { return place + 1 }; place += Int(bytes[place]) + 1 }
            return nil
        }
        while place < bytes.count {
            switch bytes[place] {
            case 0x3B:
                new.append(0x3B)
                return new
            case 0x2C:
                guard place + 10 < bytes.count, let end = after(place + 11 + table(bytes[place + 9])) else { return nil }
                new.append(contentsOf: bytes[place..<end])
                place = end
            case 0x21:
                guard place + 2 < bytes.count, let end = after(place + 2) else { return nil }
                // The time of a picture, and how often it starts again.
                let isLoop = bytes[place + 1] == 0xFF && place + 14 <= bytes.count && ["NETSCAPE2.0", "ANIMEXTS1.0"].contains(String(decoding: bytes[place + 3..<place + 14], as: UTF8.self))
                if bytes[place + 1] == 0xF9 || isLoop { new.append(contentsOf: bytes[place..<end]) }
                place = end
            default: return nil
            }
        }
        // Many GIFs miss their last byte.
        new.append(0x3B)
        return new
    }

    private static func webp(_ bytes: [UInt8]) -> Data? {
        guard bytes.count > 12, bytes[0..<4].elementsEqual("RIFF".utf8), bytes[8..<12].elementsEqual("WEBP".utf8) else { return nil }
        var body = Array(bytes[8..<12]), place = 12
        while place + 8 <= bytes.count {
            let kind = String(decoding: bytes[place..<place + 4], as: UTF8.self), size = (0..<4).reduce(0) { $0 | Int(bytes[place + 4 + $1]) << ($1 * 8) }
            guard place + 8 + size <= bytes.count else { return nil }
            var part = Array(bytes[place..<place + 8 + size])
            if size % 2 == 1 { part.append(0) }
            // It also says at the start that there are details.
            if kind == "VP8X", size > 0 { part[8] &= ~0x0C }
            if ["VP8X", "VP8 ", "VP8L", "ALPH", "ANIM", "ANMF", "ICCP"].contains(kind) { body += part }
            place += 8 + size + size % 2
        }
        return Data(Array("RIFF".utf8) + (0..<4).map { UInt8(body.count >> ($0 * 8) & 255) } + body)
    }
}
