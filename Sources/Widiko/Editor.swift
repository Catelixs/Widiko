import SwiftUI

/// What is selected in the window, and the actions on it.
final class Editor: ObservableObject {
    static let shared = Editor()

    @Published var widgetID: UUID? { didSet { if widgetID != oldValue { elementID = nil }; if widgetID != nil { isClock = false } } }
    /// Velieko's clock is chosen, instead of a widget.
    @Published var isClock = false
    @Published var elementID: UUID?
    @Published var tab = Tab.widgets
    /// Which settings are open, for a part and for the whole widget.
    @Published var elementPage = ElementPage.content
    @Published var widgetPage = WidgetPage.style
    /// The list of parts to add is open.
    @Published var isAdding = false
    /// One widget fills the page, instead of the whole desktop.
    @Published var isEditing = false { didSet { if isEditing { isPlanning = false } else { elementID = nil } } }
    /// Widiko puts a whole desktop together, see `Arranger.swift`.
    @Published var isPlanning = false
    /// What the list of widgets is limited to.
    @Published var query = ""
    /// The groups with more options that are open.
    @Published var opened: Set<String> = []
    /// An element whose look can be given to another one.
    @Published var copiedLook: Element?
    @Published var category: Category?
    /// The screen in the preview.
    @Published var screenKey = ""
    var screen: NSScreen? { NSScreen.with(key: screenKey) }
    var store: Store { .shared }

    var widget: Widget? { store.widget(widgetID) }
    var element: Element? { widget?.elements.first { $0.id == elementID } }

    func add(_ preset: Widget) {
        var widget = preset.copied()
        widget.screen = screen?.key ?? ""
        // Never on top of another widget or Velieko's clock, as long as there is room.
        if let place = Desktop.freePlace(for: widget, among: store.document.widgets) { Desktop.place(&widget, at: place) }
        store.change { $0.widgets.append(widget); $0.showsWidgets = true }
        widgetID = widget.id
    }

    /// From the list of ready-made widgets. A widget for photos asks for them right away.
    func addFromGallery(_ preset: Widget) {
        add(preset)
        show()
        guard let widget, widget.elements.contains(where: { $0.kind == .image && $0.photos.isEmpty }) else { return }
        DispatchQueue.main.async { self.choosePhotos(widget.id) }
    }

    /// Back to the desktop, to see what was added.
    func show() {
        isPlanning = false
        isEditing = false
        tab = .widgets
    }

    /// The page where Widiko makes a complete desktop.
    func plan() {
        show()
        chooseNothing()
        isPlanning = true
    }

    func chooseClock() {
        widgetID = nil
        isEditing = false
        tab = .widgets
        if !isClock { isClock = true }
    }

    func chooseNothing() {
        widgetID = nil
        isClock = false
    }

    /// Velieko's clock has its own steps back.
    var canUndo: Bool { isClock ? Neighbour.shared.canUndo : store.canUndo }
    var canRedo: Bool { isClock ? Neighbour.shared.canRedo : store.canRedo }

    func undo() {
        if isClock { return Neighbour.shared.undo() }
        store.undo()
        // The colours of an earlier wallpaper do not come back.
        followWallpaper()
    }

    func redo() {
        if isClock { return Neighbour.shared.redo() }
        store.redo()
        followWallpaper()
    }

    func addEmpty() {
        guard let empty = Presets.all.first(where: { $0.widget.elements.isEmpty }) else { return }
        add(empty.widget)
        tab = .widgets
        isEditing = true
    }

    /// Selects a widget from the list, and shows the screen it is on.
    func choose(_ widget: Widget) {
        widgetID = widget.id
        if let key = NSScreen.with(key: widget.screen)?.key { screenKey = key }
    }

    func duplicate(_ id: UUID) {
        guard let original = store.widget(id).map({ Desktop.present($0) ?? $0 }) else { return }
        var copy = original.copied()
        for (old, new) in zip(original.elements, copy.elements) { Live.shared.copy(old.id, to: new.id) }
        copy.centerX = min(copy.centerX + 0.03, 0.95)
        copy.centerY = max(copy.centerY - 0.04, 0.05)
        store.change { $0.widgets.append(copy) }
        widgetID = copy.id
    }

    func remove(_ id: UUID) {
        store.change { $0.widgets.removeAll { $0.id == id } }
        guard widgetID == id else { return }
        widgetID = nil
        isEditing = false
    }

    func addElement(_ kind: ElementKind) {
        guard let widget else { return }
        let element = Presets.fresh(kind, in: widget)
        guard kind == .image else {
            store.changeWidget(widget.id) {
                $0.elements.append(element)
                if kind == .weather, $0.click == nil { $0.click = Weather.link }
            }
            elementID = element.id
            return
        }
        Images.choose(many: true) { names in
            self.store.changeWidget(widget.id) { widget in
                var photo = element
                photo.photos = names
                widget.elements.append(photo)
            }
            if self.widgetID == widget.id { self.elementID = element.id }
        }
    }

    func changeElement(_ id: UUID, group: String? = nil, within seconds: TimeInterval = 1, _ body: (inout Element) -> Void) {
        guard let widgetID else { return }
        store.changeWidget(widgetID, group: group, within: seconds) { widget in
            guard let index = widget.elements.firstIndex(where: { $0.id == id }) else { return }
            body(&widget.elements[index])
            widget.keepInside(&widget.elements[index])
        }
    }

    /// Font, colours and shadow of the copied element; what it shows stays.
    func pasteLook() {
        guard let look = copiedLook, let elementID else { return }
        changeElement(elementID) {
            ($0.color, $0.color2, $0.gradient, $0.angle, $0.opacity) = (look.color, look.color2, look.gradient, look.angle, look.opacity)
            ($0.shadow, $0.shadowSize, $0.shadowStrength, $0.border, $0.borderWidth) = (look.shadow, look.shadowSize, look.shadowStrength, look.border, look.borderWidth)
            guard look.kind.usesFont, $0.kind.usesFont else { return }
            ($0.font, $0.fontSize, $0.weight, $0.italic, $0.uppercase) = (look.font, look.fontSize, look.weight, look.italic, look.uppercase)
            ($0.spacing, $0.lineSpacing) = (look.spacing, look.lineSpacing)
        }
    }

    /// Puts the selected element against a side (0 or 1) or in the middle (0.5) of the widget.
    func align(x: Double? = nil, y: Double? = nil) {
        guard let widget, let elementID else { return }
        // As far from the edge as the ready-made widgets.
        func place(_ part: Double, _ size: Double, _ whole: Double) -> Double {
            let room = min(18, max(0, (whole - size) / 2))
            return part == 0.5 ? (whole - size) / 2 : part == 0 ? room : whole - size - room
        }
        changeElement(elementID) {
            if let x { $0.x = place(x, $0.width, widget.width) }
            if let y { $0.y = place(y, $0.height, widget.height) }
        }
    }

    /// The same change for every text in the widget.
    func changeTexts(_ group: String, _ body: (inout Element) -> Void) {
        guard let widgetID else { return }
        store.changeWidget(widgetID, group: group) { widget in
            for index in widget.elements.indices where widget.elements[index].kind.usesFont { body(&widget.elements[index]) }
        }
    }

    /// Smaller or larger for all texts together. Stops when one of them has no room left, so their proportions stay.
    func canScaleTexts(_ factor: Double) -> Bool {
        guard let widget else { return false }
        let reference = widget.reference
        // Of a calendar and a row of days the letters grow along with the part.
        let texts = widget.elements.filter { $0.kind.usesFont && $0.withoutLetters == nil && $0.kind != .calendar && !($0.kind == .weather && $0.weather == .forecast) }
        return !texts.isEmpty && texts.allSatisfy {
            Limits(element: $0, widget: widget, standard: widget.original(of: $0, in: reference)).fontSize.contains($0.fontSize * factor)
        }
    }

    func scaleTexts(_ factor: Double) {
        if canScaleTexts(factor) { changeTexts("allsize") { $0.fontSize *= factor } } else { NSSound.beep() }
    }

    /// One part as it was designed, with your own words and pictures.
    func restoreElement() {
        guard let widget, let element else { return }
        let original = widget.original(of: element, in: widget.reference).keepingContent(of: element)
        changeElement(element.id) { $0 = original }
    }

    func duplicateElement() {
        guard let widgetID, var copy = element else { return }
        let old = copy.id
        copy.id = UUID()
        copy.x += 10
        copy.y += 10
        Live.shared.copy(old, to: copy.id)
        store.changeWidget(widgetID) { $0.keepInside(&copy); $0.elements.append(copy) }
        elementID = copy.id
    }

    func removeElement() {
        guard let widgetID, let elementID else { return }
        store.changeWidget(widgetID) { $0.elements.removeAll { $0.id == elementID } }
        self.elementID = nil
    }

    func moveElement(_ id: UUID, by step: Int) {
        guard let widgetID else { return }
        store.changeWidget(widgetID) { widget in
            guard let index = widget.elements.firstIndex(where: { $0.id == id }), widget.elements.indices.contains(index + step) else { return }
            widget.elements.swapAt(index, index + step)
        }
    }

    /// Keys in the window, when no text is being typed. True when it did something.
    func handle(_ event: NSEvent) -> Bool {
        guard tab == .widgets else { return false }
        guard isEditing else {
            guard [51, 117].contains(event.keyCode), let widgetID else { return false }
            remove(widgetID)
            return true
        }
        guard let id = elementID else {
            guard event.keyCode == 53 else { return false }
            isEditing = false
            return true
        }
        let far = event.modifierFlags.contains(.shift) ? 10.0 : 1.0
        let command = event.modifierFlags.contains(.command)
        func nudge(_ x: Double, _ y: Double) -> Bool {
            changeElement(id, group: "nudge\(id)") { $0.x += x; $0.y += y }
            return true
        }
        switch event.keyCode {
        case 51, 117: removeElement(); return true
        case 53: elementID = nil; return true
        case 123: return nudge(-far, 0)
        case 124: return nudge(far, 0)
        case 125: return nudge(0, far)
        case 126: return nudge(0, -far)
        default:
            guard command, event.charactersIgnoringModifiers == "d" else { return false }
            duplicateElement()
            return true
        }
    }
}

// MARK: - Tools

/// The small bar with buttons next to what is selected in a preview.
struct Tools: View {
    struct Tool {
        let icon: String
        let title: String
        let action: () -> Void
    }

    let frame: CGRect
    let space: CGSize
    let buttons: [Tool]

    var body: some View {
        let width = Double(buttons.count) * 28 + 8, height = 32.0
        // Above it; below when there is no room, and otherwise inside.
        let y = frame.minY - height - 8 > 4 ? frame.minY - height / 2 - 8 : frame.maxY + height + 14 < space.height ? frame.maxY + height / 2 + 14 : frame.minY + height / 2 + 8
        HStack(spacing: 0) {
            ForEach(buttons.indices, id: \.self) { index in
                Button(action: buttons[index].action) {
                    Image(systemName: buttons[index].icon).font(.system(size: 13, weight: .medium)).foregroundColor(buttons[index].icon == "trash" ? Color(hex: "#FF7A70") : .white)
                        .frame(width: 28, height: height).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(buttons[index].title).accessibilityLabel(buttons[index].title)
            }
        }
        .padding(.horizontal, 4).background(Capsule().fill(Color.black.opacity(0.8))).overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        .fixedSize()
        .position(x: min(max(frame.midX, width / 2 + 6), max(width / 2 + 6, space.width - width / 2 - 6)), y: y)
    }
}

// MARK: - Canvas

struct CanvasView: View {
    let widget: Widget
    let theme: Theme
    @ObservedObject var editor: Editor
    @Environment(\.style) private var style
    /// Where the dragged element started, and a name for this drag, so it is undone in one go.
    @Local private var drag: (frame: CGRect, name: String)?
    @Local private var guides: (x: Double?, y: Double?) = (nil, nil)

    var body: some View {
        GeometryReader { space in
            let k = max(0.1, min((space.size.width - 80) / widget.width, (space.size.height - 80) / widget.height, 3))
            ZStack {
                WallpaperPicture(screen: widget.screen, theme: theme).contentShape(Rectangle()).onTapGesture { editor.elementID = nil }
                ZStack(alignment: .topLeading) {
                    WidgetView(widget: widget, theme: theme, k: k, stage: .canvas).allowsHitTesting(false)
                    Rectangle().stroke(Color.white.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 4])).allowsHitTesting(false)
                    ForEach(widget.elements) { element in handle(element, k) }
                    if let x = guides.x { Rectangle().fill(style.accentColor).frame(width: 1, height: widget.height * k).offset(x: x * k) }
                    if let y = guides.y { Rectangle().fill(style.accentColor).frame(width: widget.width * k, height: 1).offset(y: y * k) }
                }
                .frame(width: widget.width * k, height: widget.height * k)
                .coordinateSpace(name: "widget")
                // Always there, only not always visible: adding or removing a view would end a drag.
                let place = editor.element?.frame ?? .zero, left = (space.size.width - widget.width * k) / 2, top = (space.size.height - widget.height * k) / 2, shows = editor.element != nil && drag == nil
                Tools(frame: CGRect(x: left + place.minX * k, y: top + place.minY * k, width: place.width * k, height: place.height * k), space: space.size,
                          buttons: [.init(icon: "plus.square.on.square", title: L("Duplicate")) { editor.duplicateElement() }, .init(icon: "trash", title: L("Remove")) { editor.removeElement() }])
                    .opacity(shows ? 1 : 0).allowsHitTesting(shows)
            }
        }
    }

    private func handle(_ element: Element, _ k: Double) -> some View {
        let selected = element.id == editor.elementID
        return Rectangle()
            .fill(Color.white.opacity(0.001))
            .overlay { if selected { Rectangle().stroke(style.accentColor, lineWidth: 1.5) } }
            .contentShape(Rectangle())
            .onTapGesture { editor.elementID = element.id }
            .gesture(move(element, k))
            // After the others: they only react inside the element, and half of the corner is outside.
            .overlay(alignment: .bottomTrailing) {
                if selected {
                    Circle().fill(Color.white).overlay(Circle().stroke(style.accentColor, lineWidth: 1.5))
                        .frame(width: 12, height: 12).padding(6).contentShape(Rectangle()).offset(x: 12, y: 12)
                        .gesture(resize(element, k))
                }
            }
            .frame(width: element.width * k, height: element.height * k)
            .rotationEffect(.degrees(element.rotation))
            .position(x: (element.x + element.width / 2) * k, y: (element.y + element.height / 2) * k)
            .accessibilityLabel(element.kind.title)
    }

    private func begin(_ element: Element) -> (frame: CGRect, name: String) {
        if let drag { return drag }
        let new = (element.frame, "drag\(UUID())")
        drag = new
        editor.elementID = element.id
        return new
    }

    private func move(_ element: Element, _ k: Double) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("widget"))
            .onChanged { value in
                let start = begin(element)
                let wish = start.frame.offsetBy(dx: value.translation.width / k, dy: value.translation.height / k)
                let others = widget.elements.filter { $0.id != element.id }.map(\.frame)
                let x = Self.snap([wish.minX, wish.midX, wish.maxX], [0, widget.width / 2, widget.width] + others.flatMap { [$0.minX, $0.midX, $0.maxX] }, 5 / k)
                let y = Self.snap([wish.minY, wish.midY, wish.maxY], [0, widget.height / 2, widget.height] + others.flatMap { [$0.minY, $0.midY, $0.maxY] }, 5 / k)
                guides = (x?.line, y?.line)
                // Half points are precise enough and keep the numbers tidy.
                let newX = x.map { wish.minX + $0.shift } ?? (wish.minX * 2).rounded() / 2
                let newY = y.map { wish.minY + $0.shift } ?? (wish.minY * 2).rounded() / 2
                editor.changeElement(element.id, group: start.name, within: .infinity) { $0.x = newX; $0.y = newY }
            }
            .onEnded { _ in end() }
    }

    private func resize(_ element: Element, _ k: Double) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("widget"))
            .onChanged { value in
                let start = begin(element)
                let width = min(max(8, start.frame.width + value.translation.width / k), max(widget.width, start.frame.width)), height = min(max(1, start.frame.height < 8 ? start.frame.height : 8, start.frame.height + value.translation.height / k), max(widget.height, start.frame.height))
                editor.changeElement(element.id, group: start.name, within: .infinity) { $0.width = width.rounded(); $0.height = height.rounded() }
            }
            .onEnded { _ in end() }
    }

    private func end() {
        drag = nil
        guides = (nil, nil)
    }

    static func snap(_ mine: [Double], _ lines: [Double], _ reach: Double) -> (shift: Double, line: Double)? {
        var best: (shift: Double, line: Double)?
        for line in lines {
            for edge in mine where abs(line - edge) <= min(reach, abs(best?.shift ?? .infinity)) { best = (line - edge, line) }
        }
        return best
    }
}
