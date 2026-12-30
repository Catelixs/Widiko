import AppKit
import AVFoundation
import CoreImage
import SwiftUI
import UniformTypeIdentifiers

/// What Widiko reads from Velieko's settings. It never writes there.
struct Velieko: Decodable {
    static let bundleID = "io.github.catelixs.velieko"

    struct Item: Decodable {
        let id: String, path: String
        let trimStart, trimEnd: Double?
        /// The photo moves along with the mouse, in layers.
        let depth: Bool?
    }

    var mode, selectedVideoID, templateID, target, language: String?
    var perDisplay: Bool?
    var screenAssignments: [String: String]?
    var playlist: [Item]?
    /// By screen and wallpaper; from Velieko 1.8.0 on.
    var fits: WallpaperFit.List?
    var uiTheme: UITheme?
    var uiAppearance: UIAppearance?
    var uiLook: UILook?
    var clock: VeliekoClock?

    static let file: URL = {
        if let test = Hook.value("WIDIKO_VELIEKO") { return URL(fileURLWithPath: test) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Velieko/settings.json")
    }()
    /// Its settings while it is running. Tests bring their own, or do without.
    static var current: Velieko? {
        if Hook.value("WIDIKO_HOME") != nil { return Hook.value("WIDIKO_VELIEKO") == nil ? nil : read() }
        return app == nil ? nil : read()
    }

    static var app: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first }

    static func read() -> Velieko? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Velieko.self, from: $0) }
    }

    /// What is in front moves along with the mouse there.
    func leans(on key: String) -> Bool {
        let choice = (perDisplay == true ? screenAssignments?[key] : nil) ?? (mode == "video" ? selectedVideoID : nil)
        return clock?.isOn == true && clock?.moves == true || playlist?.first { $0.id == choice }?.depth == true
    }

    /// The wallpaper that was chosen for a screen; nil when it shows nothing there.
    func choice(for key: String) -> String? {
        guard target == "desktop" || target == "both" else { return nil }
        var own = perDisplay == true ? screenAssignments?[key] : nil
        if own == "off" { return nil }
        // As in Velieko: from an older version, or a wallpaper that was removed.
        if own == "animated" { own = "template:\(templateID ?? "")" }
        if let given = own, !given.hasPrefix("template:"), playlist?.contains(where: { $0.id == given }) != true { own = nil }
        return own ?? (mode == "video" ? selectedVideoID : nil) ?? "template:\(templateID ?? "")"
    }

    /// The file it shows on a screen; nil when it shows nothing there or draws the wallpaper itself.
    func source(for key: String, resources: URL) -> Wallpaper.Source? {
        guard let choice = choice(for: key) else { return nil }
        if let item = playlist?.first(where: { $0.id == choice }) {
            let url = URL(fileURLWithPath: item.path)
            let isPhoto = UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true && url.pathExtension.lowercased() != "gif"
            return isPhoto ? .picture(url) : .video(url, item.trimStart ?? 0, item.trimEnd ?? 0)
        }
        switch choice.replacingOccurrences(of: "template:", with: "") {
        case "foto-forest": return .picture(resources.appendingPathComponent("FreeImages/photo-forest.jpg"))
        case "mountain-day": return .colours(["#3B5B9A", "#C79FA8", "#F2B989", "#2A2F4A"])
        case "space": return .colours(["#04030F", "#140A34", "#3A1050"])
        case let id: return .video(resources.appendingPathComponent("LiveVideos/\(id).mp4"), 0, 0)
        }
    }
}

/// A picture of what is on the desktop now, for the previews in the window.
final class Wallpaper: ObservableObject {
    static let shared = Wallpaper()

    enum Source: Equatable {
        case picture(URL), video(URL, Double, Double), colours([String])
        var url: URL? {
            switch self {
            case .picture(let url), .video(let url, _, _): return url
            case .colours: return nil
            }
        }
    }
    struct Picture { let large: NSImage, small: NSImage }

    @Published private(set) var pictures: [String: Picture] = [:]
    @Published private(set) var mood: WallpaperMood?
    /// What is behind the landscape on every screen, when there is a clear one.
    @Published private(set) var skies: [String: WallpaperSky] = [:]
    /// The same for Velieko's clock: it does not know what was painted here.
    @Published private(set) var clockSkies: [String: WallpaperSky] = [:]
    /// Screens where the landscape does not stay in its place, so a widget cannot stand behind it.
    @Published private(set) var leaning: Set<String> = []
    /// The part of the wallpaper that is seen, on screens where Velieko zoomed in or moved it.
    @Published private(set) var fits: [String: WallpaperFit] = [:]
    func fit(on key: String) -> WallpaperFit { fits[key] ?? WallpaperFit() }
    /// Screens where the search for a landscape is done.
    @Published private(set) var searched: Set<String> = []
    @Published private(set) var scenes: [String: WallpaperScene] = [:]
    /// Screens where the colours were looked for, also when the file could not be read.
    private(set) var looked: Set<String> = []
    /// Screens that got another wallpaper, until someone said what to do with the widgets.
    @Published private(set) var changed: Set<String> = []
    private var asksAfterChange = true
    func knowsChange(asksAgain: Bool) { (changed, asksAfterChange) = ([], asksAgain) }
    /// The window is there.
    var isOpen = false
    private struct Search: Equatable { let source: Source, fit: WallpaperFit; var pictures: Bool, sky: Bool; let front: String }
    private var asked: [String: Search] = [:]
    private var hasFollowed = false
    /// The wallpaper that was looked at last: zooming in is not another wallpaper.
    private var sceneOf: [String: Source] = [:]
    private let queue = DispatchQueue(label: "wallpaper", qos: .userInitiated), slow = DispatchQueue(label: "sky", qos: .utility)

    func scene(for screen: String) -> WallpaperScene? { scenes[NSScreen.with(key: screen)?.key ?? ""] ?? scenes.values.first }

    /// Only for a widget that wants to be behind the landscape.
    func sky(for widget: Widget, _ k: Double = 1) -> SkyMask? {
        guard widget.isBehind, let screen = NSScreen.with(key: widget.screen), canHide(on: screen.key) else { return nil }
        return skies[screen.key]?.place(from: Desktop.frame(of: widget), on: screen.frame, k, fit(on: screen.key))
    }

    func canHide(on screen: String) -> Bool { let key = NSScreen.with(key: screen)?.key ?? ""; return skies[key] != nil && !leaning.contains(key) }

    func refresh() {
        let app = Velieko.app, velieko = app == nil ? nil : Velieko.read()
        let isTest = Hook.value("WIDIKO_WALLPAPER") != nil, moving = Set(NSScreen.screens.map(\.key).filter { !isTest && velieko?.leans(on: $0) == true })
        if moving != leaning { leaning = moving }
        for screen in NSScreen.screens {
            let key = screen.key
            var source = velieko?.source(for: key, resources: app?.bundleURL?.appendingPathComponent("Contents/Resources") ?? AppInfo.support)
            var fit = source?.url == nil ? WallpaperFit() : velieko?.fit(for: key) ?? WallpaperFit()
            if source == nil, let url = NSWorkspace.shared.desktopImageURL(for: screen), !Self.asksPermission(url) { source = .picture(url) }
            // For tests and pictures for the website: never someone's own wallpaper.
            if let test = Hook.value("WIDIKO_WALLPAPER") { fit = WallpaperFit(); source = test.hasSuffix(".mp4") ? .video(URL(fileURLWithPath: test), 0, 0) : .picture(URL(fileURLWithPath: test)) }
            if self.fit(on: key) != fit { fits[key] = fit.isStandard ? nil : fit }
            guard let source else {
                // Unknown now: what was there before would be wrong.
                if asked.removeValue(forKey: key) != nil { (pictures[key], skies[key], clockSkies[key], scenes[key]) = (nil, nil, nil, nil) }
                looked.remove(key)
                searched.remove(key)
                continue
            }
            let old = asked[key], isSame = old?.source == source, looksSame = isSame && old?.fit == fit
            // Only the window shows pictures; only the window and widgets behind the landscape need to know where that is.
            let wish = Search(source: source, fit: fit, pictures: isOpen || isSame && old?.pictures == true, sky: isOpen || hidesWidgets || isSame && old?.sky == true, front: Fronts.stamp(source.url) + "|" + (Cutouts.stamp(source) ?? ""))
            guard wish != old else { continue }
            asked[key] = wish
            if !isSame { searched.remove(key) }
            if !looksSame { looked.remove(key) }
            let aspect = screen.frame.width / max(1, screen.frame.height)
            let needsPicture = wish.pictures && !(looksSame && old?.pictures == true), needsScene = !looksSame, needsSky = wish.sky && !(isSame && old?.sky == true && old?.front == wish.front)
            queue.async { [weak self] in
                // Another one came meanwhile: only the last of many quick changes is worth the work.
                func isWanted() -> Bool { DispatchQueue.main.sync { self?.asked[key]?.source == source } }
                guard isWanted() else { return }
                autoreleasepool {
                    // The search for a landscape goes on when only another part is shown: that is about the whole picture.
                    guard needsPicture || needsScene, DispatchQueue.main.sync(execute: { self?.asked[key]?.fit == fit }) else { return }
                    let image = Self.image(source, 1920, fit, aspect)
                    let picture = needsPicture ? image.map { Picture(large: NSImage(cgImage: $0, size: .zero), small: NSImage(cgImage: Self.smaller($0, 420), size: .zero)) } : nil
                    let mood = needsPicture ? image.flatMap(WallpaperMood.init) : nil, scene = needsScene ? WallpaperScene(Self.moments(source, or: image, fit: fit, aspect), aspect: aspect) : nil
                    DispatchQueue.main.async {
                        guard let self, self.asked[key]?.source == source, self.asked[key]?.fit == fit else { return }
                        // The window may have closed meanwhile.
                        if needsPicture, self.asked[key]?.pictures == true {
                            self.pictures[key] = picture
                            if key == NSScreen.screens.first?.key || self.mood == nil { self.mood = mood }
                        }
                        guard needsScene else { return }
                        let isNew = self.scenes[key] != nil, isOther = self.sceneOf[key] != source
                        self.sceneOf[key] = source
                        self.looked.insert(key)
                        self.scenes[key] = scene
                        if isNew, isOther, scene != nil, self.asksAfterChange { self.changed.insert(key) }
                        if isNew || !self.hasFollowed { self.hasFollowed = true; Editor.shared.followWallpaper() }
                    }
                }
                Self.tidyMemory()
                guard needsSky else { return }
                // Takes longer, and the pictures do not have to wait for it.
                self?.slow.async {
                    guard isWanted() else { return }
                    let sky = autoreleasepool { WallpaperSky.find(source) }, clock = autoreleasepool { source.url.flatMap(Fronts.own) == nil ? sky : WallpaperSky.find(source, forVelieko: true) }
                    Self.tidyMemory()
                    DispatchQueue.main.async {
                        guard let self, self.asked[key]?.source == source, self.asked[key]?.sky == true else { return }
                        self.clockSkies[key] = clock
                        if self.skies[key] != sky { self.skies[key] = sky }
                        self.searched.insert(key)
                    }
                }
            }
        }
    }

    private var hidesWidgets: Bool { Store.shared.document.widgets.contains { $0.isBehind && $0.visible } }

    /// Without the window nobody sees the pictures, and they are most of the memory.
    func rest() {
        isOpen = false
        pictures = [:]
        let keepsSky = hidesWidgets
        for key in asked.keys {
            asked[key]?.pictures = false
            if !keepsSky { asked[key]?.sky = false }
        }
        if !keepsSky {
            (skies, clockSkies) = ([:], [:])
            searched = []
        }
    }

    /// Large pictures leave empty places in the memory; macOS gets those back.
    static func tidyMemory() { malloc_zone_pressure_relief(nil, 0) }

    /// macOS asks the user before an app may read these folders. A preview is not worth that question.
    private static func asksPermission(_ url: URL) -> Bool {
        ["Desktop", "Documents", "Downloads"].contains { url.path.hasPrefix(NSHomeDirectory() + "/\($0)/") }
    }

    /// What is on a screen now, as far as it is known.
    func source(on key: String) -> Source? { asked[key]?.source }

    /// Moments spread over a whole video, small. A place that is dark now can be bright a little later.
    static func moments(_ source: Source, or image: CGImage?, _ count: Int = 8, fit: WallpaperFit = WallpaperFit(), _ aspect: Double = 1) -> [CGImage] {
        guard case .video(let url, let start, let end) = source else { return image.map { [$0] } ?? [] }
        let asset = AVURLAsset(url: url), length = asset.duration.seconds
        let last = end > start ? min(end, length.isFinite ? length : end) : length
        guard last.isFinite, last - start > 0.5 else { return image.map { [$0] } ?? [] }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 512 * fit.zoom, height: 512 * fit.zoom)
        // Any picture near that moment will do, that is much less work.
        let near = CMTime(seconds: (last - start) / Double(count) / 2, preferredTimescale: 600)
        (generator.requestedTimeToleranceBefore, generator.requestedTimeToleranceAfter) = (near, near)
        // Not the very start and end, where many videos fade.
        let found = (0..<count).compactMap { step in
            autoreleasepool { try? generator.copyCGImage(at: CMTime(seconds: start + (last - start) * (Double(step) + 0.5) / Double(count), preferredTimescale: 600), actualTime: nil) }.map { fit.cut($0, for: aspect, 512) }
        }
        return found.isEmpty ? image.map { [$0] } ?? [] : found
    }

    /// The part of it that is seen on a screen of this shape.
    static func image(_ source: Source, _ pixels: Int, _ fit: WallpaperFit, _ aspect: Double) -> CGImage? {
        guard !fit.isStandard else { return image(source, pixels) }
        // Larger first, so what is left is still sharp.
        return image(source, Int(Double(pixels) * fit.zoom)).map { fit.cut($0, for: aspect, pixels) }
    }

    static func image(_ source: Source, _ pixels: Int) -> CGImage? {
        switch source {
        case .picture(let url):
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                            kCGImageSourceThumbnailMaxPixelSize: pixels]
            return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
        case .video(let url, let start, _):
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: pixels, height: pixels)
            // Many videos fade in from black, so look a little further first.
            return [start + 1, 0].lazy.compactMap { try? generator.copyCGImage(at: CMTime(seconds: $0, preferredTimescale: 600), actualTime: nil) }.first
        case .colours(let colours):
            guard let context = context(640, 400), let gradient = CGGradient(colorsSpace: nil, colors: colours.reversed().map { NSColor(hex: $0).cgColor } as CFArray, locations: nil) else { return nil }
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 400), options: [])
            return context.makeImage()
        }
    }

    fileprivate static func context(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func smaller(_ image: CGImage, _ width: Int) -> CGImage {
        let height = max(1, width * image.height / max(image.width, 1))
        guard let context = context(width, height) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}

/// What the window takes from the wallpaper: a soft picture and the colour that stands out. From Velieko.
struct WallpaperMood {
    let picture: CGImage
    let colour: NSColor?

    init?(_ image: CGImage) {
        let width = 96, height = 60
        guard let small = Wallpaper.context(width, height) else { return nil }
        small.interpolationQuality = .high
        small.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let tiny = small.makeImage() else { return nil }
        let input = CIImage(cgImage: tiny)
        let soft = input.clampedToExtent().applyingGaussianBlur(sigma: 5)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.5]).cropped(to: input.extent)
        picture = CIContext().createCGImage(soft, from: input.extent) ?? tiny
        colour = Self.strongest(small, width * height)
    }

    /// Nil for a grey picture.
    private static func strongest(_ context: CGContext, _ count: Int) -> NSColor? {
        guard let data = context.data?.bindMemory(to: UInt8.self, capacity: count * 4) else { return nil }
        var groups = [(weight: CGFloat, r: CGFloat, g: CGFloat, b: CGFloat)](repeating: (0, 0, 0, 0), count: 12)
        for index in 0..<count {
            let r = CGFloat(data[index * 4]) / 255, g = CGFloat(data[index * 4 + 1]) / 255, b = CGFloat(data[index * 4 + 2]) / 255
            let high = max(r, g, b), spread = high - min(r, g, b)
            guard spread > 0.12 else { continue }
            var hue = high == r ? (g - b) / spread : high == g ? 2 + (b - r) / spread : 4 + (r - g) / spread
            if hue < 0 { hue += 6 }
            let weight = spread * spread, group = min(11, Int(hue * 2))
            groups[group].weight += weight
            groups[group].r += r * weight
            groups[group].g += g * weight
            groups[group].b += b * weight
        }
        guard let best = groups.max(by: { $0.weight < $1.weight }), best.weight > CGFloat(count) * 0.0015 else { return nil }
        let mean = NSColor(srgbRed: best.r / best.weight, green: best.g / best.weight, blue: best.b / best.weight, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        mean.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: min(max(s, 0.55), 0.82), brightness: max(b, 0.88), alpha: 1)
    }
}

/// The wallpaper, filling its place. A calm gradient until it is known.
struct WallpaperPicture: View {
    let screen: String
    let theme: Theme
    var small = false
    @ObservedObject private var wallpaper = Wallpaper.shared

    var body: some View {
        if let picture = wallpaper.pictures[screen] ?? wallpaper.pictures.values.first {
            Color.clear.overlay(Image(nsImage: small ? picture.small : picture.large).resizable().interpolation(.high).scaledToFill()).clipped()
        } else {
            Scene(theme: theme)
        }
    }
}
