import SwiftUI

/// Painting what stands in front of the widgets on one wallpaper: the tools and everything they changed.
final class FrontPainting: ObservableObject {
    enum Tool: CaseIterable {
        case brush, object, wand
        var title: String {
            switch self {
            case .brush: return L("Brush")
            case .object: return L("Object")
            case .wand: return L("Magic wand")
            }
        }
        var icon: String {
            switch self {
            case .brush: return "paintbrush.pointed"
            case .object: return "person.crop.rectangle"
            case .wand: return "wand.and.rays"
            }
        }
        var help: String {
            switch self {
            case .brush: return L("Paint with the mouse.")
            case .object: return L("Click on a person, animal or thing: Widiko takes all of it.")
            case .wand: return L("Click on a colour: Widiko takes everything that looks like it.")
            }
        }
    }

    /// Where the painting comes from. Only your own is kept; the others may still get better by themselves.
    enum Origin { case own, velieko, found }

    let source: Wallpaper.Source, url: URL
    /// The size of the screen the wallpaper is on.
    let screen: CGSize
    /// The part of the wallpaper that is seen there.
    let fit: WallpaperFit
    /// The widget it was opened from.
    let widgetID: UUID?
    var isVideo: Bool { if case .video = source { return true } else { return false } }

    @Published var tool = Tool.brush { didSet { note = nil } }
    @Published var erases = false
    /// A part of the width of the picture.
    @Published var brush = 0.04
    @Published var tolerance = 0.15
    @Published var touching = true
    @Published var showsColour = true
    @Published fileprivate(set) var zoom = 1.0
    @Published private(set) var isReady = false
    /// The wallpaper could not be opened.
    @Published private(set) var hasFailed = false
    @Published private(set) var origin = Origin.found
    /// Said once, until the next click.
    @Published private(set) var note: String?
    /// Goes up with every change, so the canvas draws again.
    @Published private(set) var version = 0
    /// The wand or the search for an object is busy.
    @Published private(set) var isBusy = false
    /// What is still being looked for would be lost.
    var canFinish: Bool { isReady && !isBusy }

    fileprivate weak var canvas: FrontCanvas?
    private(set) var picture: CGImage?
    /// The widgets behind it, as large as the screen.
    private(set) var widgets: CGImage?
    private var automatic: CGImage?, hasVelieko = false
    private(set) var mask: CGContext?
    private typealias Step = (image: CGImage, origin: Origin)
    @Published private var past: [Step] = []
    @Published private var future: [Step] = []
    private var pixels: Fronts.Pixels?, objects: Fronts.Objects?, isPrepared = false
    private let work = DispatchQueue(label: "front", qos: .userInitiated)

    init?(_ source: Wallpaper.Source, screen: CGSize, fit: WallpaperFit = WallpaperFit(), widgetID: UUID? = nil, widgets: CGImage? = nil) {
        switch source {
        case .picture(let file): url = file
        case .video(let file, _, _): url = file
        case .colours: return nil
        }
        (self.source, self.fit, self.widgetID, self.widgets) = (source, fit, widgetID, widgets)
        self.screen = screen.width > 0 && screen.height > 0 ? screen : CGSize(width: 16, height: 10)
    }

    // MARK: Opening

    func load() {
        let source = source, url = url
        work.async { [weak self] in
            guard let picture = autoreleasepool(invoking: { Fronts.picture(source) }) else { return DispatchQueue.main.async { self?.hasFailed = true } }
            // The picture right away; looking what is in front takes a moment.
            DispatchQueue.main.async {
                self?.picture = picture
                self?.version += 1
            }
            let found = autoreleasepool { WallpaperSky.automatic(source).flatMap { $0.mask.cgImage(forProposedRect: nil, context: nil, hints: nil) }.flatMap(Fronts.inverted) }
            let own = Fronts.own(url), velieko = Fronts.velieko(url)
            DispatchQueue.main.async { self?.start(picture, own: own, velieko: velieko, found: found) }
            guard self != nil else { return }
            let width = min(1600, picture.width), pixels = Fronts.Pixels(picture, width: width, height: Self.height(picture, width))
            DispatchQueue.main.async { self?.pixels = pixels }
            let objects = autoreleasepool { Fronts.Objects(picture) }
            DispatchQueue.main.async {
                self?.objects = objects
                self?.isPrepared = true
            }
        }
    }

    private static func height(_ picture: CGImage, _ width: Int) -> Int { max(1, Int((Double(picture.height) * Double(width) / Double(picture.width)).rounded())) }

    func start(_ picture: CGImage, own: CGImage?, velieko: CGImage?, found: CGImage?) {
        let width = min(1600, picture.width)
        self.picture = picture
        (automatic, hasVelieko) = (found, velieko != nil)
        mask = Fronts.alpha(width, Self.height(picture, width))
        mask?.setLineCap(.round)
        mask?.setLineJoin(.round)
        fill(own ?? velieko ?? found)
        origin = own != nil ? .own : velieko != nil ? .velieko : .found
        (past, future) = ([], [])
        (isReady, hasFailed) = (mask != nil, mask == nil)
    }

    /// Everything the tools need is there.
    var hasTools: Bool { isReady && pixels != nil && isPrepared }
    var foundNothing: Bool { automatic == nil }

    // MARK: Changing

    private var area: CGRect { CGRect(x: 0, y: 0, width: mask?.width ?? 0, height: mask?.height ?? 0) }

    private func fill(_ image: CGImage?) {
        guard let mask else { return }
        mask.clear(area)
        mask.setBlendMode(.normal)
        mask.interpolationQuality = .high
        if let image { mask.draw(image, in: area) }
        version += 1
    }

    private func remember() {
        guard let image = mask?.makeImage() else { return }
        past.append((image, origin))
        if past.count > 25 { past.removeFirst() }
        future = []
    }

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    func undo() { if let now = current, let step = past.popLast() { future.append(now); go(to: step) } }
    func redo() { if let now = current, let step = future.popLast() { past.append(now); go(to: step) } }

    /// Nil in the middle of a stroke.
    private var current: Step? { isPainting ? nil : mask?.makeImage().map { ($0, origin) } }

    private func go(to step: Step) {
        note = nil
        origin = step.origin
        fill(step.image)
    }

    /// Puts back what the app finds itself.
    func analyse() {
        guard isReady, !isPainting else { return }
        note = nil
        if origin != .found { remember() }
        origin = .found
        fill(automatic)
    }

    private(set) var isPainting = false

    /// A line in pixels of the mask, from the lower left corner. The first one of a stroke can be undone.
    func paint(from a: CGPoint, to b: CGPoint, erasing: Bool) {
        guard isReady, let mask else { return }
        if !isPainting {
            remember()
            isPainting = true
            note = nil
            origin = .own
        }
        // The brush stays as large on the screen: zoomed in, it paints finer.
        mask.setLineWidth(brush * Double(mask.width) / zoom)
        mask.setBlendMode(erasing ? .clear : .normal)
        mask.setStrokeColor(gray: 1, alpha: 1)
        mask.move(to: a)
        mask.addLine(to: b)
        mask.strokePath()
        mask.setBlendMode(.normal)
        version += 1
    }

    func endPainting() { isPainting = false }

    /// A click with the object or the wand, in pixels of the mask from the lower left corner.
    func choose(at place: CGPoint, erasing: Bool) {
        guard isReady, let mask, area.contains(place), !isBusy else { return }
        let width = mask.width, height = mask.height
        switch tool {
        case .brush: return
        case .wand:
            guard let pixels else { return note = L("One moment…") }
            let tolerance = tolerance, touching = touching
            find(erasing, L("Nothing was chosen.")) {
                Fronts.image(Fronts.wand(pixels, x: Int(place.x), y: height - 1 - Int(place.y), tolerance: tolerance, touching: touching), width, height)
            }
        case .object:
            guard isPrepared else { return note = L("Looking for objects…") }
            guard let objects else { return note = L("Widiko sees no person, animal or thing here. Try the magic wand.") }
            find(erasing, L("There is no object there. Try the magic wand.")) { objects.object(at: CGPoint(x: place.x / Double(width), y: place.y / Double(height))) }
        }
    }

    private func find(_ erasing: Bool, _ nothing: String, _ search: @escaping () -> CGImage?) {
        isBusy = true
        work.async { [weak self] in
            let chosen = autoreleasepool(invoking: search)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isBusy = false
                guard let chosen, let mask = self.mask else { return self.note = nothing }
                self.remember()
                (self.note, self.origin) = (nil, .own)
                mask.setBlendMode(erasing ? .destinationOut : .normal)
                mask.interpolationQuality = .high
                mask.draw(chosen, in: self.area)
                mask.setBlendMode(.normal)
                self.version += 1
            }
        }
    }

    // MARK: Keeping

    /// White where something stands in front, as it is kept.
    func result() -> CGImage? {
        guard let mask, let image = mask.makeImage(), let context = Fronts.canvas(mask.width, mask.height) else { return nil }
        context.draw(image, in: area)
        context.setBlendMode(.sourceIn)
        context.setFillColor(.white)
        context.fill(area)
        return context.makeImage()
    }

    /// Whether something else is on the screen than when it was opened.
    var isChanged: Bool { canUndo }

    /// False when it could not be written; then nothing is lost yet.
    func save() -> Bool {
        guard isReady, isChanged else { return true }
        switch origin {
        case .own: return result().map { Fronts.save($0, for: url) } ?? false
        case .velieko: return Fronts.save(nil, for: url)
        // Without a painting of its own, Widiko would take the one from Velieko again.
        case .found: return hasVelieko ? result().map { Fronts.save($0, for: url) } ?? false : Fronts.save(nil, for: url)
        }
    }

    // MARK: Zoom

    static let zooms = 1.0...8.0
    func zoom(by factor: Double) { canvas?.setZoom(zoom * factor) }
    func showAll() { canvas?.setZoom(1) }

    var status: String {
        if hasFailed { return L("This wallpaper could not be opened.") }
        if let note { return note }
        if !isReady { return L("Looking what is in front…") }
        if isBusy { return L("One moment…") }
        switch origin {
        case .own: return L("Your own foreground.")
        case .velieko: return L("This is what you painted in Velieko.")
        case .found: return foundNothing ? L("Widiko found nothing in front: paint it yourself.") : L("This is what Widiko found.")
        }
    }

    /// A part of the wallpaper does not fit on the screen.
    var hasEdges: Bool {
        guard let picture else { return false }
        return !fit.isStandard || abs(Double(picture.width) / Double(picture.height) / (screen.width / screen.height) - 1) > 0.01
    }
}

// MARK: - From the window

extension Wallpaper {
    /// Someone can paint what is in front: there is a picture or video, and it stays in its place.
    func canPaint(on screen: String) -> Bool {
        guard let key = NSScreen.with(key: screen)?.key, !leaning.contains(key) else { return false }
        switch source(on: key) {
        case .picture, .video: return true
        case .colours, nil: return false
        }
    }
}

extension Editor {
    @MainActor func paintFront(for id: UUID?) {
        guard let screen = NSScreen.with(key: store.widget(id)?.screen ?? screenKey), let source = Wallpaper.shared.source(on: screen.key) else { return NSSound.beep() }
        // Those that are behind it already, and the one it is about.
        let behind = store.document.widgets.filter { $0.id == id || $0.isBehind && $0.visible && NSScreen.with(key: $0.screen)?.key == screen.key }, area = screen.frame, k = min(1, 1600 / area.width)
        let renderer = ImageRenderer(content: ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(behind) { widget in
                let frame = Desktop.frame(of: widget)
                WidgetView(widget: widget, theme: self.store.document.theme, k: widget.scale * k, stage: .picture, isPlaced: true).offset(x: (frame.minX - area.minX) * k, y: (area.maxY - frame.maxY) * k)
            }
        }.frame(width: area.width * k, height: area.height * k).clipped())
        renderer.scale = 2
        guard let new = FrontPainting(source, screen: area.size, fit: Wallpaper.shared.fit(on: screen.key), widgetID: id, widgets: behind.isEmpty ? nil : renderer.cgImage) else { return NSSound.beep() }
        new.load()
        front = new
    }

    /// Keeps what was painted. Then the widget it was opened from really stands behind it, as in the picture.
    func finishFront() {
        guard let painting = front else { return }
        guard painting.save() else { return store.message = L("Your painting could not be saved. Is the disk full?") }
        front = nil
        if painting.isChanged, let id = painting.widgetID, store.widget(id)?.isBehind == false, painting.result().map(Fronts.isEmpty) == false { store.changeWidget(id) { $0.isBehind = true } }
        Wallpaper.shared.refresh()
        Wallpaper.tidyMemory()
    }

    func cancelFront() {
        front = nil
        Wallpaper.tidyMemory()
    }

    func handleFront(_ event: NSEvent, _ painting: FrontPainting) -> Bool {
        // Escape never throws away what was painted.
        if event.keyCode == 53 { if painting.isChanged { NSSound.beep() } else { cancelFront() }; return true }
        guard event.modifierFlags.contains(.command) else { return [51, 117].contains(event.keyCode) }
        switch event.charactersIgnoringModifiers {
        case "+", "=": painting.zoom(by: 1.5)
        case "-", "_": painting.zoom(by: 1 / 1.5)
        case "0": painting.showAll()
        default: return false
        }
        return true
    }
}

/// In the settings of a widget: opens the page to paint.
struct FrontButton: View {
    let widget: Widget
    @ObservedObject private var wallpaper = Wallpaper.shared
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        if wallpaper.canPaint(on: widget.screen) {
            Button { Editor.shared.paintFront(for: widget.id) } label: { Label(L("Put wallpaper in front…"), systemImage: "paintbrush.pointed") }.explained(L("Choose which mountains or people stand in front of your widgets"))
                .buttonStyle(.link).help(L("Paint yourself which part of your wallpaper covers the widget."))
        } else if let key = NSScreen.with(key: widget.screen)?.key, wallpaper.leaning.contains(key), !settings.values.quiet.contains("leaning") {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Reason(L("Your wallpaper moves with the mouse in Velieko. Turn that off there to put widgets behind a part of it."))
                    if Neighbour.shared.canEdit, Neighbour.shared.clock.moves { Button(L("Turn it off")) { Neighbour.shared.change { $0.moves = false } }.controlSize(.small) }
                }
                Spacer(minLength: 0)
                CloseButton(what: "leaning")
            }
        }
    }
}

/// Undo, redo, and the two ways out, at the bottom of the window.
struct FrontFooter: View {
    @ObservedObject var painting: FrontPainting
    @ObservedObject var editor: Editor

    var body: some View {
        Button { painting.undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!painting.canUndo).help(L("Undo")).accessibilityLabel(L("Undo"))
        Button { painting.redo() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(!painting.canRedo).help(L("Redo")).accessibilityLabel(L("Redo"))
        Button(L("Cancel")) { editor.cancelFront() }.explained(L("Closes this without keeping it"))
        Button(L("Done")) { editor.finishFront() }.buttonStyle(.familyMain).disabled(!painting.canFinish).explained(L("Keeps this for this wallpaper"))
    }
}

/// The wallpaper on the left, the tools on the right.
struct FrontPage: View {
    @ObservedObject var painting: FrontPainting
    @Environment(\.style) private var style

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                CanvasHolder(painting: painting, accent: style.accent, shows: painting.showsColour, version: painting.version, brush: painting.brush, tool: painting.tool)
                    .overlay { if !painting.isReady && !painting.hasFailed { ProgressView() } }
                    .overlay(alignment: .bottomTrailing) { zoom.padding(10) }
                    .clipShape(style.shape())
                    .overlay(style.shape().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                HStack(spacing: 6) {
                    Text(painting.status)
                    if painting.isReady, painting.hasEdges, painting.note == nil { Text(L("The darker edges do not fit on your screen.")).foregroundColor(.quiet) }
                }
                .font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.8).frame(height: 18)
            }
            ScrollView { settings.padding(.bottom, 8) }.frame(width: 290)
        }
        .padding(.horizontal, 20).padding(.top, 6)
    }

    private var zoom: some View {
        HStack(spacing: 2) {
            button("minus.magnifyingglass", L("Zoom out") + " (⌘-)", painting.zoom > 1.001) { painting.zoom(by: 1 / 1.5) }
            Button { painting.showAll() } label: { Text("\(Int((painting.zoom * 100).rounded()))%").font(.system(size: 12, weight: .medium)).monospacedDigit().frame(width: 46, height: 26).contentShape(Rectangle()) }
                .help(L("Whole picture") + " (⌘0)").accessibilityLabel(L("Whole picture"))
            button("plus.magnifyingglass", L("Zoom in") + " (⌘+)", painting.zoom < 7.999) { painting.zoom(by: 1.5) }
        }
        .buttonStyle(.plain).foregroundColor(.white).padding(.horizontal, 4).background(Capsule().fill(Color.black.opacity(0.62))).disabled(!painting.isReady)
    }

    private func button(_ icon: String, _ title: String, _ isOn: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 26).contentShape(Rectangle()) }
            .disabled(!isOn).opacity(isOn ? 1 : 0.4).help(title).accessibilityLabel(title)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("The coloured part covers your widget. Add what stands in front, and take away what does not.") + (painting.isVideo ? " " + L("In a video this only works when the camera stands still.") : ""))
                .font(.system(size: 12)).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
            SettingsGroup(L("Tool")) {
                HStack(spacing: 8) { ForEach(FrontPainting.Tool.allCases, id: \.self, content: choice) }
                if !Fronts.findsObjects { Reason(L("Choosing an object needs macOS 14 or newer.")) }
                Picker(L("Add or take away"), selection: $painting.erases) {
                    Text(L("Add")).tag(false)
                    Text(L("Take away")).tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
                Reason(L("Hold Option, or use the right mouse button, for the other one."))
                Divider()
                switch painting.tool {
                case .brush:
                    Amount(title: L("Size"), value: $painting.brush, range: 0.01...0.15, percent: true, reset: painting.brush == 0.04 ? nil : { painting.brush = 0.04 })
                case .object:
                    Text(painting.tool.help).font(.system(size: 12)).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
                case .wand:
                    Text(painting.tool.help).font(.system(size: 12)).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
                    Amount(title: L("Tolerance"), value: $painting.tolerance, range: 0.02...0.5, percent: true, reset: painting.tolerance == 0.15 ? nil : { painting.tolerance = 0.15 })
                        .help(L("Low: only the same colour. High: also colours that look like it."))
                    SwitchRow(L("Only what touches"), $painting.touching, reset: painting.touching ? nil : { painting.touching = true })
                        .help(L("On: only the part around your click. Off: that colour everywhere."))
                }
            }
            Panel {
                SwitchRow(L("Show the colour"), $painting.showsColour)
                Button { painting.analyse() } label: { Label(L("Analyse"), systemImage: "wand.and.stars").frame(maxWidth: .infinity) }.explained(L("Lets your Mac look for people, animals and things, nothing leaves your Mac"))
                    .disabled(!painting.isReady).help(L("Puts back what Widiko finds itself. Undo brings your painting back."))
            }
            Reason(L("Zoom with a pinch, the mouse wheel or ⌘+ and ⌘-. Two fingers move the picture."))
        }
        .disabled(painting.hasFailed)
    }

    private func choice(_ tool: FrontPainting.Tool) -> some View {
        let on = painting.tool == tool, works = tool != .object || Fronts.findsObjects
        return Button { painting.tool = tool } label: {
            VStack(spacing: 5) {
                Image(systemName: tool.icon).font(.system(size: 17, weight: .medium)).frame(height: 20)
                Text(tool.title).font(.system(size: 11, weight: on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(on ? style.onAccent : .primary).frame(maxWidth: .infinity).frame(height: 54)
            .background(style.shape(0.6).fill(on ? style.accentColor : Color.primary.opacity(0.07))).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!works).opacity(works ? 1 : 0.4).help(tool.help).accessibilityLabel(tool.title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct CanvasHolder: NSViewRepresentable {
    let painting: FrontPainting
    let accent: NSColor
    // Only here so the canvas hears about every change.
    let shows: Bool, version: Int, brush: Double, tool: FrontPainting.Tool

    func makeNSView(context: Context) -> FrontCanvas { FrontCanvas(painting) }
    func updateNSView(_ view: FrontCanvas, context: Context) { view.update(accent) }
}

// MARK: - The picture

/// The wallpaper with the widgets behind what is painted. Zooms, moves and paints.
final class FrontCanvas: NSView {
    private let painting: FrontPainting
    private let picture = CALayer(), widgets = CALayer(), front = CALayer(), tint = CALayer(), frontMask = CALayer(), tintMask = CALayer(), outside = CAShapeLayer(), cursor = CAShapeLayer()
    /// The part of the picture in the middle, from the lower left corner.
    private var centre = CGPoint(x: 0.5, y: 0.5)
    private var last: CGPoint?, mouse: CGPoint?, drawn = -1

    init(_ painting: FrontPainting) {
        self.painting = painting
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        for part in [picture, widgets, front, frontMask, tintMask] { part.contentsGravity = .resize }
        (front.mask, tint.mask) = (frontMask, tintMask)
        outside.fillRule = .evenOdd
        outside.fillColor = NSColor.black.withAlphaComponent(0.5).cgColor
        (cursor.fillColor, cursor.strokeColor, cursor.lineWidth) = (nil, .white, 1.5)
        (cursor.shadowOpacity, cursor.shadowRadius, cursor.shadowOffset, cursor.isHidden) = (0.6, 1.5, .zero, true)
        for part in [picture, widgets, front, tint, outside, cursor] { layer?.addSublayer(part) }
        painting.canvas = self
        // Made again, for example after a look at another page: then the whole picture is there.
        if painting.zoom != 1 { DispatchQueue.main.async { painting.zoom = 1 } }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(L("What stands in front?"))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ accent: NSColor) {
        still {
            tint.backgroundColor = accent.withAlphaComponent(0.5).cgColor
            tint.isHidden = !painting.showsColour
        }
        if drawn != painting.version { show() }
        moveCursor()
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private func show() {
        drawn = painting.version
        let image = painting.mask?.makeImage()
        still {
            if picture.contents == nil, let new = painting.picture { (picture.contents, front.contents, widgets.contents) = (new, new, painting.widgets) }
            (frontMask.contents, tintMask.contents) = (image, image)
        }
        needsLayout = true
    }

    // MARK: Places

    /// The whole picture, as large as fits.
    private var fit: CGRect {
        guard let image = painting.picture, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / Double(image.width), bounds.height / Double(image.height)), size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// Where the picture is now. Zoomed in, it leaves no empty edges.
    private var whole: CGRect {
        let size = CGSize(width: fit.width * painting.zoom, height: fit.height * painting.zoom)
        func place(_ centre: Double, _ length: Double, _ room: Double) -> Double { length <= room ? (room - length) / 2 : min(0, max(room - length, room / 2 - centre * length)) }
        return CGRect(x: place(centre.x, size.width, bounds.width), y: place(centre.y, size.height, bounds.height), width: size.width, height: size.height)
    }

    /// The part of the picture that fills the screen.
    private func screen(_ whole: CGRect) -> CGRect {
        if !painting.fit.isStandard, whole.height > 0 {
            let part = painting.fit.seen(of: whole.width / whole.height, on: painting.screen.width / painting.screen.height)
            return CGRect(x: whole.minX + part.minX * whole.width, y: whole.minY + part.minY * whole.height, width: part.width * whole.width, height: part.height * whole.height)
        }
        let scale = min(whole.width / painting.screen.width, whole.height / painting.screen.height), size = CGSize(width: painting.screen.width * scale, height: painting.screen.height * scale)
        return CGRect(x: whole.midX - size.width / 2, y: whole.midY - size.height / 2, width: size.width, height: size.height)
    }

    override func layout() {
        super.layout()
        let whole = whole, screen = screen(whole)
        still {
            for part in [picture, front, tint] { part.frame = whole }
            for part in [frontMask, tintMask] { part.frame = CGRect(origin: .zero, size: whole.size) }
            widgets.frame = screen
            let path = CGMutablePath()
            path.addRect(whole)
            path.addRect(screen)
            outside.path = painting.hasEdges ? path : nil
        }
    }

    // MARK: Zoom

    /// What is below `point`, or in the middle, stays there.
    func setZoom(_ value: Double, at point: CGPoint? = nil) {
        let old = whole, new = min(max(value, FrontPainting.zooms.lowerBound), FrontPainting.zooms.upperBound)
        guard painting.isReady, old.width > 0, abs(new - painting.zoom) > 0.0005 else { return }
        let point = point ?? CGPoint(x: bounds.midX, y: bounds.midY), part = CGPoint(x: (point.x - old.minX) / old.width, y: (point.y - old.minY) / old.height)
        painting.zoom = new
        centre = CGPoint(x: part.x + (bounds.midX - point.x) / (fit.width * new), y: part.y + (bounds.midY - point.y) / (fit.height * new))
        settle()
    }

    func pan(_ x: Double, _ y: Double) {
        let whole = whole
        guard painting.zoom > 1, whole.width > 0 else { return }
        centre.x -= x / whole.width
        centre.y -= y / whole.height
        settle()
    }

    /// The middle as it is after staying inside, so moving back works at once.
    private func settle() {
        let whole = whole
        centre = CGPoint(x: (bounds.midX - whole.minX) / whole.width, y: (bounds.midY - whole.minY) / whole.height)
        needsLayout = true
        moveCursor()
    }

    override func magnify(with event: NSEvent) { setZoom(painting.zoom * (1 + event.magnification), at: place(event)) }

    override func scrollWheel(with event: NSEvent) {
        // A mouse wheel zooms, and two fingers with ⌘ as well; two fingers alone move the picture.
        guard event.hasPreciseScrollingDeltas, !event.modifierFlags.contains(.command) else {
            return setZoom(painting.zoom * exp(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1)), at: place(event))
        }
        pan(event.scrollingDeltaX, -event.scrollingDeltaY)
    }

    // MARK: Mouse

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
    private func place(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    /// A place in the view, in pixels of the mask.
    private func pixel(_ point: CGPoint) -> CGPoint? {
        let whole = whole
        guard let mask = painting.mask, whole.width > 0 else { return nil }
        return CGPoint(x: (point.x - whole.minX) / whole.width * Double(mask.width), y: (point.y - whole.minY) / whole.height * Double(mask.height))
    }

    private func erases(_ event: NSEvent, _ other: Bool) -> Bool { painting.erases != (other || event.modifierFlags.contains(.option)) }

    private func press(_ event: NSEvent, other: Bool) {
        window?.makeFirstResponder(nil)
        mouse = place(event)
        guard painting.isReady, last == nil, let spot = pixel(place(event)) else { return }
        guard painting.tool == .brush else { return painting.choose(at: spot, erasing: erases(event, other)) }
        last = spot
        painting.paint(from: spot, to: spot, erasing: erases(event, other))
    }

    private func drag(_ event: NSEvent, other: Bool) {
        mouse = place(event)
        if let from = last, let spot = pixel(place(event)) {
            painting.paint(from: from, to: spot, erasing: erases(event, other))
            last = spot
        }
        moveCursor()
    }

    private func release() {
        last = nil
        painting.endPainting()
    }

    override func mouseDown(with event: NSEvent) { press(event, other: false) }
    override func mouseDragged(with event: NSEvent) { drag(event, other: false) }
    override func mouseUp(with event: NSEvent) { release() }
    override func rightMouseDown(with event: NSEvent) { press(event, other: true) }
    override func rightMouseDragged(with event: NSEvent) { drag(event, other: true) }
    override func rightMouseUp(with event: NSEvent) { release() }
    override func otherMouseDragged(with event: NSEvent) { pan(event.deltaX, -event.deltaY) }
    override func viewWillMove(toWindow newWindow: NSWindow?) { if newWindow == nil { release() } }

    override func mouseMoved(with event: NSEvent) { mouse = place(event); moveCursor() }
    override func mouseExited(with event: NSEvent) { mouse = nil; moveCursor() }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

    /// A circle as large as the brush; that stays the same when zooming.
    private func moveCursor() {
        still {
            guard let mouse, painting.isReady, painting.tool == .brush else { return cursor.isHidden = true }
            let size = painting.brush * fit.width
            cursor.path = CGPath(ellipseIn: CGRect(x: mouse.x - size / 2, y: mouse.y - size / 2, width: size, height: size), transform: nil)
            cursor.isHidden = false
        }
    }
}
