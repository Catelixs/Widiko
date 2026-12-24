import AppKit
import Combine
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The user's own pictures: copies, so a widget survives when the original is moved.
enum Images {
    private static let folder = AppInfo.support.appendingPathComponent("Images", isDirectory: true)
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 64 << 20
        return cache
    }()
    /// Enough for an album; more would only take room.
    static let most = 200
    private static let largestFile = 150 << 20

    static func url(_ name: String) -> URL? { name.isEmpty || name.hasPrefix(".") || name.contains("/") ? nil : folder.appendingPathComponent(name) }

    /// Pictures that move are kept as they are, and are recognised by their name.
    static func isMoving(_ name: String) -> Bool { name.contains(".moving.") }

    static func load(_ name: String) -> NSImage? {
        guard let url = url(name) else { return nil }
        if let image = cache.object(forKey: name as NSString) { return image }
        guard let image = isMoving(name) ? thumbnail(url, 1024) : NSImage(contentsOf: url) else { return nil }
        let pixels = image.representations.first.map { $0.pixelsWide * $0.pixelsHigh } ?? 0
        cache.setObject(image, forKey: name as NSString, cost: pixels * 4)
        return image
    }

    private static var sizes: [String: CGSize] = [:]
    private static let steps = [256, 384, 512, 768, 1024, 1536]

    /// No larger than needed to fill a place of this size, in points: a small widget does not need a photo of 11 MB in memory.
    static func load(_ name: String, filling place: CGSize) -> NSImage? {
        guard let url = url(name), !isMoving(name), place.width > 0, place.height > 0 else { return load(name) }
        let size: CGSize
        if let known = sizes[name] { size = known } else {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let wide = facts[kCGImagePropertyPixelWidth] as? Double, let high = facts[kCGImagePropertyPixelHeight] as? Double, wide > 0, high > 0 else { return load(name) }
            size = CGSize(width: wide, height: high)
            sizes[name] = size
        }
        let sharp = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        let needed = max(size.width, size.height) * max(place.width / size.width, place.height / size.height) * sharp
        guard let step = steps.first(where: { Double($0) >= needed }), Double(step) < max(size.width, size.height) else { return load(name) }
        let key = "\(step) \(name)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let image = thumbnail(url, step) else { return load(name) }
        cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height) * 4)
        return image
    }

    /// The window closed: what is on the desktop holds its own pictures.
    static func forget() {
        cache.removeAllObjects()
        MovingPicture.Frames.forget()
    }

    /// For a list with many pictures.
    static func small(_ name: String) -> NSImage? {
        let key = "small " + name as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let url = url(name), let image = thumbnail(url, 160) else { return nil }
        cache.setObject(image, forKey: key, cost: 160 * 160 * 4)
        return image
    }

    private static func thumbnail(_ url: URL, _ pixels: Int) -> NSImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { picture($0, pixels) }.map { NSImage(cgImage: $0, size: .zero) }
    }

    /// A tiny file can claim to be a picture of a hundred thousand by a hundred thousand, and opening it would fill the memory of the Mac.
    /// Also the largest cameras stay far below this.
    static func isWithinReason(_ source: CGImageSource, _ most: Int = 300_000_000) -> Bool {
        guard let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let wide = facts[kCGImagePropertyPixelWidth] as? Int, let high = facts[kCGImagePropertyPixelHeight] as? Int else { return false }
        return wide > 0 && high > 0 && wide <= most / high
    }

    private static func picture(_ source: CGImageSource, _ pixels: Int, _ most: Int = 300_000_000) -> CGImage? {
        guard isWithinReason(source, most) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Stores a copy that is no larger than needed, without hidden details such as the location.
    /// A photo in a shared file was made smaller already, so there `most` is lower.
    static func add(_ url: URL, most: Int = 300_000_000) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = picture(source, 2048, most) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let type = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
        // A GIF, or another picture that moves. Other files with more pictures are photos with extras.
        if CGImageSourceGetCount(source) > 1, let type, let end = [UTType.gif: "gif", .png: "png", .webP: "webp"][type],
           let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= largestFile, isWithinReason(source, 40_000_000),
           let plain = (try? Data(contentsOf: url)).flatMap({ Moving.plain($0, end) }) {
            let name = UUID().uuidString + ".moving." + end
            return (try? plain.write(to: folder.appendingPathComponent(name))) == nil ? nil : name
        }
        let opaque = [.none, .noneSkipLast, .noneSkipFirst].contains(image.alphaInfo)
        let name = UUID().uuidString + (opaque ? ".jpg" : ".png")
        guard let output = CGImageDestinationCreateWithURL(folder.appendingPathComponent(name) as CFURL, (opaque ? UTType.jpeg : .png).identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(output) ? name : nil
    }

    static func isPicture(_ url: URL) -> Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true }

    /// The pictures in these files and folders, in the order of the Finder.
    static func files(in chosen: [URL]) -> [URL] {
        chosen.flatMap { url -> [URL] in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return isPicture(url) ? [url] : [] }
            let inside = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            return inside.filter(isPicture).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        }
    }

    /// Copies pictures without holding up the window; `done` gets the names of those that worked.
    static func add(_ chosen: [URL], _ done: @escaping ([String]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let all = files(in: chosen), files = Array(all.prefix(most))
            let names = files.compactMap { url in autoreleasepool { add(url) } }
            DispatchQueue.main.async {
                if names.isEmpty { Store.shared.message = L("This image could not be opened.") } else {
                    if names.count < files.count { Store.shared.message = L("Some photos could not be opened.") }
                    if all.count > most { Store.shared.message = L("An album has room for %@ photos; the first ones were added.", String(most)) }
                    done(names)
                }
            }
        }
    }

    /// Asks for one picture, or for photos and folders with photos.
    static func choose(many: Bool = false, _ done: @escaping ([String]) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = many
        panel.canChooseDirectories = many
        panel.prompt = L("Choose")
        if many { panel.message = L("Choose one or more photos, a folder with photos, or a GIF.") }
        guard panel.runModal() == .OK else { return }
        add(panel.urls, done)
    }

    /// Removes copies that no widget uses any more. Looks in every file with widgets, also the copies that were kept.
    static func prune(in support: URL = AppInfo.support, olderThan age: TimeInterval = 86_400) {
        let files = FileManager.default, folder = support.appendingPathComponent("Images", isDirectory: true)
        guard let images = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.addedToDirectoryDateKey, .creationDateKey]), !images.isEmpty,
              let lists = try? files.contentsOfDirectory(at: support, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "json" }), !lists.isEmpty else { return }
        var used = ""
        for list in lists {
            // One that cannot be read may need any picture.
            guard let text = try? String(contentsOf: list, encoding: .utf8) else { return }
            used += text
        }
        for image in images where !used.contains(image.lastPathComponent) {
            let dates = try? image.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
            // Only copies Widiko made: their names start with an id.
            guard UUID(uuidString: String(image.lastPathComponent.prefix(36))) != nil,
                  let made = dates?.addedToDirectoryDate ?? dates?.creationDate, Date().timeIntervalSince(made) >= age else { continue }
            try? files.removeItem(at: image)
        }
    }
}

// MARK: - Albums

extension Element {
    /// All photos of an album; one for an ordinary photo.
    var photos: [String] {
        get { ([image] + more).filter { !$0.isEmpty } }
        set {
            let all = newValue.filter { !$0.isEmpty }
            image = all.first ?? ""
            more = Array(all.dropFirst().prefix(Images.most - 1))
        }
    }
    /// Seconds between two photos.
    static let intervals: [Double] = [5, 10, 30, 60, 300, 900, 1800, 3600, 14_400, 43_200, 86_400]

    static func title(ofInterval seconds: Double) -> String {
        switch seconds {
        case ..<60: return L("%@ seconds", String(Int(seconds)))
        case 60: return L("1 minute")
        case ..<3600: return L("%@ minutes", String(Int(seconds / 60)))
        case 3600: return L("1 hour")
        case ..<86_400: return L("%@ hours", String(Int(seconds / 3600)))
        default: return L("1 day")
        }
    }
}

/// Which photo of an album is shown. Follows from the time, so every picture of a widget shows the same one.
final class Album: ObservableObject {
    static let shared = Album()
    /// How many times someone clicked to see the next one.
    @Published private(set) var clicks: [UUID: Int] = [:]

    func next(_ id: UUID) { clicks[id, default: 0] += 1 }

    /// Counts from midnight here, so a new day brings a new photo.
    static func turn(_ element: Element, _ now: Date, zone: TimeZone = .current) -> Int {
        Int(((now.timeIntervalSinceReferenceDate + Double(zone.secondsFromGMT(for: now))) / max(1, element.interval)).rounded(.down))
    }

    static func index(_ element: Element, turn: Int) -> Int {
        let count = element.photos.count
        guard count > 1 else { return 0 }
        let place = ((turn % count) + count) % count
        return element.shuffles && count > 2 ? order(element.id, count, round: (turn - place) / count)[place] : place
    }

    /// Every photo comes once in a round, and never twice in a row.
    private static func order(_ id: UUID, _ count: Int, round: Int) -> [Int] {
        func mixed(_ round: Int) -> [Int] {
            let bytes = id.uuid
            var seed = (UInt64(bytes.0) << 24 | UInt64(bytes.1) << 16 | UInt64(bytes.2) << 8 | UInt64(bytes.3)) &+ UInt64(bitPattern: Int64(round)) &* 0x9E37_79B9_7F4A_7C15
            func random(_ below: Int) -> Int {
                seed = seed &+ 0x9E37_79B9_7F4A_7C15
                var z = (seed ^ (seed >> 30)) &* 0xBF58_476D_1CE4_E5B9
                z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                return Int((z ^ (z >> 31)) % UInt64(below))
            }
            var all = Array(0..<count)
            for last in stride(from: count - 1, to: 0, by: -1) { all.swapAt(last, random(last + 1)) }
            return all
        }
        var new = mixed(round)
        // Not the last one, so the next round still knows what this one ends with.
        if new[0] == mixed(round - 1)[count - 1] { new.swapAt(0, 1) }
        return new
    }
}

/// One photo, an album that changes by itself, or a picture that moves.
struct PhotoView: View {
    let element: Element
    let shape: Outline
    let border: Color
    let k: Double
    let stage: Stage
    @ObservedObject private var album = Album.shared

    var body: some View {
        let photos = element.photos
        if photos.count > 1, stage != .sample {
            // Short times need their own clock; the others change on the minute.
            if element.interval < 60 {
                TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: max(1, element.interval))) { show(photos, $0.date) }
            } else {
                TimelineView(.everyMinute) { show(photos, $0.date) }
            }
        } else { picture(photos.first ?? "") }
    }

    private func show(_ photos: [String], _ now: Date) -> some View {
        // A clock that ticks just before the change should show what comes.
        let turn = Album.turn(element, now.addingTimeInterval(0.05)) + (album.clicks[element.id] ?? 0), name = photos[min(Album.index(element, turn: turn), photos.count - 1)]
        return ZStack { picture(name).id(name).transition(.opacity) }
            .animation(element.fades && (stage == .desktop || stage == .canvas) ? .easeInOut(duration: 0.9) : nil, value: name)
            .contentShape(Rectangle())
            .gesture(TapGesture().onEnded { album.next(element.id) }, including: stage == .desktop && element.turnsOnClick ? .all : .subviews)
            .accessibilityLabel(L("Photo album"))
    }

    @ViewBuilder private func picture(_ name: String) -> some View {
        let line = shape.strokeBorder(border, lineWidth: element.borderWidth * k), place = CGSize(width: element.width * k, height: element.height * k)
        if Images.isMoving(name), stage == .desktop || stage == .canvas, let url = Images.url(name) {
            let moving = MovingPicture(url: url, speed: element.speed, fits: element.fitsImage, look: .init(saturation: element.saturation, brightness: element.brightness, blur: element.blur * k), outline: shape).overlay(line)
            // The whole picture: its corners and border go around the picture, not around the empty room next to it.
            if element.fitsImage, let size = Images.load(name)?.size, size.width > 0, size.height > 0 { moving.aspectRatio(size.width / size.height, contentMode: .fit).frame(maxWidth: .infinity, maxHeight: .infinity) } else { moving }
        } else if element.fitsImage, let image = Images.load(name, filling: place) {
            Image(nsImage: image).resizable().interpolation(.high).saturation(element.saturation).brightness(element.brightness).blur(radius: element.blur * k)
                .clipShape(shape).overlay(line).aspectRatio(image.size.width / max(1, image.size.height), contentMode: .fit).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let image = Images.load(name, filling: place) {
            Color.clear
                .overlay(Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                    .saturation(element.saturation).brightness(element.brightness).blur(radius: element.blur * k))
                .clipShape(shape).overlay(line)
        }
    }
}

// MARK: - Pictures that move

/// Core Animation shows the pictures one after another, so Widiko itself has nothing to do while they move.
struct MovingPicture: NSViewRepresentable {
    struct Look: Hashable {
        var saturation = 1.0, brightness = 0.0, blur = 0.0
        var isPlain: Bool { saturation == 1 && brightness == 0 && blur < 0.1 }
    }

    let url: URL
    let speed: Double
    let fits: Bool
    let look: Look
    let outline: Outline

    final class PictureView: NSView {
        private let picture = CALayer(), shape = CAShapeLayer()
        private var wish: (url: URL, look: Look, pixels: Int)?
        private var frames: Frames?
        private var speed = 1.0
        private var pending: DispatchWorkItem?
        var outline = Outline(shape: .rounded, radius: 0) { didSet { if outline != oldValue { needsLayout = true } } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.addSublayer(picture)
            layer?.mask = shape
            picture.masksToBounds = true
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        deinit { pending?.cancel() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.frame = bounds
            shape.frame = bounds
            // Pictures count from the bottom, shapes from the top.
            shape.path = outline.path(in: bounds).applying(CGAffineTransform(scaleX: 1, y: -1).concatenating(CGAffineTransform(translationX: 0, y: bounds.height))).cgPath
            CATransaction.commit()
            if let wish { show(wish.url, wish.look, speed, fits: picture.contentsGravity == .resizeAspect) }
        }

        func show(_ url: URL, _ look: Look, _ speed: Double, fits: Bool) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            picture.contentsGravity = fits ? .resizeAspect : .resizeAspectFill
            CATransaction.commit()
            // In steps, so another size does not mean reading everything again.
            let side = max(bounds.width, bounds.height) * (window?.backingScaleFactor ?? 2), pixels = side <= 0 ? 0 : [160, 240, 320, 480, 640, 800, 960, 1280].first { Double($0) >= side } ?? 1600
            if speed != self.speed {
                self.speed = speed
                play()
            }
            if let wish, wish.url == url, wish.look == look, wish.pixels == pixels { return }
            let isFirst = frames == nil
            wish = (url, look, pixels)
            guard pixels > 0 else { return }
            pending?.cancel()
            // A slider that moves asks for this many times a second.
            let work = DispatchWorkItem { [weak self] in
                Frames.load(url, pixels, look) { frames in
                    guard let self, let wish = self.wish, wish.url == url, wish.look == look, wish.pixels == pixels, let frames else { return }
                    self.frames = frames
                    self.play()
                }
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (isFirst ? 0 : 0.2), execute: work)
        }

        private func play() {
            guard let frames else { return }
            picture.removeAnimation(forKey: "play")
            picture.contents = frames.pictures.first
            guard frames.pictures.count > 1 else { return }
            let animation = CAKeyframeAnimation(keyPath: "contents")
            animation.values = frames.pictures
            animation.keyTimes = frames.starts.map { NSNumber(value: $0 / frames.length) } + [1]
            animation.calculationMode = .discrete
            animation.duration = frames.length / max(0.1, speed)
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
            // At the same point everywhere, also when it is drawn again.
            animation.beginTime = floor(CACurrentMediaTime() / animation.duration) * animation.duration
            picture.add(animation, forKey: "play")
        }

        var isPlaying: Bool { picture.animation(forKey: "play") != nil }
    }

    func makeNSView(context: Context) -> PictureView { PictureView() }

    func updateNSView(_ view: PictureView, context: Context) {
        view.outline = outline
        view.show(url, look, speed, fits: fits)
    }

    /// The separate pictures, no larger than needed.
    final class Frames {
        let pictures: [CGImage]
        /// When each of them starts, in seconds.
        let starts: [Double]
        let length: Double
        /// All pictures of one GIF together; a long one gets smaller pictures, and in the end fewer.
        static let budget = 64 << 20
        private static let cache: NSCache<NSString, Frames> = {
            let cache = NSCache<NSString, Frames>()
            cache.totalCostLimit = budget
            return cache
        }()
        static func forget() { cache.removeAllObjects() }
        private static let queue = DispatchQueue(label: "moving pictures", qos: .userInitiated)
        private static let context = CIContext()

        private init(_ pictures: [CGImage], _ starts: [Double], _ length: Double) { (self.pictures, self.starts, self.length) = (pictures, starts, length) }

        static func load(_ url: URL, _ pixels: Int, _ look: Look, _ done: @escaping (Frames?) -> Void) {
            let key = "\(url.lastPathComponent) \(pixels) \(look)" as NSString
            if let known = cache.object(forKey: key) { return done(known) }
            queue.async {
                let frames = cache.object(forKey: key) ?? read(url, pixels, look)
                if let frames { cache.setObject(frames, forKey: key, cost: frames.pictures.reduce(0) { $0 + $1.bytesPerRow * $1.height }) }
                DispatchQueue.main.async { done(frames) }
            }
        }

        static func read(_ url: URL, _ pixels: Int, _ look: Look = Look()) -> Frames? {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), case let count = CGImageSourceGetCount(source), count > 0,
                  let first = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            let largest = Double(max(first.width, first.height, 1)), area = Double(first.width * first.height)
            var side = min(Double(pixels), largest)
            // Four bytes for every point.
            func cost(_ side: Double) -> Double { area * (side / largest) * (side / largest) * 4 }
            while cost(side) * Double(count) > Double(budget), side > 240 { side *= 0.85 }
            let step = max(1, Int((cost(side) * Double(count) / Double(budget)).rounded(.up)))
            let width = max(1, Int(Double(first.width) * side / largest)), height = max(1, Int(Double(first.height) * side / largest))
            var pictures: [CGImage] = [], starts: [Double] = [], time = 0.0
            for index in 0..<count {
                if index % step == 0 {
                    autoreleasepool {
                        guard let frame = CGImageSourceCreateImageAtIndex(source, index, [kCGImageSourceShouldCache: false] as CFDictionary),
                              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
                        context.interpolationQuality = .high
                        context.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
                        guard let small = context.makeImage() else { return }
                        pictures.append(look.isPlain ? small : changed(small, look, scale: Double(width) / Double(pixels)))
                        starts.append(time)
                    }
                }
                time += delay(source, index)
            }
            return pictures.isEmpty ? nil : Frames(pictures, starts, max(time, 0.02))
        }

        private static func changed(_ image: CGImage, _ look: Look, scale: Double) -> CGImage {
            let input = CIImage(cgImage: image)
            var output = input.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: look.saturation, kCIInputBrightnessKey: look.brightness])
            if look.blur >= 0.1 { output = output.clampedToExtent().applyingGaussianBlur(sigma: look.blur * 2 * scale).cropped(to: input.extent) }
            return context.createCGImage(output, from: input.extent) ?? image
        }

        /// How long one picture stays. Browsers show very short times as a tenth of a second, and people make their GIFs for that.
        private static func delay(_ source: CGImageSource, _ index: Int) -> Double {
            let all = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
            for (group, exact, usual) in [(kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
                                          (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
                                          (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime)] {
                guard let part = all[group] as? [CFString: Any], let time = (part[exact] as? Double) ?? (part[usual] as? Double) else { continue }
                return time < 0.011 ? 0.1 : time
            }
            return 0.1
        }
    }
}

// MARK: - Choosing

/// All pictures of one part, to add, remove and put in another order.
struct PhotoList: View {
    let element: Element
    let widget: Widget
    let editor: Editor
    @Environment(\.style) private var style

    var body: some View {
        let photos = element.photos
        VStack(alignment: .leading, spacing: 10) {
            Button { editor.choosePhotos(widget.id, element.id) } label: {
                Label(photos.isEmpty ? L("Choose photos or a GIF…") : L("Add photos…"), systemImage: "photo.badge.plus").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            if photos.isEmpty {
                Text(L("Choose more than one, and they take turns.")).font(.system(size: 12)).foregroundColor(.secondary)
            } else {
                // Not a lazy grid: some of these places have to know the height at once.
                let shown = Array(photos.prefix(24).enumerated())
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(stride(from: 0, to: shown.count, by: 4)), id: \.self) { row in
                        HStack(spacing: 6) { ForEach(shown[row..<min(row + 4, shown.count)], id: \.offset) { index, name in tile(name, index, photos.count) } }
                    }
                }
                if photos.count > shown.count { Text(L("and %@ more", String(photos.count - shown.count))).font(.system(size: 12)).foregroundColor(.secondary) }
            }
        }
    }

    private func change(_ body: @escaping (inout [String]) -> Void) {
        Store.shared.changeWidget(widget.id) { widget in
            guard let index = widget.elements.firstIndex(where: { $0.id == element.id }) else { return }
            var photos = widget.elements[index].photos
            body(&photos)
            widget.elements[index].photos = photos
        }
    }

    private func tile(_ name: String, _ index: Int, _ count: Int) -> some View {
        PhotoTile(name: name) { change { if $0.indices.contains(index) { $0.remove(at: index) } } }
            .contextMenu {
                if index > 0 { Button(L("Earlier")) { change { if $0.indices.contains(index) { $0.swapAt(index, index - 1) } } } }
                if index < count - 1 { Button(L("Later")) { change { if $0.indices.contains(index + 1) { $0.swapAt(index, index + 1) } } } }
                Button(L("Remove")) { change { if $0.indices.contains(index) { $0.remove(at: index) } } }
            }
    }
}

private struct PhotoTile: View {
    let name: String
    let remove: () -> Void
    @Local private var isHovered = false

    var body: some View {
        Color.primary.opacity(0.08)
            .overlay { if let image = Images.small(name) { Image(nsImage: image).resizable().scaledToFill() } }
            .frame(width: 58, height: 44).clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(alignment: .bottomLeading) {
                if Images.isMoving(name) { Text(verbatim: "GIF").font(.system(size: 8, weight: .bold)).foregroundColor(.white).padding(.horizontal, 4).padding(.vertical, 1).background(Capsule().fill(Color.black.opacity(0.65))).padding(3) }
            }
            .overlay(alignment: .topTrailing) {
                if isHovered {
                    Button(action: remove) {
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundColor(.white).frame(width: 17, height: 17).background(Circle().fill(Color.black.opacity(0.7)))
                    }
                    .buttonStyle(.plain).padding(3).help(L("Remove")).accessibilityLabel(L("Remove"))
                }
            }
            .onHover { isHovered = $0 }
    }
}

/// How an album changes, or how fast a GIF moves. Only what matters for these photos.
struct AlbumSettings: View {
    let element: Element
    let widget: Widget
    let standard: Element

    private func bind<T: Equatable>(_ path: WritableKeyPath<Element, T>) -> Binding<T> {
        Binding(get: { element[keyPath: path] }, set: { set(path, $0) })
    }

    private func set<T>(_ path: WritableKeyPath<Element, T>, _ value: T) {
        Store.shared.changeWidget(widget.id, group: "\(element.id)\(path.hashValue)") { widget in
            guard let index = widget.elements.firstIndex(where: { $0.id == element.id }) else { return }
            widget.elements[index][keyPath: path] = value
        }
    }

    private func back<T: Equatable>(_ path: WritableKeyPath<Element, T>) -> (() -> Void)? {
        element[keyPath: path] == standard[keyPath: path] ? nil : { set(path, standard[keyPath: path]) }
    }

    var body: some View {
        // Nothing to set before there is a photo.
        if !element.photos.isEmpty { settings }
    }

    @ViewBuilder private var settings: some View {
        let few = Limits(element: element, widget: widget, standard: standard).why(\Element.interval)
        Together(why: few) {
            let own = Element.intervals.contains(element.interval) ? [] : [element.interval]
            MenuRow(L("Next photo after"), bind(\.interval), (own + Element.intervals).map { ($0, Element.title(ofInterval: $0)) }, reset: back(\.interval))
            SwitchRow(L("Mixed order"), bind(\.shuffles), reset: back(\.shuffles))
            SwitchRow(L("Fade over"), bind(\.fades), reset: back(\.fades))
            SwitchRow(L("Click for the next photo"), bind(\.turnsOnClick), reset: back(\.turnsOnClick))
        }
        if element.photos.contains(where: Images.isMoving) {
            Amount(title: L("Speed of the GIF"), value: bind(\.speed), range: 0.25...3, percent: true, reset: back(\.speed))
        }
    }
}

extension Editor {
    /// Asks for photos for this part; without one, for the first photo in the widget.
    func choosePhotos(_ widgetID: UUID, _ elementID: UUID? = nil) {
        Images.choose(many: true) { self.give($0, to: widgetID, elementID) }
    }

    func give(_ names: [String], to widgetID: UUID, _ elementID: UUID? = nil) {
        store.changeWidget(widgetID) { widget in
            // A mood board: every empty place gets a photo first.
            let empty = widget.elements.indices.filter { widget.elements[$0].kind == .image && widget.elements[$0].photos.isEmpty }
            if elementID == nil, empty.count > 1 { return zip(empty, names).forEach { widget.elements[$0].photos = [$1] } }
            guard let index = widget.elements.firstIndex(where: { elementID == nil ? $0.kind == .image : $0.id == elementID }) else { return }
            widget.elements[index].photos += names
        }
    }

    /// Photos or a GIF from the Finder: into the photo widget below the mouse, or as a new widget there.
    func drop(_ urls: [URL], at point: CGPoint) {
        let store = store
        Images.add(urls) { names in
            if let target = Desktop.present(store.document.widgets).last(where: { Desktop.covers($0, point) && $0.elements.contains { $0.kind == .image } }) {
                self.widgetID = target.id
                return self.give(names, to: target.id)
            }
            var widget = Presets.widget(names.count > 1 ? "Photo album" : names.contains(where: Images.isMoving) ? "GIF" : "Photo").copied()
            if let index = widget.elements.firstIndex(where: { $0.kind == .image }) { widget.elements[index].photos = names }
            // The shape of the picture itself, when there is only one.
            if names.count == 1, let image = Images.load(names[0]), image.size.width > 0, image.size.height > 0 {
                let shape = min(max(image.size.width / image.size.height, 0.4), 2.6), area = 356.0 * 200
                widget = widget.resized(width: (area * shape).squareRoot().rounded(), height: (area / shape).squareRoot().rounded())
            }
            let size = CGSize(width: widget.width * widget.scale, height: widget.height * widget.scale)
            Desktop.place(&widget, at: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height))
            store.change { $0.widgets.append(widget); $0.showsWidgets = true }
            self.widgetID = widget.id
        }
    }
}
