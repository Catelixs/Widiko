#if DEBUG
import AppKit

extension SelfTest {
    /// Reads answers as Velieko writes them, and also what it never would.
    static func cutouts(_ root: URL) {
        let files = FileManager.default, side = Cutouts.side, usual = (Cutouts.folder, WallpaperSky.folder, Fronts.folder)
        let theirs = root.appendingPathComponent("Cutouts"), photo = root.appendingPathComponent("Photo with hair é.png"), source = Wallpaper.Source.picture(photo)
        (Cutouts.folder, WallpaperSky.folder, Fronts.folder) = (theirs, root.appendingPathComponent("CutoutSkies"), root.appendingPathComponent("CutoutFronts"))
        defer { (Cutouts.folder, WallpaperSky.folder, Fronts.folder) = usual }
        func picture(_ wide: Int, _ high: Int) -> Data {
            let context = Fronts.canvas(wide, high)!
            context.setFillColor(gray: 0.5, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: wide, height: high))
            return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        }
        /// How much is free at a place, in parts from the upper left corner.
        func free(_ x: Double, _ y: Double) -> Int {
            guard let mask = WallpaperSky.find(source)?.mask.cgImage(forProposedRect: nil, context: nil, hints: nil), let context = Fronts.alpha(mask.width, mask.height) else { return -1 }
            context.draw(mask, in: CGRect(x: 0, y: 0, width: mask.width, height: mask.height))
            return Int(context.data!.assumingMemoryBound(to: UInt8.self)[Int(y * Double(mask.height)) * mask.width + Int(x * Double(mask.width))])
        }
        func answer(_ bytes: [UInt8]) { try? (NSData(data: Data(bytes)).compressedOrEmpty as Data).write(to: Cutouts.file(photo)!, options: .atomic) }
        /// The upper left quarter in front, and the upper right one half.
        let quarter = (0..<side * side).map { index -> UInt8 in index / side >= side / 2 ? 0 : index % side < side / 2 ? 255 : 128 }

        try? picture(300, 100).write(to: photo)
        check("without Velieko's folder nothing changes", Cutouts.stamp(source) == nil && Cutouts.mask(source) == nil && WallpaperSky.find(source) == nil)
        try? files.createDirectory(at: theirs, withIntermediateDirectories: true)
        check("a photo it did not look at yet", Cutouts.stamp(source) == nil && Cutouts.mask(source) == nil)
        answer(quarter)
        let first = Cutouts.stamp(source)
        check("its answer goes before the one kept here", first != nil && Cutouts.mask(source) == quarter && free(0.25, 0.25) == 0 && free(0.25, 0.75) == 255 && abs(free(0.75, 0.25) - 127) < 3)
        check("in the shape of the photo", WallpaperSky.find(source).map { abs($0.mask.size.width / $0.mask.size.height - 3) < 0.01 } == true)
        check("a clock and a widget stand behind the same", WallpaperSky.find(source, forVelieko: true)?.mask.size == WallpaperSky.find(source)?.mask.size)
        try? files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 500)], ofItemAtPath: Cutouts.file(photo)!.path)
        check("used again by Velieko, it is still the same answer", Cutouts.stamp(source) == first)
        answer(quarter.map { 255 - $0 })
        check("a new answer is seen", Cutouts.stamp(source) != first && free(0.25, 0.25) == 255 && free(0.25, 0.75) == 0)
        try? files.removeItem(at: theirs)
        check("when macOS empties the folder, the answer stays", Cutouts.stamp(source) == nil && free(0.25, 0.25) == 255 && free(0.25, 0.75) == 0)

        try? files.createDirectory(at: theirs, withIntermediateDirectories: true)
        answer([0])
        check("one byte: no figure, and here no sky either", Cutouts.mask(source) == [] && WallpaperSky.find(source) == nil)
        answer(quarter)
        _ = WallpaperSky.find(source)
        for (name, bytes) in [("text", Data("no mask".utf8)), ("nothing", Data()), ("half a file", (NSData(data: Data(quarter)).compressedOrEmpty as Data).prefix(200)),
                              ("too small", NSData(data: Data(count: 5000)).compressedOrEmpty as Data), ("far too large", NSData(data: Data(count: 300_000_000)).compressedOrEmpty as Data), ("a very large file", Data(count: side * side * 2))] {
            try? bytes.write(to: Cutouts.file(photo)!, options: .atomic)
            check("damaged, \(name): as if there is no answer", Cutouts.mask(source) == nil)
        }
        answer([UInt8](repeating: 0, count: side * side))
        check("in front of nothing is nothing", WallpaperSky.find(source) == nil)
        let own = theirs.appendingPathComponent("secret")
        try? (NSData(data: Data(quarter)).compressedOrEmpty as Data).write(to: own)
        try? files.removeItem(at: Cutouts.file(photo)!)
        try? files.createSymbolicLink(at: Cutouts.file(photo)!, withDestinationURL: own)
        check("a link to somewhere else is not followed", Cutouts.mask(source) == nil)
        try? files.removeItem(at: Cutouts.file(photo)!)
        answer(quarter)
        let old = Cutouts.file(photo)
        try? picture(100, 300).write(to: photo)
        check("another photo in the same place has no answer yet", Cutouts.file(photo) != old && Cutouts.mask(source) == nil)
        check("videos do not have them", Cutouts.stamp(.video(photo, 0, 0)) == nil && Cutouts.stamp(.colours([])) == nil)

        // The date behind it as well; an older Velieko does not know that.
        func clock(_ json: String) -> VeliekoClock? { try? JSONDecoder().decode(VeliekoClock.self, from: Data(json.utf8)) }
        let known = clock("{\"isOn\":true,\"dateBehind\":false}")!
        var new = known
        new.dateBehind = true
        check("the date behind the foreground is read and asked for", clock("{\"dateBehind\":true}")?.dateBehind == true && VeliekoClock.patch(from: known, to: new) as NSDictionary == ["dateBehind": true])
        check("a Velieko that does not know it is not asked", clock("{\"isOn\":true}")?.dateBehind == nil && VeliekoClock.patch(from: VeliekoClock(), to: { var it = VeliekoClock(); it.x = 0.2; return it }())["dateBehind"] == nil)
        check("nonsense there is no answer", clock("{\"dateBehind\":\"x\",\"isOn\":true}").map { $0.dateBehind == nil && $0.isOn } == true)
    }
}

private extension NSData {
    var compressedOrEmpty: NSData { (try? compressed(using: .lzfse)) ?? NSData() }
}
#endif
