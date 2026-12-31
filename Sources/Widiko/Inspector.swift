import SwiftUI

enum ElementPage: CaseIterable {
    case content, look, place
    var title: String {
        switch self {
        case .content: return L("Content")
        case .look: return L("Look")
        case .place: return L("Position")
        }
    }
}

enum WidgetPage: CaseIterable {
    case style, text, background, more
    var title: String {
        switch self {
        case .style: return L("Style")
        case .text: return L("Text")
        case .background: return L("Background")
        case .more: return L("More")
        }
    }
}

extension Element {
    /// What it is called in a list, more precise than its kind.
    var label: String {
        switch kind {
        case .text where !text.isEmpty: return text.components(separatedBy: .newlines)[0]
        case .stat: return stat.title
        case .weather: return weather.title
        case .music where song != .all: return song.title
        case .phrase: return phrase.title
        case .agenda where reminders: return L("Reminders")
        default: return kind.title
        }
    }
}

extension Element {
    /// Can have a gradient.
    var canFade: Bool { [.time, .date, .text, .symbol, .shape, .countdown, .phrase].contains(kind) || kind == .weather && !natural && weather != .sunPath || isSongText || song == .waves }
    var usesSecondColour: Bool {
        if isSong { return gradient && canFade || [.progress, .buttons, .volume].contains(song) }
        return gradient && canFade || [.analogClock, .calendar, .stat, .moon, .gradient, .timer, .habit, .todo, .wheel, .palette, .music, .files, .clipboard, .plant, .pet, .game, .folder].contains(kind) || reminders || kind == .button || kind == .weather && [.forecast, .sunPath].contains(weather)
    }
}

/// The right side of the window: settings of the selected element, or of the widget itself.
struct Inspector: View {
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor

    var body: some View {
        if let widget = editor.widget {
            VStack(alignment: .leading, spacing: 14) {
                let several = editor.chosen
                if several.count > 1 {
                    Heading(L("%@ parts chosen", "\(several.count)"))
                    SeveralSettings(parts: several, widget: widget, theme: widget.theme ?? store.document.theme, editor: editor)
                } else if let element = several.first {
                    let design = widget.original(of: element, in: widget.reference)
                    Heading(title: element.label) {
                        if !design.keepingContent(of: element).looksLike(element) { Button(L("Reset")) { editor.restoreElement() }.controlSize(.small).help(L("This part as it was designed")) }
                    }
                    .lineLimit(1)
                    pages($editor.elementPage, ElementPage.allCases, \.title)
                    ElementSettings(element: element, theme: widget.theme ?? store.document.theme, page: editor.elementPage, editor: editor, widget: widget, standard: design).id(element.id)
                } else {
                    Heading(title: L("Whole widget")) {
                        if let original = widget.restored(), !original.looksLike(widget) {
                            Button(L("Reset")) { store.changeWidget(widget.id) { $0 = original } }.controlSize(.small).help(L("Back to the original design"))
                        }
                    }
                    pages($editor.widgetPage, WidgetPage.allCases, \.title)
                    WidgetSettings(widget: widget, theme: widget.theme ?? store.document.theme, page: editor.widgetPage, store: store).id(widget.id)
                }
            }
        }
    }

    /// One page on its own, for `Finder`.
    static func page(_ widget: Widget, _ part: Element?, page: WidgetPage = .style, partPage: ElementPage = .content) -> AnyView {
        let editor = Editor.shared, theme = widget.theme ?? Store.shared.document.theme
        guard let part else { return AnyView(VStack { WidgetSettings(widget: widget, theme: theme, page: page, store: .shared) }) }
        return AnyView(VStack { ElementSettings(element: part, theme: theme, page: partPage, editor: editor, widget: widget, standard: widget.original(of: part, in: widget.reference)) })
    }

    private func pages<Page: Hashable>(_ page: Binding<Page>, _ all: [Page], _ title: @escaping (Page) -> String) -> some View {
        Picker(L("Settings"), selection: page) { ForEach(all, id: \.self) { Text(title($0)).tag($0) } }
            .pickerStyle(.segmented).labelsHidden()
    }
}

private struct WidgetSettings: View {
    let widget: Widget
    let theme: Theme
    let page: WidgetPage
    let store: Store

    private func bind<T>(_ path: WritableKeyPath<Widget, T>) -> Binding<T> {
        Binding(get: { (store.widget(widget.id) ?? widget)[keyPath: path] },
                set: { set(path, $0, group: "\(widget.id)\(path.hashValue)") })
    }

    /// The parts move along with a new size or shape.
    private func set<T>(_ path: WritableKeyPath<Widget, T>, _ value: T, group: String? = nil) {
        store.changeWidget(widget.id, group: group) { widget in
            if path == \Widget.width || path == \Widget.height {
                var new = widget
                new[keyPath: path] = value
                widget = widget.resized(width: new.width, height: new.height)
            } else {
                widget[keyPath: path] = value
                if [\Widget.backdrop.shape, \Widget.backdrop.cornerRadius].contains(path) { widget.fitShape() }
            }
        }
    }

    /// Back to the design, when this setting is different now.
    private func back<T: Equatable>(_ path: WritableKeyPath<Widget, T>) -> (() -> Void)? {
        let standard = (Presets.original(widget) ?? Widget(name: ""))[keyPath: path]
        return Setting.isSame(widget[keyPath: path], standard) ? nil : { set(path, standard) }
    }

    private func why(_ path: PartialKeyPath<Widget>) -> String? { widget.why(path, theme) }

    var body: some View {
        switch page {
        case .style: style
        case .text: texts
        case .background: background
        case .more: more
        }
    }

    @ViewBuilder private var style: some View {
        LookPicker(widget: widget, store: store)
        Panel { Together(why: widget.isLocked ? L("This widget is locked in place.") : nil) { Amount(title: L("Size on desktop"), value: bind(\.scale), range: widget.scaleRange, percent: true, reset: back(\.scale), atMaximum: L("Larger does not fit on this screen."))
            RotationAmount(widget: widget) } }
        SettingsGroup(L("Colours")) {
            SwitchRow(L("Colours of its own"), Binding(get: { widget.theme != nil }, set: { on in store.changeWidget(widget.id) { $0.theme = on ? store.document.theme : nil } }))
            let used = widget.roles(theme)
            if used.isEmpty { Reason(L("Everything in this widget has a fixed colour. Change those at the parts.")) }
            if widget.theme != nil {
                ForEach(Role.allCases, id: \.self) { role in
                    Row(role.title, hint: L("One of the colours of the theme, everything that uses it changes along")) {
                        ColorPicker(role.title, selection: Binding(get: { Color(hex: theme[role]) }, set: { colour in
                            store.changeWidget(widget.id, group: "\(widget.id)\(role)") { $0.theme?[role] = NSColor(colour).hex; $0.theme?.id = Theme.customID }
                        }))
                    }
                    .blocked(used.isEmpty || used.contains(role) ? nil : L("This widget does not use this colour."))
                    .disabled(used.isEmpty)
                }
            }
        }
    }

    @ViewBuilder private var more: some View {
        Panel {
            Row(L("Name")) { TextField(L("Name"), text: bind(\.name)).textFieldStyle(.roundedBorder).frame(maxWidth: 170) }
            Amount(title: L("Opacity of everything"), value: bind(\.opacity), range: 0.2...1, percent: true, reset: back(\.opacity))
            Amount(title: L("Width"), value: bind(\.width), range: widget.widthRange, reset: back(\.width), atMaximum: Self.whole, atMinimum: Self.small)
            Amount(title: L("Height"), value: bind(\.height), range: widget.heightRange, reset: back(\.height), atMaximum: Self.whole, atMinimum: Self.small)
            SwitchRow(L("Behind mountains or people"), bind(\.isBehind), reset: back(\.isBehind)).blocked(why(\.isBehind))
            if widget.isBehind {
                Text(Wallpaper.shared.canHide(on: widget.screen) ? L("The mountains, trees or person on your wallpaper cover a part of the widget.") : L("This wallpaper has no clear landscape or person that stays in its place, so the widget stays in front."))
                    .font(.system(size: 12)).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
            }
            FrontButton(widget: widget)
            LockRow(widget: widget)
        }
        SettingsGroup(L("When you click")) {
            WidgetClick(widget: widget, store: store)
        }
    }

    private static var whole: String { L("Larger spoils the design. Use “Size on desktop” to make everything larger.") }
    private static var small: String { L("Smaller does not fit. Use “Size on desktop” to make everything smaller.") }

    private var texts: some View { TextsTogether(title: L("All text in this widget"), all: widget.elements) }

    @ViewBuilder private var background: some View {
        let cover = widget.cover(theme) ?? (widget.backdrop.shape == .none ? nil : widget.movingCover)
        if let cover { covering(cover) }
        Panel {
            MenuRow(L("Shape"), bind(\.backdrop.shape), BackdropShape.allCases.map { ($0, $0.title) }, reset: back(\.backdrop.shape))
            if widget.backdrop.shape == .none {
                Reason(L("Without a shape there is no background to change."))
            } else {
                Amount(title: widget.backdrop.shape == .cut ? L("Size of the corners") : L("Rounding"), value: bind(\.backdrop.cornerRadius), range: widget.cornerRange, reset: back(\.backdrop.cornerRadius)).blocked(why(\.backdrop.cornerRadius))
                // Everything a photo or moving colours hide, with the reason once.
                Together(why: widget.cover(theme) == nil ? nil : why(\.backdrop.fill)) {
                    let isCovered = widget.cover(theme) != nil
                    TintPicker(title: L("Colour"), tint: bind(\.backdrop.fill), theme: theme, reset: back(\.backdrop.fill)).blocked(isCovered ? nil : why(\.backdrop.fill))
                    SwitchRow(L("Gradient"), Binding(get: { widget.backdrop.gradient }, set: { on in
                        store.changeWidget(widget.id) { $0.backdrop.gradient = on; if on, $0.backdrop.fill == $0.backdrop.fill2 { $0.backdrop.fill2 = $0.backdrop.fill.other } }
                    }), reset: back(\.backdrop.gradient)).blocked(isCovered ? nil : why(\.backdrop.gradient))
                    if widget.backdrop.gradient {
                        TintPicker(title: L("Second colour"), tint: bind(\.backdrop.fill2), theme: theme, reset: back(\.backdrop.fill2)).blocked(isCovered ? nil : why(\.backdrop.fill2))
                        Amount(title: L("Direction"), value: bind(\.backdrop.angle), range: 0...360, reset: back(\.backdrop.angle)).blocked(isCovered ? nil : why(\.backdrop.angle))
                    }
                    Amount(title: L("Opacity"), value: bind(\.backdrop.opacity), range: 0...1, percent: true, reset: back(\.backdrop.opacity)).blocked(isCovered ? nil : why(\.backdrop.opacity))
                    SwitchRow(L("Glass"), bind(\.backdrop.glass), reset: back(\.backdrop.glass)).blocked(isCovered ? nil : why(\.backdrop.glass))
                    Row(widget.backdrop.image.isEmpty ? L("Photo") : L("Photo as background")) {
                        HStack(spacing: 6) {
                            if !widget.backdrop.image.isEmpty { Button(L("Remove")) { store.changeWidget(widget.id) { $0.backdrop.image = "" } } }
                            Button(L("Choose…")) { Images.choose { names in store.changeWidget(widget.id) { $0.backdrop.image = names[0] } } }
                        }
                    }
                    if !widget.backdrop.image.isEmpty {
                        Amount(title: L("Darken"), value: bind(\.backdrop.imageDim), range: 0...0.8, percent: true, reset: back(\.backdrop.imageDim))
                        Amount(title: L("Blur the photo"), value: bind(\.backdrop.imageBlur), range: 0...20, reset: back(\.backdrop.imageBlur))
                    }
                }
                More("backdrop", L("Corners, shadow and edge")) {
                    Row(L("Which corners"), reset: back(\.backdrop.corners)) {
                        HStack(spacing: 4) {
                            ForEach([(0, "arrow.up.left", L("Top left")), (1, "arrow.up.right", L("Top right")), (3, "arrow.down.left", L("Bottom left")), (2, "arrow.down.right", L("Bottom right"))], id: \.0) { index, icon, title in
                                Button { store.changeWidget(widget.id) { $0.backdrop.corners[index].toggle(); $0.fitShape() } } label: {
                                    Image(systemName: icon).font(.system(size: 11, weight: .bold)).frame(width: 24, height: 22)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(widget.backdrop.corners[index] ? 0.4 : 0.06)))
                                }
                                .buttonStyle(.plain).help(title).accessibilityLabel(title).accessibilityAddTraits(widget.backdrop.corners[index] ? .isSelected : [])
                            }
                        }
                    }
                    .blocked(why(\.backdrop.corners))
                    SwitchRow(L("Shadow"), bind(\.backdrop.shadow), reset: back(\.backdrop.shadow))
                    if widget.backdrop.shadow {
                        Amount(title: L("Size of the shadow"), value: bind(\.backdrop.shadowSize), range: widget.shadowRange, reset: back(\.backdrop.shadowSize)).blocked(why(\.backdrop.shadowSize))
                        Amount(title: L("Strength of the shadow"), value: bind(\.backdrop.shadowStrength), range: 0...1, percent: true, reset: back(\.backdrop.shadowStrength))
                        TintPicker(title: L("Colour of the shadow"), tint: bind(\.backdrop.shadowColor), theme: theme, reset: back(\.backdrop.shadowColor)).blocked(why(\.backdrop.shadowColor))
                    }
                    Amount(title: L("Light edge"), value: bind(\.backdrop.edge), range: 0...0.6, percent: true, reset: back(\.backdrop.edge)).blocked(why(\.backdrop.edge))
                    Amount(title: L("Border"), value: bind(\.backdrop.borderWidth), range: widget.borderRange, reset: back(\.backdrop.borderWidth))
                    if widget.backdrop.borderWidth > 0 { TintPicker(title: L("Border colour"), tint: bind(\.backdrop.border), theme: theme, reset: back(\.backdrop.border)) }
                }
            }
        }
    }

    /// The part that is the real background here: what people want to change first.
    private func covering(_ cover: Element) -> some View {
        func bind<T>(_ path: WritableKeyPath<Element, T>) -> Binding<T> {
            Binding(get: { (store.widget(widget.id)?.elements.first { $0.id == cover.id } ?? cover)[keyPath: path] },
                    set: { value in Editor.shared.changeElement(cover.id, group: "\(cover.id)\(path.hashValue)") { $0[keyPath: path] = value } })
        }
        return SettingsGroup(cover.label) {
            if cover.kind == .gradient {
                TintPicker(title: L("First colour"), tint: bind(\.color), theme: theme)
                TintPicker(title: L("Other colour"), tint: bind(\.color2), theme: theme)
                Amount(title: L("Seconds per round"), value: bind(\.duration), range: 5...120).blocked(Limits(element: cover, widget: widget, standard: cover).why(\Element.duration))
                Amount(title: L("Opacity of the colours"), value: bind(\.opacity), range: 0.1...1, percent: true)
            }
            Button { (Editor.shared.elementPage, Editor.shared.elementID) = (.content, cover.id) } label: { Label(cover.kind == .gradient ? L("All settings of this part") : L("Change this part"), systemImage: "slider.horizontal.3") }
        }
    }
}

/// What a button opens.
private struct ClickSettings: View {
    @Binding var click: Click

    var body: some View {
        // The old target means nothing to another action.
        MenuRow(L("Click"), Binding(get: { click.action }, set: { click = Click($0) }), ButtonAction.allCases.filter { $0 != .matching }.map { ($0, $0.title) })
        ClickTarget(click: $click)
    }
}

private struct ElementSettings: View {
    let element: Element
    let theme: Theme
    let page: ElementPage
    let editor: Editor
    let widget: Widget
    /// This part as it was designed.
    let standard: Element
    private var limits: Limits { Limits(element: element, widget: widget, standard: standard) }
    private func why(_ path: PartialKeyPath<Element>) -> String? { limits.why(path) }

    /// Back to the design, when this setting is different now.
    private func back<T: Equatable>(_ path: WritableKeyPath<Element, T>) -> (() -> Void)? {
        let standard = standard[keyPath: path]
        return Setting.isSame(element[keyPath: path], standard) ? nil : { editor.changeElement(element.id) { $0[keyPath: path] = standard } }
    }

    private func sky(_ on: Bool) { Store.shared.changeWidget(widget.id) { $0.setSky(on, element.id) } }

    private func bind<T>(_ path: WritableKeyPath<Element, T>) -> Binding<T> {
        Binding(get: { (editor.element?.id == element.id ? editor.element ?? element : element)[keyPath: path] },
                set: { value in editor.changeElement(element.id, group: "\(element.id)\(path.hashValue)") { $0[keyPath: path] = value } })
    }

    var body: some View {
        switch page {
        case .content:
            Panel {
                content
                if hasWords {
                    More("words", L("Text before and after it")) {
                        Row(L("Text before it")) { TextField(L("Text before it"), text: bind(\.before)).textFieldStyle(.roundedBorder).frame(maxWidth: 140) }
                        Row(L("Text after it")) { TextField(L("Text after it"), text: bind(\.after)).textFieldStyle(.roundedBorder).frame(maxWidth: 140) }
                    }
                }
            }
        case .look: look
        case .place: place
        }
    }

    @ViewBuilder private var look: some View {
        if element.kind.usesFont || element.kind == .analogClock { font }
        SettingsGroup(L("Colour")) {
            if !element.isCover, element.kind != .image || element.photos.isEmpty { TintPicker(title: L("Colour"), tint: bind(\.color), theme: theme, reset: back(\.color)).blocked(why(\.color)) }
            if element.kind.usesFont, widget.isHardToRead(element, theme) { Text(L("Hard to read on this background.")).font(.caption).foregroundColor(.notice) }
            if element.usesSecondColour { TintPicker(title: L("Second colour"), tint: bind(\.color2), theme: theme, reset: back(\.color2)).blocked(why(\.color2)) }
            More("colour", L("More about the colour")) {
                if let third {
                    SwitchRow(third, Binding(get: { element.color3 != nil }, set: { on in editor.changeElement(element.id) { $0.color3 = on ? Tint(.muted) : nil } }), hint: L("Gives this detail a colour of its own")).blocked(why(\.color3))
                    if element.color3 != nil, why(\.color3) == nil {
                        TintPicker(title: L("Colour"), tint: Binding(get: { bind(\.color3).wrappedValue ?? Tint(.muted) }, set: { bind(\.color3).wrappedValue = $0 }), theme: theme, reset: back(\.color3))
                    }
                }
                if element.canFade {
                    SwitchRow(L("Gradient"), Binding(get: { element.gradient }, set: { on in
                        // Twice the same colour would not be a gradient.
                        editor.changeElement(element.id) { $0.gradient = on; if on, $0.color == $0.color2 { $0.color2 = $0.color.other } }
                    }), reset: back(\.gradient)).blocked(why(\.gradient))
                    if element.gradient { Amount(title: L("Direction"), value: bind(\.angle), range: 0...360, reset: back(\.angle)).blocked(why(\.angle)) }
                }
                Amount(title: L("Opacity"), value: bind(\.opacity), range: 0.1...1, percent: true, reset: back(\.opacity))
                SwitchRow(L("Shadow"), bind(\.shadow), reset: back(\.shadow))
                if element.shadow {
                    Amount(title: L("Size of the shadow"), value: bind(\.shadowSize), range: limits.shadow, reset: back(\.shadowSize)).blocked(why(\.shadowSize))
                    Amount(title: L("Strength of the shadow"), value: bind(\.shadowStrength), range: 0...1, percent: true, reset: back(\.shadowStrength))
                    TintPicker(title: L("Colour of the shadow"), tint: bind(\.shadowColor), theme: theme, reset: back(\.shadowColor)).blocked(why(\.shadowColor))
                }
                if element.kind == .image || element.kind == .shape || element.isCover {
                    Amount(title: L("Border"), value: bind(\.borderWidth), range: limits.border, reset: back(\.borderWidth)).blocked(why(\.borderWidth))
                    if element.borderWidth > 0 { TintPicker(title: L("Border colour"), tint: bind(\.border), theme: theme, reset: back(\.border)) }
                }
            }
        }
        SettingsGroup(L("Background of this part")) {
            SwitchRow(L("Its own background"), Binding(get: { element.box != nil }, set: { on in editor.changeElement(element.id) { $0.box = on ? Tint(.accent) : nil } }))
            if element.box != nil {
                TintPicker(title: L("Colour"), tint: Binding(get: { bind(\.box).wrappedValue ?? Tint(.accent) }, set: { bind(\.box).wrappedValue = $0 }), theme: theme, reset: back(\.box))
                Amount(title: L("Opacity"), value: bind(\.boxOpacity), range: 0.05...1, percent: true, reset: back(\.boxOpacity))
                Amount(title: L("Rounding"), value: bind(\.boxRadius), range: limits.boxRadius, reset: back(\.boxRadius))
                Amount(title: L("Space around it"), value: bind(\.boxPadding), range: limits.boxPadding, reset: back(\.boxPadding))
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            Button { editor.copiedLook = element } label: { Label(L("Copy the look"), systemImage: "paintbrush") }
            if let look = editor.copiedLook, look.id != element.id {
                Button { editor.pasteLook() } label: { Label(L("Use the copied look"), systemImage: "paintbrush.fill") }
            }
        }
    }

    @ViewBuilder private var place: some View {
        Panel {
            HStack(spacing: 4) {
                alignment("align.horizontal.left", L("Left"), x: 0)
                alignment("align.horizontal.center", L("Middle"), x: 0.5)
                alignment("align.horizontal.right", L("Right"), x: 1)
                Spacer()
                alignment("align.vertical.top", L("Top"), y: 0)
                alignment("align.vertical.center", L("Halfway"), y: 0.5)
                alignment("align.vertical.bottom", L("Bottom"), y: 1)
            }
            Amount(title: L("From the left"), value: bind(\.x), range: limits.x, reset: back(\.x)).blocked(why(\.x))
            Amount(title: L("From the top"), value: bind(\.y), range: limits.y, reset: back(\.y)).blocked(why(\.y))
            Amount(title: L("Width"), value: bind(\.width), range: limits.width, reset: back(\.width), atMaximum: L("Wider than the widget is not possible."))
            Amount(title: L("Height"), value: bind(\.height), range: limits.height, reset: back(\.height), atMaximum: L("Higher than the widget is not possible."))
            Amount(title: L("Rotation"), value: bind(\.rotation), range: -180...180, reset: back(\.rotation)).blocked(why(\.rotation))
        }
        SettingsGroup(L("When parts overlap")) {
            let buttons = Group {
                Button { editor.moveElement(element.id, by: 1) } label: { Label(L("Bring forward"), systemImage: "square.2.layers.3d.top.filled") }
                    .explained(L("Over the part that covers it now"))
                Button { editor.moveElement(element.id, by: -1) } label: { Label(L("Send backward"), systemImage: "square.2.layers.3d.bottom.filled") }
                    .explained(L("Under the part that lies below it now"))
            }
            ViewThatFits(in: .horizontal) { HStack { buttons }; VStack(alignment: .leading) { buttons } }
        }
        if widget.elements.count > 1 { Reason(L("More parts at once? Hold Shift and click them, or drag a box around them.")) }
    }

    @ViewBuilder private var rounding: some View {
        // Filling the widget: both grey for the same reason.
        let follows = why(\.ellipse)
        Together(why: follows) {
            SwitchRow(L("Round"), bind(\.ellipse), reset: back(\.ellipse))
            Amount(title: L("Rounding"), value: bind(\.cornerRadius), range: limits.corner, reset: back(\.cornerRadius)).blocked(follows == nil ? why(\.cornerRadius) : nil)
        }
    }

    private var hasWords: Bool {
        switch element.kind {
        case .time, .date, .countdown, .phrase: return true
        case .weather: return ![.symbol, .forecast, .sunPath].contains(element.weather)
        case .stat: return element.drawn != .bar
        case .moon: return element.moon == .name
        case .music: return element.isSongText
        default: return false
        }
    }

    /// What the third colour is for.
    private var third: String? {
        switch element.kind {
        case .analogClock: return L("Own colour for the dial")
        case .calendar: return L("Own colour for the weekdays")
        case .agenda where !element.reminders: return L("Own colour for the time")
        case .weather where element.weather == .forecast: return L("Own colour for small text")
        case .stat where [.ring, .bar].contains(element.drawn), .timer, .habit: return L("Own colour for the empty part")
        case .wheel: return L("Own colour for every other slice")
        case .music where [.progress, .volume].contains(element.song): return L("Own colour for the empty part")
        case .music where element.isSong: return nil
        case .music, .clipboard, .game: return L("Own colour for small text")
        case .plant: return L("Own colour for the pot")
        default: return nil
        }
    }

    private func count(_ title: String, _ path: WritableKeyPath<Element, Int>, _ range: ClosedRange<Double>, atMaximum: String = "") -> some View {
        Amount(title: title, value: Binding(get: { Double(bind(path).wrappedValue) }, set: { bind(path).wrappedValue = Int($0.rounded()) }), range: range, reset: back(path), atMaximum: atMaximum)
    }

    private func alignment(_ icon: String, _ title: String, x: Double? = nil, y: Double? = nil) -> some View {
        Button { editor.align(x: x, y: y) } label: { Image(systemName: icon).frame(width: 14) }.controlSize(.small).help(title).accessibilityLabel(title)
    }

    @ViewBuilder private var content: some View {
        switch element.kind {
        case .time:
            MenuRow(L("Shows"), bind(\.part), TimePart.allCases.map { ($0, $0.title) }, reset: back(\.part))
            MenuRow(L("Notation"), bind(\.hours), HourStyle.allCases.map { ($0, $0.title) }, reset: back(\.hours)).blocked(why(\.hours))
            SwitchRow(L("Seconds"), bind(\.seconds), reset: back(\.seconds)).blocked(why(\.seconds))
            zone
        case .analogClock:
            MenuRow(L("Dial"), bind(\.face), ClockFace.allCases.map { ($0, $0.title) }, reset: back(\.face))
            SwitchRow(L("Seconds"), bind(\.seconds), reset: back(\.seconds))
            Amount(title: L("Thickness of the hands"), value: bind(\.handWidth), range: limits.hands, percent: true, reset: back(\.handWidth))
            zone
        case .date:
            MenuRow(L("Notation"), Binding(get: { element.dateFormat }, set: { new in
                editor.changeElement(element.id) { $0.dateFormat = new; if new == "custom", $0.pattern.isEmpty { $0.pattern = "EEE d MMM yyyy" } }
            }), Formats.dates.map { ($0, Self.example($0)) } + [("custom", L("Your own notation"))], reset: back(\.dateFormat))
            if element.dateFormat == "custom" {
                TextField(L("Your own notation"), text: bind(\.pattern)).textFieldStyle(.roundedBorder)
                Text(L("EEEE = weekday, d = day, MMMM = month, yyyy = year, w = week, HH:mm = time. Put your own words between ' and '.")).font(.caption).foregroundColor(.quiet)
            }
            zone
        case .calendar:
            SwitchRow(L("Name of the month"), bind(\.showsTitle), reset: back(\.showsTitle))
            SwitchRow(L("Softer weekend"), bind(\.fadesWeekend), reset: back(\.fadesWeekend))
            MenuRow(L("Today"), bind(\.todayMark), TodayMark.allCases.map { ($0, $0.title) }, reset: back(\.todayMark))
            More("calendar", L("Weekdays and week numbers")) {
                SwitchRow(L("Letters of the weekdays"), bind(\.showsWeekdays), reset: back(\.showsWeekdays))
                SwitchRow(L("Week numbers"), bind(\.showsWeekNumbers), reset: back(\.showsWeekNumbers))
                MenuRow(L("Week starts on"), bind(\.weekStart), WeekStart.allCases.map { ($0, $0.title) }, reset: back(\.weekStart))
            }
        case .stat:
            MenuRow(L("Shows"), bind(\.stat), StatKind.allCases.map { ($0, $0.title) }, reset: back(\.stat))
            let small = limits.tooLargeStyles.filter { !element.stat.closed.contains($0) }
            MenuRow(L("Style"), Binding(get: { element.drawn }, set: { bind(\.statStyle).wrappedValue = $0 }), StatStyle.allCases.map { ($0, $0.title) }, reset: back(\.statStyle), closed: element.stat == .uptime ? [] : element.stat.closed + small,
                    why: !small.isEmpty ? L("For a ring this part has to be larger.") : element.stat.isTextOnly ? L("A speed has no maximum, so it cannot be a ring or a bar.") : L("Time always goes on at the same pace, so there is no graph.")).blocked(why(\.statStyle))
            if element.drawn == .graph {
                Amount(title: L("Thickness"), value: bind(\.lineWidth), range: 1...8, reset: back(\.lineWidth))
                SwitchRow(L("Show the number"), bind(\.showsValue), reset: back(\.showsValue))
                Amount(title: L("Colour below the line"), value: bind(\.trackOpacity), range: 0...0.6, percent: true, reset: back(\.trackOpacity))
            } else if element.drawn != .text {
                if element.statStyle == .ring { Amount(title: L("Thickness"), value: bind(\.lineWidth), range: limits.lineWidth, reset: back(\.lineWidth), atMaximum: L("Thicker? Make this part larger first.")) }
                More("stat", L("More about the meter")) {
                    if element.statStyle == .ring {
                        SwitchRow(L("Open at the bottom"), bind(\.openRing), reset: back(\.openRing))
                        SwitchRow(L("Show the number"), bind(\.showsValue), reset: back(\.showsValue))
                    } else {
                        Amount(title: L("Number of blocks"), value: Binding(get: { Double(element.segments) }, set: { new in editor.changeElement(element.id, group: "segments\(element.id)") { $0.segments = Int(new.rounded()) } }), range: limits.segments, reset: back(\.segments), atMaximum: limits.segments.upperBound < 60 ? L("More blocks? Make this part wider first.") : "")
                    }
                    SwitchRow(L("Round ends"), bind(\.roundEnds), reset: back(\.roundEnds))
                    Amount(title: L("Empty part"), value: bind(\.trackOpacity), range: 0...0.6, percent: true, reset: back(\.trackOpacity))
                }
            }
        case .weather:
            MenuRow(L("Shows"), bind(\.weather), WeatherPart.allCases.map { ($0, $0.title) }, reset: back(\.weather), closed: limits.tooLargeWeather, why: L("For a row of days this part has to be larger."))
            if element.weather == .sunPath { SwitchRow(L("Colours of the sky"), Binding(get: { bind(\.natural).wrappedValue }, set: { sky($0) }), reset: element.natural == standard.natural ? nil : { sky(standard.natural) }) }
            if [.symbol, .forecast].contains(element.weather) { SwitchRow(L("Natural colours"), bind(\.natural), reset: back(\.natural)) }
            if element.weather == .forecast {
                count(L("Number of days"), \.dayCount, limits.days, atMaximum: limits.days.upperBound < 7 ? L("More days? Make this part wider first.") : "")
                SwitchRow(L("Lowest temperature"), bind(\.showsLow), reset: back(\.showsLow))
                SwitchRow(L("Chance of rain"), bind(\.showsRain), reset: back(\.showsRain))
            }
            PlacePicker()
        case .agenda:
            MenuRow(L("Shows"), bind(\.reminders), [(false, L("Appointments")), (true, L("Reminders"))], reset: back(\.reminders))
            SwitchRow(L("Day and time"), bind(\.showsWhen), reset: back(\.showsWhen)).blocked(why(\.showsWhen))
            Amount(title: L("Space between the lines"), value: bind(\.rowSpace), range: limits.rowSpace, percent: true, reset: back(\.rowSpace))
            if element.reminders { SwitchRow(L("Line to add a new one"), bind(\.canAdd), reset: back(\.canAdd)) }
            if element.reminders { Text(L("Click a reminder on your desktop to tick it off. Another click right after takes it back.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true) }
            Watch(Agenda.shared) { agenda in
                let sources = agenda.sources.filter { $0.isReminders == element.reminders }
                if sources.count > 1 {
                    Text(element.reminders ? L("From these lists") : L("From these calendars")).font(.system(size: 12, weight: .semibold)).foregroundColor(.quiet)
                    ForEach(sources) { source in
                        SwitchRow(source.title, Binding(get: { !element.hiddenCalendars.contains(source.id) }, set: { on in
                            editor.changeElement(element.id) { $0.hiddenCalendars = $0.hiddenCalendars.filter { $0 != source.id } + (on ? [] : [source.id]) }
                        }), hint: L("Off leaves out everything from this list"))
                    }
                }
                if element.reminders, element.canAdd {
                    let lists = agenda.sources.filter { $0.isReminders && $0.canWrite }
                    if lists.count > 1 { MenuRow(L("New ones go to"), bind(\.newList), [("", L("The usual list of your Mac"))] + lists.map { ($0.id, $0.title) }, reset: back(\.newList)) }
                }
                if agenda.refused.contains(element.reminders ? .reminder : .event) {
                    Text(L("macOS does not let Widiko read these yet.")).foregroundColor(.quiet)
                    Button(L("Open System Settings")) { Agenda.openPrivacy(element.reminders) }
                }
            }
        case .countdown:
            Row(L("Date")) { DatePicker(L("Date"), selection: bind(\.moment), displayedComponents: element.countStyle == .full ? [.date, .hourAndMinute] : .date).fixedSize() }
            SwitchRow(L("Every year"), bind(\.yearly), reset: back(\.yearly))
            MenuRow(L("Notation"), bind(\.countStyle), CountStyle.allCases.map { ($0, $0.title) }, reset: back(\.countStyle))
        case .moon:
            MenuRow(L("Shows"), bind(\.moon), MoonPart.allCases.map { ($0, $0.title) }, reset: back(\.moon))
            SwitchRow(L("Count down to the next phase"), bind(\.showsNext), reset: back(\.showsNext)).blocked(why(\.showsNext))
        case .phrase:
            MenuRow(L("Shows"), bind(\.phrase), PhraseKind.allCases.map { ($0, $0.title) }, reset: back(\.phrase))
            if element.phrase == .own {
                Text(L("One text per line. Every day shows the next one.")).foregroundColor(.quiet)
                TextField(L("Your own texts"), text: bind(\.text), axis: .vertical).lineLimit(3...12).textFieldStyle(.roundedBorder)
            }
        case .text:
            TextField(L("Text"), text: bind(\.text), axis: .vertical).lineLimit(1...6).textFieldStyle(.roundedBorder)
        case .image:
            PhotoList(element: element, widget: widget, editor: editor)
            AlbumSettings(element: element, widget: widget, standard: standard)
            SwitchRow(L("Show the whole image"), bind(\.fitsImage), reset: back(\.fitsImage)).blocked(why(\.fitsImage))
            More("image", L("Adjust the photo")) {
                Together(why: why(\.saturation)) {
                Amount(title: L("Colour strength"), value: bind(\.saturation), range: 0...2, percent: true, reset: back(\.saturation))
                Amount(title: L("Brightness"), value: bind(\.brightness), range: -0.4...0.4, percent: true, reset: back(\.brightness))
                Amount(title: L("Blur"), value: bind(\.blur), range: limits.blur, reset: back(\.blur))
                }
            }
            rounding
        case .symbol:
            symbols
        case .shape:
            rounding
        case .gradient:
            Amount(title: L("Seconds per round"), value: bind(\.duration), range: 5...120, reset: back(\.duration)).blocked(why(\.duration))
            rounding
        case .button:
            button
        case .note:
            Text(L("Click the note on your desktop to write.")).foregroundColor(.quiet)
        case .timer:
            Amount(title: L("Minutes of focus"), value: bind(\.minutes), range: 1...180, reset: back(\.minutes))
            Amount(title: L("Minutes of break"), value: bind(\.breakMinutes), range: 1...60, reset: back(\.breakMinutes))
            More("timer", L("Sound and words")) {
                Row(L("Sound"), reset: back(\.sound)) {
                    Picker(L("Sound"), selection: Binding(get: { element.sound }, set: { new in
                        editor.changeElement(element.id) { $0.sound = new }
                        NSSound(named: new)?.play()
                    })) {
                        Text(L("None")).tag("")
                        ForEach(["Glass", "Ping", "Hero", "Purr", "Submarine", "Tink", "Blow", "Pop"], id: \.self) { Text($0).tag($0) }
                    }
                    .fixedSize()
                }
                SwitchRow(L("Go on by itself"), bind(\.goesOn), reset: back(\.goesOn))
                SwitchRow(L("Show the word"), bind(\.showsTitle), reset: back(\.showsTitle))
                if element.showsTitle {
                    Row(L("While working")) { TextField(L("While working"), text: bind(\.focusName), prompt: Text(L("Focus"))).textFieldStyle(.roundedBorder).frame(maxWidth: 130) }
                    Row(L("During a break")) { TextField(L("During a break"), text: bind(\.breakName), prompt: Text(L("Break"))).textFieldStyle(.roundedBorder).frame(maxWidth: 130) }
                }
                SwitchRow(L("Show the symbol"), bind(\.showsIcon), reset: back(\.showsIcon))
                Amount(title: L("Thickness"), value: bind(\.lineWidth), range: limits.lineWidth, reset: back(\.lineWidth), atMaximum: L("Thicker? Make this part larger first."))
                SwitchRow(L("Round ends"), bind(\.roundEnds), reset: back(\.roundEnds))
                Amount(title: L("Empty part"), value: bind(\.trackOpacity), range: 0...0.6, percent: true, reset: back(\.trackOpacity))
            }
        case .music: music
        case .files: files
        case .clipboard: clipboard
        case .plant:
            Text(L("Grows with every day you tick a habit in one of your widgets. After three weeks it has a flower.")).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        case .pet:
            MenuRow(L("Animal"), bind(\.pet), PetKind.allCases.map { ($0, $0.title) }, reset: back(\.pet))
            Text(L("Click it on your desktop to stroke it. It sleeps from ten in the evening until seven.")).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        case .folder:
            MenuRow(L("Shows"), bind(\.folderLook), FolderLook.allCases.map { ($0, $0.title) }, reset: back(\.folderLook))
            if element.folderLook == .symbol { symbols }
        case .game:
            SwitchRow(L("Score"), bind(\.showsTitle), reset: back(\.showsTitle))
        case .habit:
            Row(L("Name"), hint: L("What you see above the days")) { TextField(L("Name"), text: bind(\.text)).textFieldStyle(.roundedBorder).frame(maxWidth: 170) }
            ticks
            Text(L("Every day starts empty again. A new day begins at four in the morning, so a late evening still counts.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
            SwitchRow(L("Last seven days"), bind(\.showsDays), reset: back(\.showsDays))
            SwitchRow(L("Days in a row"), bind(\.showsStreak), reset: back(\.showsStreak))
        case .todo:
            Text(L("Type below the list on your desktop and press Enter. Click a task to tick it off. With the right mouse button you change, move or remove it.")).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
            MenuRow(L("Finished"), bind(\.doneStyle), DoneStyle.allCases.map { ($0, $0.title) }, reset: back(\.doneStyle))
            Watch(Live.shared) { live in
                Button(L("Remove finished tasks")) { live.removeDone(element.id) }.disabled(!live.tasks(element.id).contains(where: \.isDone))
            }
            SwitchRow(L("Line to add a new one"), bind(\.canAdd), reset: back(\.canAdd))
            ticks
            Amount(title: L("Space between the lines"), value: bind(\.rowSpace), range: limits.rowSpace, percent: true, reset: back(\.rowSpace))
        case .wheel:
            Text(L("One choice per line")).foregroundColor(.quiet)
            TextField(L("Choices"), text: bind(\.text), axis: .vertical).lineLimit(3...12).textFieldStyle(.roundedBorder)
        case .palette:
            MenuRow(L("Copy as"), bind(\.code), CodeStyle.allCases.map { ($0, $0.title) }, reset: back(\.code))
            Together(why: why(\.swatchSize)) {
                Amount(title: L("Size of the colours"), value: bind(\.swatchSize), range: limits.swatch, percent: true, reset: back(\.swatchSize))
                SwitchRow(L("Round"), bind(\.ellipse), reset: back(\.ellipse))
            }
        }
    }

    private var ticks: some View {
        Row(L("Tick"), reset: back(\.tick)) {
            Picker(L("Tick"), selection: bind(\.tick)) {
                ForEach(["checkmark.circle.fill", "checkmark.square.fill", "star.fill", "heart.fill", "drop.fill", "flame.fill", "leaf.fill", "moon.fill"], id: \.self) { Image(systemName: $0).tag($0) }
            }
            .fixedSize()
        }
    }

    /// The song part that says how the whole widget looks.
    private var leader: Element { widget.elements.first { $0.kind == .music && ($0.coverFills || $0.coverColours != .off || $0.coverGlow > 0) } ?? element }

    /// What counts for the whole widget is the same in all its music parts.
    private func together<T>(_ path: WritableKeyPath<Element, T>) -> Binding<T> {
        Binding(get: { leader[keyPath: path] }, set: { value in
            editor.changeParts(Set(widget.elements.filter { $0.kind == .music }.map(\.id)), group: "music\(path.hashValue)") { $0[keyPath: path] = value }
        })
    }

    private func allBack<T: Equatable>(_ path: WritableKeyPath<Element, T>) -> (() -> Void)? {
        let standard = standard[keyPath: path]
        return Setting.isSame(leader[keyPath: path], standard) ? nil : { together(path).wrappedValue = standard }
    }

    @ViewBuilder private var behind: some View {
        if leader.coverFills {
            Amount(title: L("Darken"), value: together(\.coverShade), range: 0...0.8, percent: true, reset: allBack(\.coverShade))
            Amount(title: L("Blur the cover"), value: together(\.blur), range: 0...30, reset: allBack(\.blur))
        }
        MenuRow(L("Colours from the cover"), together(\.coverColours), CoverColours.allCases.map { ($0, $0.title) }, reset: allBack(\.coverColours))
        if leader.coverFills || leader.coverColours != .off {
            Text(L("While nothing plays, the widget keeps its own background. Here you see an example then.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var songPart: some View {
        switch element.song {
        case .cover:
            MenuRow(L("Look"), bind(\.coverLook), CoverLook.allCases.map { ($0, $0.title) }, reset: back(\.coverLook))
            if element.coverLook == .record { SwitchRow(L("Turns while it plays"), bind(\.spins), reset: back(\.spins)) } else { rounding }
        case .progress:
            SwitchRow(L("Show the times"), bind(\.showsValue), reset: back(\.showsValue))
            line
            if element.player != .spotify { Text(L("Apple Music only tells this after you have allowed the buttons.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true) }
        case .volume:
            line
            Text(L("This is the volume of the player, not of your Mac. It works after you have allowed the buttons.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        case .buttons:
            MenuRow(L("Which"), bind(\.buttonSet), ButtonSet.allCases.map { ($0, $0.title) }, reset: back(\.buttonSet))
            MenuRow(L("Look"), bind(\.buttonLook), ButtonLook.allCases.map { ($0, $0.title) }, reset: back(\.buttonLook))
            if element.buttonSet != .play {
                SwitchRow(L("Arrows with a line"), bind(\.endIcons), reset: back(\.endIcons))
                Amount(title: L("Space in between"), value: bind(\.rowSpace), range: 0.5...3, percent: true, reset: back(\.rowSpace))
            }
            Text(L("Make this part larger and the buttons grow along. At the first click, macOS asks whether Widiko may use the player.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        case .share:
            MenuRow(L("Look"), bind(\.buttonLook), ButtonLook.allCases.map { ($0, $0.title) }, reset: back(\.buttonLook))
            Text(L("Opens the share menu of your Mac. From Spotify it shares a link, from Apple Music the title and the artist.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        case .waves:
            MenuRow(L("Look"), bind(\.waveLook), WaveLook.allCases.map { ($0, $0.title) }, reset: back(\.waveLook))
            count(L("Number of bars"), \.waveCount, 5...60)
            SwitchRow(L("Round ends"), bind(\.roundEnds), reset: back(\.roundEnds))
            Text(L("Moves while a song plays. It is only for the look: Widiko never listens along.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        default: EmptyView()
        }
    }

    @ViewBuilder private var line: some View {
        Amount(title: L("Thickness"), value: bind(\.lineWidth), range: limits.lineWidth, reset: back(\.lineWidth))
        SwitchRow(L("Dot on the line"), bind(\.showsKnob), reset: back(\.showsKnob))
        SwitchRow(L("Round ends"), bind(\.roundEnds), reset: back(\.roundEnds)).blocked(why(\.roundEnds))
        Amount(title: L("Empty part"), value: bind(\.trackOpacity), range: 0...0.6, percent: true, reset: back(\.trackOpacity))
    }

    @ViewBuilder private var music: some View {
        MenuRow(L("Shows"), bind(\.song), SongPart.allCases.map { ($0, $0.title) }, reset: back(\.song), closed: limits.tooLargeSongs, why: L("For everything together this part has to be larger."))
        if element.song == .all { wholeMusic } else {
            songPart
            Divider()
            Text(L("For the whole widget")).font(.system(size: 12, weight: .semibold)).foregroundColor(.quiet)
            MenuRow(L("Player"), together(\.player), MusicPlayer.allCases.map { ($0, $0.title) }, reset: allBack(\.player))
            SwitchRow(L("Cover over the whole widget"), together(\.coverFills), reset: allBack(\.coverFills))
            Amount(title: L("Light around the widget"), value: together(\.coverGlow), range: 0...1, percent: true, reset: allBack(\.coverGlow))
            behind
            if !Music.shared.refused.isEmpty { Button(L("Open System Settings")) { Music.openPrivacy() } }
        }
    }

    @ViewBuilder private var wholeMusic: some View {
        Button { editor.splitMusic(element) } label: { Label(L("Split into loose parts"), systemImage: "square.on.square.dashed") }
        Text(L("Then you give the cover, title, artist and buttons each their own size, colour and place.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        MenuRow(L("Player"), bind(\.player), MusicPlayer.allCases.map { ($0, $0.title) }, reset: back(\.player))
        Text(L("SoundCloud, Deezer and others do not tell a Mac what they play, so Widiko cannot show their songs. It can open them with one click.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        Button { editor.add(Presets.widget("Music on the web")); editor.isEditing = false } label: { Label(L("Add buttons for those"), systemImage: "plus") }
        MenuRow(L("Cover"), bind(\.coverPlace), CoverPlace.allCases.map { ($0, $0.title) }, reset: back(\.coverPlace))
        behind
        Amount(title: L("Rounding"), value: bind(\.cornerRadius), range: 0...40, reset: back(\.cornerRadius)).blocked(why(\.cornerRadius))
        SwitchRow(L("Artist"), bind(\.showsTitle), reset: back(\.showsTitle))
        Text(L("At the first click on a button, macOS asks whether Widiko may use the player; Apple Music needs that for the cover too. The cover of Spotify comes from the internet, from Spotify itself; without the cover nothing is loaded.")).font(.caption).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        if element.coverPlace != .none, element.player != .music { OfflineNotice(.other(en: "The cover of Spotify comes back as soon as you are online again.", nl: "De hoes van Spotify komt terug zodra je weer online bent."), dutch: L("language code") == "nl") }
        if !Music.shared.refused.isEmpty { Button(L("Open System Settings")) { Music.openPrivacy() } }
    }

    @ViewBuilder private var files: some View {
        Text(L("Drop files or folders on the widget on your desktop. They stay in their own folder.")).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        Amount(title: L("Size of the icons"), value: bind(\.iconSize), range: limits.fileIcon, percent: true, reset: back(\.iconSize)).blocked(why(\.iconSize))
        SwitchRow(L("Names"), bind(\.showsTitle), reset: back(\.showsTitle)).blocked(why(\.showsTitle))
    }

    @ViewBuilder private var clipboard: some View {
        Text(L("Click a text to copy it again. The list is only kept in memory, and is empty after a restart. Passwords from password apps are left out.")).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        Amount(title: L("Space between the lines"), value: bind(\.rowSpace), range: limits.rowSpace, percent: true, reset: back(\.rowSpace))
    }

    @ViewBuilder private var button: some View {
        ClickSettings(click: Binding(get: { element.click }, set: { new in
            editor.changeElement(element.id, group: "click\(element.id)") {
                if new.action != $0.action { $0.symbol = new.action == .website ? "globe" : new.action == .shortcut ? "bolt.fill" : $0.symbol }
                // A name that was not changed by hand goes along.
                if [.app, .file].contains(new.action), !new.target.isEmpty, !$0.text.isEmpty, $0.text == Element.name(ofTarget: $0.target) || $0.target.isEmpty { $0.text = Element.name(ofTarget: new.target) }
                ($0.action, $0.target) = (new.action, new.target)
            }
        }))
        if [.app, .file].contains(element.action) { SwitchRow(L("Show its own icon"), bind(\.usesFileIcon), reset: back(\.usesFileIcon)) }
        Row(L("Text")) { TextField(L("Text"), text: bind(\.text)).textFieldStyle(.roundedBorder).frame(maxWidth: 170) }
        Amount(title: L("Size of the icon"), value: bind(\.iconSize), range: limits.icon, percent: true, reset: back(\.iconSize))
        SwitchRow(L("Text next to the icon"), bind(\.labelBeside), reset: back(\.labelBeside)).blocked(why(\.labelBeside))
        if !element.showsOwnIcon { symbols }
    }

    private var symbols: some View {
        VStack(alignment: .leading, spacing: 10) {
            symbolGrid
            More("symbol", L("Another symbol")) {
                TextField(L("Name of another symbol"), text: Binding(get: { element.symbol }, set: { new in
                    // Only names that exist, otherwise there is nothing to see.
                    if NSImage(systemSymbolName: new, accessibilityDescription: nil) != nil { editor.changeElement(element.id) { $0.symbol = new } }
                })).textFieldStyle(.roundedBorder)
                Text(L("Every name from Apple's free app SF Symbols works.")).font(.caption).foregroundColor(.quiet)
            }
        }
    }

    private var symbolGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
            ForEach(Self.symbols, id: \.self) { name in
                Button { editor.changeElement(element.id) { $0.symbol = name } } label: {
                    Image(systemName: name).frame(width: 26, height: 26)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(name == element.symbol ? 0.35 : 0)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var font: some View {
        SettingsGroup(L("Font")) {
            // Without letters everything is grey, and the reason is told once.
            let none = element.withoutLetters, only: (PartialKeyPath<Element>) -> String? = { none == nil ? why($0) : nil }
            Together(why: none) {
                Row(L("Font"), reset: back(\.font)) {
                    Picker(L("Font"), selection: bind(\.font)) {
                        ForEach(Fonts.designs, id: \.self) { Text(Fonts.title($0)).tag($0) }
                        Divider()
                        ForEach(Fonts.families, id: \.self) { Text($0).tag($0) }
                        // Chosen on another Mac: keep showing its name.
                        if !Fonts.designs.contains(element.font), !Fonts.families.contains(element.font) { Text(element.font).tag(element.font) }
                    }
                    .frame(maxWidth: 170)
                }
                Amount(title: L("Size"), value: bind(\.fontSize), range: limits.fontSize, reset: back(\.fontSize), atMaximum: L("Want it larger? Make this part larger first.")).blocked(only(\.fontSize))
                Amount(title: L("Letter thickness"), value: Binding(get: { Double(bind(\.weight).wrappedValue) }, set: { bind(\.weight).wrappedValue = Int($0.rounded()) }),
                       range: limits.weight, reset: back(\.weight), atMinimum: limits.weight.lowerBound > 0 ? L("Thinner cannot be read at this size.") : "").blocked(only(\.weight))
                if ![.calendar, .agenda, .button, .timer, .habit, .todo, .wheel, .palette, .music, .files, .clipboard, .game, .analogClock].contains(element.kind) || element.isSongText, element.kind != .stat || element.drawn == .text {
                    Row(L("Alignment"), reset: back(\.align)) {
                        Picker(L("Alignment"), selection: bind(\.align)) { ForEach(Side.allCases, id: \.self) { Image(systemName: $0.icon).tag($0) } }
                            .pickerStyle(.segmented).fixedSize()
                    }
                    .blocked(only(\.align))
                }
                More("font", L("More about the letters")) {
                    SwitchRow(L("Italic"), bind(\.italic), reset: back(\.italic))
                    if ![.stat, .agenda, .note, .timer, .todo, .wheel, .palette, .music, .files, .clipboard, .game, .analogClock].contains(element.kind) || element.isSongText { SwitchRow(L("Capitals"), bind(\.uppercase), reset: back(\.uppercase)).blocked(only(\.uppercase)) }
                    if [.time, .date, .text, .countdown, .phrase].contains(element.kind) || element.isSongText { Amount(title: L("Letter spacing"), value: bind(\.spacing), range: limits.spacing, reset: back(\.spacing)).blocked(only(\.spacing)) }
                    if [.text, .phrase].contains(element.kind) { Amount(title: L("Line spacing"), value: bind(\.lineSpacing), range: limits.lineSpacing, reset: back(\.lineSpacing)).blocked(only(\.lineSpacing)) }
                }
            }
        }
    }

    private var zone: some View {
        Row(L("Time zone"), reset: back(\.timeZone)) {
            Picker(L("Time zone"), selection: bind(\.timeZone)) {
                Text(L("Of my Mac")).tag("")
                Divider()
                ForEach(Self.zones, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) }
            }
            .frame(maxWidth: 170)
        }
    }

    private static let zones = TimeZone.knownTimeZoneIdentifiers
    private static func example(_ format: String) -> String {
        var element = Element(.date)
        element.dateFormat = format
        return Formats.date(Date(), element)
    }

    private static let symbols = [
        "star.fill", "heart.fill", "bolt.fill", "flame.fill", "leaf.fill", "drop.fill", "snowflake",
        "sun.max.fill", "moon.fill", "moon.stars.fill", "cloud.fill", "cloud.rain.fill", "wind", "sparkles",
        "clock.fill", "alarm.fill", "calendar", "bell.fill", "hourglass", "stopwatch.fill", "timer",
        "cpu", "memorychip", "internaldrive.fill", "battery.100", "wifi", "network", "desktopcomputer",
        "house.fill", "briefcase.fill", "book.fill", "graduationcap.fill", "cup.and.saucer.fill", "cart.fill", "gift.fill",
        "music.note", "headphones", "gamecontroller.fill", "camera.fill", "photo.fill", "film.fill", "paintbrush.fill",
        "folder.fill", "doc.fill", "arrow.down.circle.fill", "envelope.fill", "message.fill", "link", "play.fill",
        "airplane", "car.fill", "bicycle", "figure.walk", "map.fill", "globe", "flag.fill"
    ]
}


/// The place of the weather, for all widgets.
struct PlacePicker: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var weather = Weather.shared
    @ObservedObject private var online = NuvikoOnline.shared
    @Local private var query = ""
    @Local private var found: [Place] = []
    @Local private var nothing = false
    @Local private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Row(L("City")) { Text(settings.values.place?.name ?? L("Of your time zone")).foregroundColor(.quiet) }
            HStack {
                TextField(L("Search a city"), text: $query).textFieldStyle(.roundedBorder).onSubmit(search)
                Button(L("Search"), action: search).disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(found, id: \.self) { place in
                Button {
                    settings.values.place = place
                    Weather.shared.refresh()
                    (query, found) = ("", [])
                } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(place.name)
                        Text(place.detail ?? "").font(.caption).foregroundColor(.quiet)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if nothing { Text(L("Nothing found")).foregroundColor(.quiet) }
            if failed, online.isOnline { Text(L("Searching did not work. Try again in a moment.")).foregroundColor(.quiet) }
            OfflineNotice(.weather, dutch: L("language code") == "nl")
            if let problem = weather.problem, online.isOnline { Text(problem).font(.caption).foregroundColor(.notice) }
            // The licences ask for these links.
            HStack(spacing: 10) {
                Link(L("Weather data by Open-Meteo.com"), destination: Weather.site)
                Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                Link(L("Places: GeoNames"), destination: URL(string: "https://www.geonames.org/")!)
            }
            .buttonStyle(.link).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func search() {
        let name = query.trimmingCharacters(in: .whitespaces)
        // The notice below says why.
        guard !name.isEmpty, online.isOnline else { return }
        Task { @MainActor in
            let answer = try? await Weather.search(name)
            // Another city was typed meanwhile.
            guard name == query.trimmingCharacters(in: .whitespaces) else { return }
            (found, nothing, failed) = (answer ?? [], answer?.isEmpty == true, answer == nil)
        }
    }
}

enum Setting {
    /// Numbers that went through a slider or another size can differ a little.
    static func isSame<T: Equatable>(_ a: T, _ b: T) -> Bool {
        if let a = a as? Double, let b = b as? Double { return abs(a - b) < 0.06 && (abs(a - b) < 0.006 || abs(b) > 2) }
        return a == b
    }
}
