import ServiceManagement
import SwiftUI

enum Tab: String, CaseIterable {
    case widgets, gallery, letters, look, settings

    var title: String {
        switch self {
        case .widgets: return L("Desktop")
        case .gallery: return L("Add widgets")
        case .letters: return L("Typography")
        case .look: return L("App style")
        case .settings: return L("Settings")
        }
    }
}

/// The window: a sidebar with the pages, the page with its title, and a row with the actions that always apply.
struct MainView: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var editor = Editor.shared
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var wallpaper = Wallpaper.shared
    @ObservedObject private var neighbour = Neighbour.shared
    @ObservedObject private var updates = Updates.shared
    @ObservedObject private var tour = Tour.shared
    @ObservedObject private var login = LoginState.shared
    @ObservedObject private var finder = Finder.shared
    @ObservedObject private var planner = Planner.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let style = Style(settings.values, dark: colorScheme == .dark, mood: wallpaper.mood)
        HStack(spacing: 0) {
            Sidebar(editor: editor).frame(width: Sidebar.width)
            VStack(spacing: 0) {
            header.frame(height: 52).zIndex(1)
            Group {
                switch editor.tab {
                case .widgets:
                    if let front = editor.front { FrontPage(painting: front) } else if editor.isEditing, let widget = editor.widget { EditPage(widget: widget, store: store, editor: editor) } else if editor.isPlanning { PlanPage(store: store, editor: editor) } else if editor.isChoosing { DesktopsPage(store: store, editor: editor) } else if editor.isReplacing { ReplacePage(store: store, editor: editor) } else { DesktopPage(store: store, editor: editor) }
                case .gallery: GalleryPage(store: store, editor: editor)
                case .letters: TypographyPage(store: store, editor: editor)
                case .look: LookPage(settings: settings)
                case .settings: SettingsPage(settings: settings, store: store)
                }
            }
            // A page that scrolls would go on below its title.
            .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            footer.padding(.horizontal, 20).frame(height: 56)
            }
        }
        .accessibilityHidden(tour.step != nil || finder.isOpen)
        .overlay { if finder.isOpen { FinderPanel(finder: finder, editor: editor) } }
        .onChange(of: tour.isWaiting && showsDesktop && !store.document.widgets.isEmpty) { if $0 { tour.goOn() } }
        .overlayPreferenceValue(TourSpots.self) { TourView(spots: $0) }
        .frame(minWidth: 920 + Sidebar.width, minHeight: 640)
        .background(ThemeBackground(style: style))
        .environment(\.style, style)
        .familyLook(style.family)
        .tint(style.accentColor)
        // Nothing for the standard letters: a design here would also undo the round headings.
        .fontDesign(settings.values.uiLook.letters == .standard ? nil : settings.values.uiLook.letters.design)
        .ignoresSafeArea()
        // Every text is made again in the new language.
        .id(settings.values.language)
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let back { Button(action: back) { Label(L("Back"), systemImage: "chevron.left") }.explained(editor.isEditing ? L("Back to your desktop, everything is kept") : L("Back to your desktop, nothing changes")) }
            Text(title).familyHeading(22).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if editor.tab == .widgets, editor.front == nil {
                if editor.isEditing, let widget = editor.widget { StepButtons(widget: widget).fixedSize() } else if editor.isPlanning { PlanOptions(editor: editor) }
            }
            // While adding widgets, ⌘F looks for widgets.
            Button { finder.open() } label: { Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).frame(width: 30, height: 28).contentShape(Rectangle()) }
                .buttonStyle(.plain).keyboardShortcut(editor.tab == .gallery ? nil : KeyboardShortcut("f")).disabled(editor.front != nil)
                .explained(editor.tab == .gallery ? L("Search settings") : L("Search settings") + " (⌘F)").accessibilityLabel(L("Search settings"))
        }
        .padding(.leading, 20).padding(.trailing, 16).padding(.top, 6)
    }

    /// How things stand, instead of only the name of the page.
    private var title: String {
        guard editor.tab == .widgets else { return editor.tab.title }
        if editor.front != nil { return L("What stands in front?") }
        if editor.isEditing, let widget = editor.widget { return widget.name }
        if editor.isPlanning { return Planner.shared.goal == nil ? L("What do you use this desktop for?") : L("Set up for me") }
        if editor.isReplacing { return L("Widgets of macOS") }
        if editor.isChoosing { return L("Profiles") }
        let count = store.document.widgets.count
        if count == 0 { return L("Your desktop is still empty") }
        if !store.document.showsWidgets { return L("Your widgets are hidden") }
        return count == 1 ? L("1 widget on your desktop") : L("%d widgets on your desktop", count)
    }

    /// From a page of the desktop to the desktop itself.
    private var back: (() -> Void)? {
        guard editor.tab == .widgets, editor.front == nil else { return nil }
        if editor.isEditing, editor.widget != nil { return { editor.isEditing = false } }
        if editor.isPlanning { return { editor.isPlanning = false } }
        return editor.isReplacing ? { editor.isReplacing = false } : nil
    }

    /// The preview of the desktop, and nothing else on that page.
    private var showsDesktop: Bool { editor.tab == .widgets && !editor.isEditing && !editor.isPlanning && !editor.isChoosing && !editor.isReplacing && editor.front == nil }

    /// Once there is something to come back, and until someone answered.
    private var asksForLogin: Bool {
        !login.isOn && !settings.values.declinedLogin && settings.values.knowsBasics && !store.document.widgets.isEmpty && !AppInfo.isRunningFromDownload
            && showsDesktop && updates.available == nil
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let message = store.message {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.notice).accessibilityHidden(true)
                Text(message).foregroundColor(.onWindow)
                Button(L("OK")) { store.message = nil }.controlSize(.small)
            } else if asksForLogin {
                Text(L("Your widgets back after a restart?")).font(.system(size: 12)).foregroundColor(.onWindow).lineLimit(1)
                Button(L("Open at login")) {
                    LoginItem.set(true)
                    // Switched off in the settings of macOS: only there it can be switched on again.
                    if !LoginItem.isOn, store.message == nil, Hook.value("WIDIKO_HOME") == nil { SMAppService.openSystemSettingsLoginItems() }
                }.controlSize(.small)
                Button(L("No thanks")) { settings.change { $0.declinedLogin = true } }.buttonStyle(.link).font(.system(size: 12))
            } else if editor.tab == .widgets, editor.front != nil {
                Text(L("This belongs to this wallpaper: all your widgets use it")).font(.system(size: 12)).foregroundColor(.onWindow)
            } else {
                Text(L("Everything is saved automatically")).font(.system(size: 12)).foregroundColor(.onWindow)
                if let release = updates.available { Button(L("Version %@ is available", release.version)) { editor.tab = .settings }.buttonStyle(.link).font(.system(size: 12)) }
                else if !editor.isEditing { CoffeeNote(dutch: L("language code") == "nl").font(.system(size: 12)).lineLimit(1) }
            }
            Spacer()
            if editor.tab == .widgets, let front = editor.front { FrontFooter(painting: front, editor: editor) } else if [.widgets, .gallery, .letters].contains(editor.tab) {
                Button { editor.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!editor.canUndo).help(L("Undo")).accessibilityLabel(L("Undo"))
                Button { editor.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!editor.canRedo).help(L("Redo")).accessibilityLabel(L("Redo"))
                if editor.tab == .gallery {
                    Button { editor.addEmpty() } label: { Label(L("Make your own widget"), systemImage: "plus") }.explained(L("Starts with an empty widget, you add the parts yourself"))
                } else if editor.tab == .letters {
                    EmptyView()
                } else if editor.isEditing {
                    Button(L("Done")) { editor.isEditing = false }.buttonStyle(.familyMain).explained(L("Back to your desktop, everything is kept"))
                } else if !editor.isPlanning, !editor.isChoosing, !editor.isReplacing {
                    Button(L("Drag on desktop")) { (NSApp.delegate as? AppDelegate)?.startArranging() }.disabled(store.document.widgets.isEmpty)
                        .help(L("Or hold Option (⌥) above a widget on the desktop: drag it, or use the right mouse button"))
                }
            }
        }
        .controlSize(.large)
    }
}

/// The pages of Widiko; the settings are at the bottom, as in the other apps of the family.
struct Sidebar: View {
    static let width = 184.0
    @ObservedObject var editor: Editor
    @ObservedObject private var updates = Updates.shared
    @Environment(\.style) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Text(AppInfo.name).familyHeading(18)
                Text("Beta").font(.system(size: 10, weight: .semibold)).padding(.horizontal, 5).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(style.accentColor.opacity(0.28)))
            }
            .padding(.horizontal, 10).padding(.top, 48).padding(.bottom, 14)
            item(L("Desktop"), "macwindow.on.rectangle", editor.tab == .widgets && !editor.isChoosing, L("Your widgets on your wallpaper: drag them, click one to change it")) { editor.goToDesktop() }
            item(Tab.gallery.title, "plus.square.on.square", editor.tab == .gallery, L("All ready-made widgets, and those you kept")) { editor.tab = .gallery }
            item(Tab.letters.title, "textformat", editor.tab == .letters, L("The letters of your widgets, and the space between the texts")) { editor.goToLetters() }
            item(L("Profiles"), "rectangle.stack", editor.tab == .widgets && editor.isChoosing, L("Profiles for work, the weekend and more, each with its own widgets")) { editor.chooseDesktop() }
            Spacer()
            item(Tab.look.title, "paintpalette", editor.tab == .look, L("The colours and shapes of this window, not of your widgets")) { editor.tab = .look }
            item(Tab.settings.title, "gearshape", editor.tab == .settings, L("Language, menu bar, weather, backup and updates"), dot: updates.available != nil) { editor.tab = .settings }
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .background(style.tintsCards ? (FamilyColour.app("widiko") ?? .clear).opacity(style.dark ? 0.08 : 0.07) : Color(nsColor: style.box).opacity(0.6))
    }

    private func item(_ title: String, _ icon: String, _ isOn: Bool, _ help: String, dot: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundColor(isOn ? style.accentColor : .quiet).frame(width: 18)
                Text(title).font(.system(size: 13, weight: isOn ? .bold : .medium, design: style.headings)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                if dot { Circle().fill(style.accentColor).frame(width: 8, height: 8) }
            }
            .padding(.horizontal, 10).frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isOn ? style.chosen : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).explained(help).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Widgets: the desktop

private struct DesktopPage: View {
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor
    @ObservedObject private var wallpaper = Wallpaper.shared
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var desktop = Desktop.shared
    @Environment(\.style) private var style

    var body: some View {
        GeometryReader { space in
            let hasScreens = NSScreen.choices.count > 1, screen = editor.screen, size = screen?.frame.size ?? CGSize(width: 16, height: 10)
            let height = max(100, min((space.size.width - 40 - 16 - 290) * size.height / size.width, space.size.height - 6 - 14 - 92 - (hasScreens ? 24 + 14 : 0)))
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 16) {
                    DesktopPreview(screen: screen, store: store, editor: editor)
                        .frame(width: height * size.width / size.height, height: height)
                        .clipShape(style.shape())
                        .overlay(style.shape().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                        .overlay { if store.document.widgets.isEmpty { first } }
                        .tourSpot(.preview)
                    ScrollView { side.padding(16) }
                        .frame(maxWidth: .infinity).frame(height: height)
                        .background(style.shape().fill(Color(nsColor: style.box)))
                        .overlay(style.shape().strokeBorder(Color(nsColor: style.border), lineWidth: 1))
                }
                if hasScreens { ScreenBar(store: store, editor: editor).frame(height: 24) }
                strip
            }
            .padding(.horizontal, 20).padding(.top, 6)
        }
    }

    /// An empty desktop: how to begin.
    private var first: some View {
        VStack(spacing: 10) {
            Button { editor.plan() } label: {
                Label(L("Let Widiko set up my desktop"), systemImage: "wand.and.stars").familyHeading(14)
                    .foregroundColor(style.onAccent).padding(.horizontal, 18).frame(height: 40).background(Capsule().fill(style.accentColor)).contentShape(Capsule())
            }
            Button { editor.tab = .gallery } label: {
                Label(L("Choose widgets myself"), systemImage: "plus").font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white).padding(.horizontal, 16).frame(height: 34).background(Capsule().fill(Color.black.opacity(0.55))).contentShape(Capsule())
            }
        }
        .buttonStyle(.plain).shadow(color: .black.opacity(0.3), radius: 8, y: 2)
    }

    private func begin(_ icon: String, _ name: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                style.shape(0.75).fill(style.accentColor.opacity(0.16))
                    .overlay(style.shape(0.75).strokeBorder(style.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    .overlay(Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundColor(style.accentColor))
                    .aspectRatio(1.6, contentMode: .fit)
                if style.showsNames { Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).frame(width: 104).help(help).accessibilityLabel(help)
    }

    /// All your widgets in a row, also the hidden ones.
    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                begin("plus", L("Add"), L("Add widgets")) { editor.tab = .gallery }
                begin("wand.and.stars", L("Set up for me"), L("Widiko makes a complete desktop that suits your wallpaper")) { editor.plan() }
                VeliekoCard(screen: editor.screen, theme: store.document.theme)
                ForEach(store.document.widgets) { widget in
                    Card(title: widget.name, isSelected: editor.isChosenWidget(widget.id), about: widget, onRemove: { editor.remove(widget.id) }, choose: { editor.clickWidget(widget.id) }) {
                        Thumbnail(widget: widget, theme: store.document.theme, stage: .picture).opacity(widget.visible ? 1 : 0.4)
                            .overlay(alignment: .bottomLeading) {
                                if widget.stack != nil || widget.folder != nil {
                                    Image(systemName: widget.stack != nil ? "square.stack" : "folder").font(.system(size: 10, weight: .semibold)).foregroundColor(.white)
                                        .frame(width: 20, height: 20).background(Circle().fill(Color.black.opacity(0.6))).padding(5)
                                }
                            }
                    }
                    .frame(width: 104)
                    .contextMenu { WidgetMenu(widget: widget, store: store, editor: editor) }
                }
            }
        }
        .frame(height: 92, alignment: .top)
    }

    /// Only what belongs to the chosen widget, or the colours of all of them.
    @ViewBuilder private var side: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let screen = editor.screen, wallpaper.changed.contains(screen.key), !Planner.here(screen).isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("You have another wallpaper")).font(.system(size: 13, weight: .semibold))
                    Text(L("Widiko can look for places on it that suit your widgets better.")).font(.system(size: 12)).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(L("Look for places")) { Planner.shared.rearrange() }.buttonStyle(.familyMain).explained(L("Moves your widgets to calm places, one click undoes it"))
                        Button(L("No")) { wallpaper.knowsChange(asksAgain: false) }
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(style.shape(0.75).fill(style.accentColor.opacity(0.14)))
            }
            if editor.isClock { VeliekoClockPanel() } else if editor.chosenWidgets.count > 1 { SeveralWidgets(widgets: editor.chosenWidgets, store: store, editor: editor) } else if let widget = editor.widget {
                HStack {
                    Text(widget.name).familyHeading(16).lineLimit(1)
                    AboutButton(widget: widget)
                    Spacer()
                    Text(widget.visible ? L("Visible") : L("Hidden")).font(.system(size: 12)).foregroundColor(.quiet).accessibilityHidden(true)
                    Toggle(L("Show on desktop"), isOn: Binding(get: { widget.visible }, set: { on in store.changeWidget(widget.id) { $0.visible = on } }))
                        .toggleStyle(.switch).labelsHidden().help(L("Show on desktop"))
                }
                ScreenChoice(widget: widget, editor: editor)
                VeliekoNotice(widget: widget)
                BundlePanel(widget: widget, store: store, editor: editor)
                if let photo = widget.elements.first(where: { $0.kind == .image }) {
                    PhotoList(element: photo, widget: widget, editor: editor)
                    AlbumSettings(element: photo, widget: widget, standard: widget.original(of: photo, in: widget.reference))
                }
                Button { editor.isEditing = true } label: { Label(L("Edit widget"), systemImage: "slider.horizontal.3").frame(maxWidth: .infinity) }.explained(L("Change every part of this widget: letters, colours, place and more"))
                    .buttonStyle(.familyMain).controlSize(.large)
                // Locked: then this is the way back.
                if widget.isLocked { LockRow(widget: widget) }
                Together(why: widget.isLocked ? L("This widget is locked in place.") : nil) {
                    Amount(title: L("Size on desktop"), value: Binding(get: { widget.scale }, set: { new in store.changeWidget(widget.id, group: "scale\(widget.id)") { $0.scale = new } }),
                           range: widget.scaleRange, percent: true)
                }
                LineGapAmount(widget: widget, store: store)
                if !widget.lettered.isEmpty {
                    Button { editor.goToLetters(only: true) } label: { Label(L("Typography"), systemImage: "textformat").frame(maxWidth: .infinity) }
                        .explained(L("Other letters for this widget: pixels, handwriting, a poster and more"))
                }
                LookPicker(widget: widget, store: store, savesSteps: true)
                More("desktop", L("Rotate, lock, order and clicks")) {
                    if !widget.isLocked { LockRow(widget: widget) }
                    Together(why: widget.isLocked ? L("This widget is locked in place.") : nil) { RotationAmount(widget: widget) }
                    LayerButtons(widget: widget, store: store)
                    if !widget.isFolder { WidgetClick(widget: widget, store: store) }
                    if wallpaper.canHide(on: widget.screen) {
                        SwitchRow(L("Behind mountains or people"), Binding(get: { widget.isBehind }, set: { on in store.changeWidget(widget.id) { $0.isBehind = on } }))
                    }
                    // Only when there is something in front to choose; otherwise it is in the editor, under More.
                    if wallpaper.canHide(on: widget.screen) || !wallpaper.canPaint(on: widget.screen) { FrontButton(widget: widget) }
                    VersionPicker(widget: widget, store: store)
                }
                Button { editor.chooseNothing() } label: { Label(L("Colours of all widgets"), systemImage: "paintpalette") }.buttonStyle(.link).explained(L("Lets go of this widget and shows what counts for all of them"))
            } else {
                if store.document.widgets.isEmpty {
                    Heading(L("No widgets yet"))
                    Note(L("Choose on the left how you want to begin. After that you change their colours, look and size here."))
                } else {
                    Text(L("Click a widget to change it")).foregroundColor(.quiet)
                    WidgetColours(store: store)
                    VStack(alignment: .leading, spacing: 10) {
                        MagicButtons(title: L("All widgets"), match: { editor.matchAll() }, surprise: { editor.surpriseAll() })
                        SwitchRow(L("Follow my wallpaper"), Binding(get: { store.document.followsWallpaper }, set: { on in
                            store.change { $0.followsWallpaper = on }
                            editor.followWallpaper()
                        }))
                        Text(L("Another wallpaper? Then your widgets change colour along with it.")).font(.system(size: 12)).foregroundColor(.quiet)
                        Button { Planner.shared.rearrange() } label: { Label(L("Find better places"), systemImage: "wand.and.stars").frame(maxWidth: .infinity) }.help(L("Puts your widgets on the calmest places of your wallpaper"))
                    }
                }
            }
        }
    }
}

/// A widget on your wallpaper, as a picture in a list.
private struct Thumbnail: View {
    let widget: Widget
    let theme: Theme
    let stage: Stage
    @ObservedObject private var editor = Editor.shared

    var body: some View {
        GeometryReader { space in
            WidgetView(widget: widget, theme: theme, k: min(space.size.width * 0.78 / widget.width, space.size.height * 0.76 / widget.height), stage: stage)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(WallpaperPicture(screen: editor.screen?.key ?? "", theme: theme, small: true).overlay(Color.black.opacity(0.12)))
    }
}

// MARK: - Add widgets

private struct GalleryPage: View {
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor
    @Environment(\.style) private var style
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 12) {
            filter
            // Making one from scratch has its own button below.
            let presets = Search.presets(editor.query, editor.category).filter { !$0.widget.elements.isEmpty }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if !mine.isEmpty { own }
                    if presets.isEmpty, mine.isEmpty {
                        VStack(spacing: 10) {
                            Text(L("No widgets found for “%@”", editor.query)).familyHeading(14)
                            HStack {
                                Button(L("Show all widgets")) { (editor.query, editor.category) = ("", nil) }.explained(L("Clears the search and the category"))
                                Button(L("Make your own widget")) { editor.addEmpty() }
                            }
                        }
                        .frame(maxWidth: .infinity).padding(.top, 60)
                    } else if editor.category == nil && editor.query.isEmpty {
                        ForEach(Category.allCases, id: \.self) { category in
                            Heading(category.title)
                            grid(presets.filter { $0.category == category }).padding(.bottom, 6)
                        }
                    } else { grid(presets) }
                }
                .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 20).padding(.top, 6)
    }

    private var filter: some View {
        Lines(gap: 6) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").foregroundColor(.quiet)
                TextField(L("Search widgets"), text: $editor.query).textFieldStyle(.plain).focused($isSearching).onExitCommand { editor.query = "" }
                if !editor.query.isEmpty {
                    Button { editor.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.quiet) }
                        .buttonStyle(.plain).help(L("Clear search")).accessibilityLabel(L("Clear search"))
                }
            }
            .padding(.horizontal, 9).frame(width: 170, height: 30)
            .background(Capsule().fill(Color(nsColor: style.box)))
            .overlay(Capsule().strokeBorder(isSearching ? style.accentColor : Color(nsColor: style.border), lineWidth: isSearching ? 2 : 1))
            .background(Button("") { isSearching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true))
            chip(nil, L("All"), "square.grid.2x2")
            ForEach(Category.allCases, id: \.self) { chip($0, $0.title, $0.icon) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ category: Category?, _ title: String, _ icon: String) -> some View {
        let on = editor.category == category
        return Button { editor.category = category } label: {
            HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 11)); Text(title).font(.system(size: 12, weight: on ? .semibold : .regular)) }
                .padding(.horizontal, 11).frame(height: 30).fixedSize()
                .foregroundColor(on ? style.onAccent : .primary)
                .background(Capsule().fill(on ? style.accentColor : Color(nsColor: style.box)))
                .overlay(Capsule().strokeBorder(Color(nsColor: style.border), lineWidth: on ? 0 : 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The widgets someone kept, of this kind and with this name.
    private var mine: [Widget] {
        store.document.mine.filter { (editor.category == nil || $0.category == editor.category) && (editor.query.isEmpty || $0.name.localizedCaseInsensitiveContains(editor.query)) }
    }

    private var own: some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading(L("My own widgets"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: style.pictures), spacing: 14)], alignment: .leading, spacing: 14) {
                ForEach(mine) { widget in
                    Card(title: widget.name, isSelected: false, about: widget, onRemove: { store.change { $0.mine.removeAll { $0.id == widget.id } } }, choose: { editor.addFromGallery(widget) }) { Thumbnail(widget: widget, theme: store.document.theme, stage: .sample) }
                }
            }
            .padding(.bottom, 6)
        }
    }

    private func grid(_ presets: [Preset]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: style.pictures), spacing: 14)], alignment: .leading, spacing: 14) {
            ForEach(presets) { preset in
                Card(title: preset.widget.name, isSelected: false, about: preset.widget, choose: { editor.addFromGallery(preset.widget) }) { Thumbnail(widget: preset.widget, theme: store.document.theme, stage: .sample) }
            }
        }
    }
}

private struct WidgetMenu: View {
    let widget: Widget
    let store: Store
    let editor: Editor

    var body: some View { if editor.isInGroup(widget.id) { SeveralMenu(ids: editor.chosenWidgetIDs, editor: editor) } else { one } }

    @ViewBuilder private var one: some View {
        Button(L("Edit…")) { editor.widgetID = widget.id; editor.isEditing = true }
        Button(widget.visible ? L("Hide") : L("Show")) { store.changeWidget(widget.id) { $0.visible.toggle() } }
        Button(L("Duplicate")) { editor.duplicate(widget.id) }
        if !widget.isLocked { TurnMenu(widget: widget) }
        LockMenu(widget: widget)
        LayerMenu(widget: widget)
        if widget.folder != nil { Button(L("Take out of the folder")) { editor.leaveFolder(widget.id) } }
        if let stack = widget.stack {
            Button(L("Take out of the stack")) { editor.leaveStack(widget.id) }
            Button(L("Take the stack apart")) { editor.takeApart(stack.id) }
        }
        VersionMenu(widget: widget)
        Button(L("Keep as my own widget")) { editor.keep(widget) }
        Button(L("Share…")) { DispatchQueue.main.async { Sharing.share(widget, theme: store.document.theme) } }
        ScreenMenu(widget: widget, editor: editor)
        Divider()
        Button(L("Remove")) { editor.remove(widget.id) }
    }
}

/// The theme of the widgets themselves.
private struct WidgetColours: View {
    @ObservedObject var store: Store
    @Environment(\.style) private var style
    @Local private var showsOwn = false

    var body: some View {
        let current = store.document.theme
        VStack(alignment: .leading, spacing: 10) {
            Heading(L("Colours of your widgets"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
                ForEach(Theme.all, id: \.id) { theme in
                    Button { store.change { $0.theme = theme; $0.followsWallpaper = false } } label: {
                        VStack(spacing: 3) {
                            HStack(spacing: 4) { ForEach([Role.text, .accent, .accent2], id: \.self) { Circle().fill(Color(hex: theme[$0])).frame(width: 11, height: 11) } }
                                .frame(maxWidth: .infinity).frame(height: 32)
                                .background(style.shape(0.6).fill(Color(hex: theme.background)))
                                .overlay(style.shape(0.6).strokeBorder(theme.id == current.id ? style.accentColor : Color.primary.opacity(0.12), lineWidth: theme.id == current.id ? 2.5 : 1))
                            Text(theme.title).font(.system(size: 11, weight: theme.id == current.id ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(theme.title)
                }
            }
            Button(L("Own colours…")) { showsOwn = true }.explained(L("Choose each colour of the theme yourself"))
                .popover(isPresented: $showsOwn, arrowEdge: .bottom) { own.padding(16).frame(width: 250) }
        }
    }

    private var own: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Role.allCases, id: \.self) { role in
                Row(role.title, hint: L("One of the colours of the theme, everything that uses it changes along")) {
                    ColorPicker(role.title, selection: Binding(
                        get: { Color(hex: store.document.theme[role]) },
                        set: { colour in store.change(group: "theme\(role)") { $0.theme[role] = NSColor(colour).hex; $0.theme.id = Theme.customID; $0.followsWallpaper = false } }
                    ))
                }
            }
        }
    }
}

/// The desktop as it is now: your wallpaper with the widgets, which can be dragged and resized here.
private struct DesktopPreview: View {
    let screen: NSScreen?
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor
    @ObservedObject private var wallpaper = Wallpaper.shared
    @ObservedObject private var desktop = Desktop.shared
    @ObservedObject private var bundles = Bundles.shared
    @Environment(\.style) private var style
    @Local private var drag: (frame: CGRect, scale: Double, name: String)?
    @Local private var guides: (x: Double?, y: Double?) = (nil, nil)
    @Local private var isTurning = false
    @Local private var turnStart = 0.0
    @Local private var together: Cluster?
    @Local private var box: CGRect?

    var body: some View {
        GeometryReader { space in
            let area = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900), k = space.size.width / area.width
            ZStack(alignment: .topLeading) {
                WallpaperPicture(screen: screen?.key ?? "", theme: store.document.theme).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("desktop")).onChanged { box = CGRect(x: $0.startLocation.x, y: $0.startLocation.y, width: $0.translation.width, height: $0.translation.height).standardized }.onEnded { _ in pick(in: area, k) })
                    .onTapGesture { editor.chooseNothing() }
                if let screen {
                    VeliekoClockView(screen: screen, k: k)
                    VeliekoClockHandle(screen: screen, k: k, guides: $guides)
                }
                let here = Layers.order(Desktop.present(store.document.widgets)).filter { NSScreen.with(key: $0.screen)?.key == screen?.key }
                ForEach(here) { widget in
                    let frame = Desktop.frame(of: widget)
                    WidgetView(widget: widget, theme: store.document.theme, k: widget.scale * k, stage: .canvas, sky: wallpaper.sky(for: widget, k), isPlaced: true).allowsHitTesting(false)
                        .overlay { handle(widget, k, area) }
                        .offset(x: (frame.minX - area.minX) * k, y: (area.maxY - frame.maxY) * k)
                }
                // Always there, only not always visible: adding or removing a view would end a drag.
                let all = editor.chosenWidgets, several = all.count > 1, chosen = several ? nil : editor.widget.flatMap { widget in here.first { $0.id == widget.id } }.flatMap { NSScreen.with(key: $0.screen)?.key == screen?.key ? $0 : nil }
                let group = here.filter { several && editor.isChosenWidget($0.id) }.map(Desktop.frame), frame = chosen.map(Desktop.frame) ?? group.dropFirst().reduce(group.first ?? .zero) { $0.union($1) }, shows = (chosen != nil || !group.isEmpty) && drag == nil && box == nil
                let spot = { (frame: CGRect) in CGRect(x: (frame.minX - area.minX) * k, y: (area.maxY - frame.maxY) * k, width: frame.width * k, height: frame.height * k) }
                // Off the buttons to turn and resize: those stick out below, or at any side of a turned widget.
                Tools(frame: chosen?.rotation ?? 0 == 0 ? spot(frame).union(spot(frame).offsetBy(dx: 0, dy: 8)) : spot(frame).insetBy(dx: 0, dy: -16), space: space.size, others: here.filter { !editor.isChosenWidget($0.id) }.map { spot(Desktop.frame(of: $0)) }, buttons: several ? [
                        .init(icon: "plus.square.on.square", title: L("Duplicate")) { editor.duplicate(editor.chosenWidgetIDs) },
                        .init(icon: "trash", title: L("Remove")) { editor.remove(editor.chosenWidgetIDs) }
                    ] : [
                        .init(icon: "slider.horizontal.3", title: L("Edit widget")) { editor.isEditing = true },
                        .init(icon: "plus.square.on.square", title: L("Duplicate")) { if let id = chosen?.id { editor.duplicate(id) } },
                        .init(icon: "trash", title: L("Remove")) { if let id = chosen?.id { editor.remove(id) } }
                    ])
                    .opacity(shows ? 1 : 0).allowsHitTesting(shows)
                if let box { Rectangle().fill(style.accentColor.opacity(0.18)).overlay(Rectangle().stroke(style.accentColor, lineWidth: 1)).frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY).allowsHitTesting(false) }
                if let x = guides.x { Rectangle().fill(style.accentColor).frame(width: 1).offset(x: (x - area.minX) * k) }
                if let y = guides.y { Rectangle().fill(style.accentColor).frame(height: 1).offset(y: (area.maxY - y) * k) }
            }
            .coordinateSpace(name: "desktop")
            .dropDestination(for: URL.self) { urls, place in
                let pictures = Images.files(in: urls)
                guard !pictures.isEmpty else { return false }
                editor.drop(pictures, at: CGPoint(x: area.minX + place.x / k, y: area.maxY - place.y / k))
                return true
            }
        }
    }

    private func handle(_ widget: Widget, _ k: Double, _ area: CGRect) -> some View {
        let selected = editor.isChosenWidget(widget.id), alone = selected && !widget.isLocked && editor.chosenWidgets.count == 1
        return Rectangle().fill(Color.white.opacity(0.001)).frame(width: widget.size.width * k, height: widget.size.height * k)
            .overlay { if selected { RoundedRectangle(cornerRadius: 4).stroke(style.accentColor, lineWidth: 1.5).padding(-3) } }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("desktop"))
                .onChanged { if !widget.isLocked { move(widget, $0.translation, k, area) } }.onEnded { _ in if !widget.isLocked { end(moved: true) } })
            .onTapGesture { editor.clickWidget(widget.id) }
            .simultaneousGesture(TapGesture(count: 2).onEnded { if Editor.addsToChoice { return }; editor.widgetID = widget.id; editor.isEditing = true })
            .contextMenu { WidgetMenu(widget: widget, store: store, editor: editor) }
            .overlay(alignment: .bottomTrailing) { if selected, widget.isLocked { LockBadge().offset(x: 9, y: 9) } }
            .overlay(alignment: .bottomTrailing) {
                if alone {
                    Circle().fill(Color.white).overlay(Circle().stroke(style.accentColor, lineWidth: 1.5)).frame(width: 10, height: 10)
                        .padding(5).contentShape(Rectangle()).offset(x: 13, y: 13)
                        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("desktop"))
                            .onChanged { resize(widget, $0.translation, k) }.onEnded { _ in end() })
                }
            }
            .overlay(alignment: .bottomLeading) {
                if alone {
                    TurnButton().offset(x: -15, y: 15).help(L("Drag to rotate, double-click for straight"))
                        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("desktop"))
                            .onChanged { turn(widget, $0, k, area) }.onEnded { _ in end() })
                        .simultaneousGesture(TapGesture(count: 2).onEnded { store.changeWidget(widget.id) { $0.rotation = 0 } })
                        .accessibilityLabel(L("Rotate"))
                }
            }
            .rotationEffect(.degrees(Widget.drawn(widget.rotation)))
            .overlay { if alone, isTurning { Degrees(value: widget.rotation) } }
            .accessibilityLabel(widget.name)
    }

    /// Everything the box touches, with Shift next to what was chosen.
    private func pick(in area: CGRect, _ k: Double) {
        guard let box else { return }
        self.box = nil
        let place = CGRect(x: area.minX + box.minX / k, y: area.maxY - box.maxY / k, width: box.width / k, height: box.height / k)
        let touched = Desktop.present(store.document.widgets).filter { $0.visible && NSScreen.with(key: $0.screen)?.key == screen?.key && Desktop.frame(of: $0).intersects(place) }.map(\.id)
        let ids = Set(touched).union(Editor.addsToChoice ? editor.chosenWidgetIDs : [])
        if ids.isEmpty { editor.chooseNothing() } else { editor.pickWidgets(ids) }
    }

    private func turn(_ widget: Widget, _ drag: DragGesture.Value, _ k: Double, _ area: CGRect) {
        let first = !isTurning
        let start = begin(widget)
        if first { (isTurning, turnStart) = (true, widget.rotation) }
        let middle = CGPoint(x: (start.frame.midX - area.minX) * k, y: (area.maxY - start.frame.midY) * k)
        let by = Desktop.angle(drag.location, around: middle) - Desktop.angle(drag.startLocation, around: middle)
        store.changeWidget(widget.id, group: start.name, within: .infinity) { $0.rotation = Widget.turned(turnStart, by: by, keys: NSEvent.modifierFlags) }
    }

    private func begin(_ widget: Widget) -> (frame: CGRect, scale: Double, name: String) {
        if let drag { return drag }
        let new = (Desktop.frame(of: widget), widget.scale, "desktop\(UUID())")
        drag = new
        if editor.isInGroup(widget.id) { together = Cluster(editor.chosenWidgetIDs.intersection(Desktop.present(store.document.widgets).filter { NSScreen.with(key: $0.screen)?.key == screen?.key }.map(\.id))) } else { editor.widgetID = widget.id }
        return new
    }

    private func move(_ widget: Widget, _ by: CGSize, _ k: Double, _ area: CGRect) {
        let start = begin(widget)
        if let together {
            let moved = together.moved(by.width / k, -by.height / k), whole = moved.whole, snapped = Desktop.shared.snap(whole, moving: Set(together.places.keys), reach: 5 / k)
            guides = (snapped.x, snapped.y)
            return moved.moved(snapped.frame.minX - whole.minX, snapped.frame.minY - whole.minY).kept(in: area).store(group: start.name)
        }
        let snapped = Desktop.shared.snap(start.frame.offsetBy(dx: by.width / k, dy: -by.height / k), moving: widget.id, reach: 5 / k)
        guides = (snapped.x, snapped.y)
        var frame = snapped.frame
        // The middle stays on this screen, so the widget cannot disappear from the preview.
        frame.origin.x = min(max(frame.midX, area.minX + 1), area.maxX - 1) - frame.width / 2
        frame.origin.y = min(max(frame.midY, area.minY + 1), area.maxY - 1) - frame.height / 2
        store.changeWidget(widget.id, group: start.name, within: .infinity) { $0.scale = start.scale; Desktop.place(&$0, at: frame) }
    }

    private func resize(_ widget: Widget, _ by: CGSize, _ k: Double) {
        let start = begin(widget)
        let (frame, scale) = Desktop.resized(widget, start.frame, start.scale, dx: by.width / k, dy: by.height / k)
        store.changeWidget(widget.id, group: start.name, within: .infinity) { $0.scale = scale; Desktop.place(&$0, at: frame) }
    }

    private func end(moved: Bool = false) {
        if moved, together == nil, let id = editor.widgetID { editor.dropped(id) }
        (drag, together) = (nil, nil)
        isTurning = false
        guides = (nil, nil)
    }
}

// MARK: - Widgets: one widget

private struct EditPage: View {
    let widget: Widget
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor
    @Environment(\.style) private var style

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                CanvasView(widget: widget, theme: store.document.theme, editor: editor).id(widget.id)
                    .clipShape(style.shape())
                    .overlay(style.shape().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                parts
            }
            SettingsScroll { Inspector(store: store, editor: editor).padding(.bottom, 8) }.frame(width: 290)
        }
        .padding(.horizontal, 20).padding(.top, 6)
    }

    /// What the widget consists of: click one to change it.
    private var parts: some View {
        HStack(spacing: 10) {
            Button { editor.isAdding = true } label: { Label(L("Add a part"), systemImage: "plus") }.explained(L("A text, a clock, a photo, a line and much more"))
                .buttonStyle(.familyMain).controlSize(.large)
                .popover(isPresented: $editor.isAdding, arrowEdge: .top) { AddPart(editor: editor) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip(L("Whole widget"), "square.dashed", editor.chosen.isEmpty) { editor.elementID = nil }
                    ForEach(widget.elements) { element in
                        chip(element.kind == .text && !element.text.isEmpty ? "“\(element.label)”" : element.label, element.kind.icon, editor.isChosen(element.id)) { editor.click(element.id) }
                            .contextMenu {
                                Button(L("Choose this one too")) { editor.click(element.id, adds: true) }.disabled(editor.isChosen(element.id) || editor.chosen.isEmpty)
                                Button(L("Choose all parts")) { editor.pickAll() }
                                Divider()
                                Button(L("Duplicate")) { editor.chooseForMenu(element.id); editor.duplicateElement() }
                                Button(L("Remove")) { editor.chooseForMenu(element.id); editor.removeElement() }
                            }
                    }
                }
            }
        }
        .frame(height: 30)
    }

    private func chip(_ title: String, _ icon: String, _ on: Bool, _ choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11))
                Text(title).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1).frame(maxWidth: 130).fixedSize()
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(style.shape(0.6).fill(Color(nsColor: style.box)))
            .overlay(style.shape(0.6).strokeBorder(on ? style.accentColor : Color(nsColor: style.border), lineWidth: on ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Everything a widget can be made of, in groups.
struct AddPart: View {
    @ObservedObject var editor: Editor

    private static let groups: [(String, [ElementKind])] = [
        ("Time and date", [.time, .date, .analogClock, .calendar, .countdown, .agenda]),
        ("Weather and Mac", [.weather, .moon, .stat, .music]),
        ("Text and pictures", [.text, .phrase, .image, .symbol, .shape, .gradient]),
        ("To click on", [.button, .folder, .note, .timer, .habit, .todo, .wheel, .palette]),
        ("Close at hand and for fun", [.files, .clipboard, .plant, .pet, .game])
    ]
    static var all: [ElementKind] { groups.flatMap(\.1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Self.groups, id: \.0) { title, kinds in
                Text(L(title)).font(.system(size: 12, weight: .semibold)).foregroundColor(.quiet).padding(.top, 4)
                // Not a lazy grid: the popover has to know the height at once.
                HStack(spacing: 6) { ForEach(kinds, id: \.self) { AddTile(kind: $0, editor: editor) } }
            }
        }
        .padding(16).fixedSize()
    }
}

private struct AddTile: View {
    let kind: ElementKind
    let editor: Editor
    @Local private var isHovered = false

    var body: some View {
        Button {
            editor.isAdding = false
            // The list closes first: choosing an image opens a window of its own.
            DispatchQueue.main.async { editor.addElement(kind) }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: kind.icon).font(.system(size: 18)).frame(height: 22)
                Text(kind.shortTitle).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 3).frame(width: 76, height: 54)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(isHovered ? 0.16 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }.help(kind.title + "\n" + kind.about).accessibilityLabel(kind.title).accessibilityHint(kind.about)
    }
}

// MARK: - Look

/// The pages of the app itself, for `Finder`.
enum AppPages {
    static func page(_ tab: Tab) -> AnyView {
        switch tab {
        case .look: return AnyView(LookPage(settings: .shared))
        case .letters: return AnyView(TypographyPage(store: .shared, editor: .shared))
        default: return AnyView(SettingsPage(settings: .shared, store: .shared))
        }
    }
}

private struct LookPage: View {
    @ObservedObject var settings: AppSettings
    @Environment(\.style) private var style
    private let velieko = Velieko.read()

    private func bind<T>(_ path: WritableKeyPath<UILook, T>) -> Binding<T> {
        Binding(get: { settings.values.uiLook[keyPath: path] }, set: { new in settings.change { $0.uiLook[keyPath: path] = new } })
    }

    var body: some View {
        SettingsScroll {
            HStack(alignment: .top, spacing: 24) {
                VStack(spacing: 14) { themes }.frame(maxWidth: .infinity)
                VStack(spacing: 14) { own }.frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20).padding(.vertical, 6).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var themes: some View {
        Heading(title: L("Start with a theme")) {
            Picker(L("Light or dark"), selection: Binding(get: { settings.values.uiAppearance }, set: { new in settings.change { $0.uiAppearance = new } })) {
                ForEach(UIAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            ForEach(UITheme.allCases, id: \.self) { theme in
                Button { settings.change { $0.uiTheme = theme; $0.uiLook.followTheme() } } label: {
                    VStack(spacing: 5) {
                        ThemeCard(theme: theme, dark: style.dark).frame(height: 84)
                            .clipShape(style.shape(0.75))
                            .overlay(style.shape(0.75).strokeBorder(theme == settings.values.uiTheme ? style.accentColor : Color.primary.opacity(0.15), lineWidth: theme == settings.values.uiTheme ? 3 : 1))
                        Text(theme.title).font(.system(size: 12, weight: theme == settings.values.uiTheme ? .semibold : .regular)).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(theme.title)
            }
        }
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(L("Surprise me")).familyHeading(14)
                Text(L("A new look with one click")).font(.system(size: 12))
            }
            Spacer()
            if settings.beforeSurprise != nil { pill(L("Back")) { settings.undoSurprise() } }
            pill(L("Try")) { settings.surprise() }
        }
        .foregroundColor(.white).padding(.horizontal, 16).frame(height: 60)
        .background(style.shape().fill(LinearGradient(colors: ["#7A4DFF", "#D0336B", "#C2521D"].map { Color(hex: $0) }, startPoint: .leading, endPoint: .trailing)))
        if let velieko, let theme = velieko.uiTheme {
            Panel {
                Row(L("Same look as Velieko")) {
                    Button(L("Take over")) {
                        settings.change { $0.uiTheme = theme; $0.uiLook = velieko.uiLook ?? UILook(); $0.uiAppearance = velieko.uiAppearance ?? .system }
                    }
                }
            }
        }
    }

    private func pill(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.24))).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var own: some View {
        let look = settings.values.uiLook
        Heading(title: L("Make it your own")) { Button(L("Reset")) { settings.change { $0.uiLook = UILook() } }.controlSize(.small) }.explained(L("Back to how this theme was made"))
        Panel {
            SettingTitle(title: L("Colour of buttons"), reset: nil)
            HStack(spacing: 4) {
                let themed = Color(nsColor: Style(settings.values.uiTheme, dark: style.dark).accent)
                Swatch(colours: [themed, themed], isSelected: look.accent == UILook.theme, title: L("Colour of the theme")) { bind(\.accent).wrappedValue = UILook.theme }
                Spacer(minLength: 0)
                Swatch(colours: [.orange, .pink, .purple, .teal], isSelected: look.accent == UILook.wallpaper, title: L("Colour of the wallpaper"), symbol: "photo.fill") { bind(\.accent).wrappedValue = UILook.wallpaper }
                Spacer(minLength: 0)
                colours(bind(\.accent))
            }
            Row(L("Background")) {
                Picker(L("Background"), selection: bind(\.background)) { ForEach(UILook.Background.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).fixedSize()
            }
            if look.background == .colour { HStack(spacing: 4) { colours(bind(\.colour)) } }
        }
        Panel {
            Amount(title: L("Round corners"), value: bind(\.corners), range: UILook.cornerRange)
            Amount(title: L("Strength of the boxes"), value: bind(\.panels), range: 0...1, percent: true)
            Amount(title: L("Size of the pictures"), value: bind(\.pictures), range: UILook.pictureRange)
        }
        Panel {
            MenuRow(L("Letters"), bind(\.letters), UILook.Letters.allCases.map { ($0, $0.title) })
            MenuRow(L("Effect"), bind(\.effect), UILook.Effect.allCases.map { ($0, $0.title) })
            SwitchRow(L("Names below the pictures"), bind(\.showsNames))
        }
    }

    @ViewBuilder private func colours(_ value: Binding<String>) -> some View {
        ForEach(UILook.colours, id: \.self) { hex in
            Swatch(colours: [Color(hex: hex), Color(hex: hex)], isSelected: value.wrappedValue == hex, title: hex) { value.wrappedValue = hex }
            Spacer(minLength: 0)
        }
        ColorPicker(L("Own colour"), selection: Binding(
            get: { value.wrappedValue.hasPrefix("#") ? Color(hex: value.wrappedValue) : style.accentColor },
            set: { value.wrappedValue = String(NSColor($0).hex.prefix(7)) }
        ), supportsOpacity: false).labelsHidden().help(L("Own colour"))
    }
}

/// A theme as a small window.
private struct ThemeCard: View {
    let theme: UITheme
    let dark: Bool

    var body: some View {
        let style = Style(theme, dark: dark), ink = dark ? Color.white : Color.black
        style.gradient(style.isTranslucent ? style.swatch : nil).overlay(
            Canvas { context, size in
                if style.effect == .stars || style.effect == .snow {
                    for index in 0..<16 {
                        let x = Double((index * 61) % 100) / 100, y = Double((index * 37 + 11) % 100) / 100, d = (style.effect == .snow ? 2 : 1) + Double(index % 3) * 0.5
                        context.fill(Path(ellipseIn: CGRect(x: x * size.width, y: y * size.height, width: d, height: d)), with: .color(.white.opacity(0.85)))
                    }
                }
                func block(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ colour: Color) {
                    context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: 3), with: .color(colour))
                }
                let inside = size.width - 18, wide = floor(inside * 0.66), top = size.height - 39
                block(9, 10, wide, top, ink.opacity(0.20))
                block(9 + wide + 5, 10, inside - wide - 5, top, ink.opacity(0.11))
                let small = (inside - 15) / 4
                for index in 0..<4 { block(9 + Double(index) * (small + 5), size.height - 24, small, 15, index == 0 ? style.accentColor : ink.opacity(0.15)) }
            }
        )
    }
}

// MARK: - Settings

private struct SettingsPage: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: Store
    @Local private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        SettingsScroll {
            VStack(spacing: 18) {
                SettingsGroup(L("General")) {
                    MenuRow(L("Language"), Binding(get: { settings.values.language }, set: { new in settings.change { $0.language = new } }),
                            [("system", L("Like my Mac")), ("en", "English"), ("nl", "Nederlands")])
                    SwitchRow(L("Open at login"), Binding(get: { opensAtLogin }, set: { on in
                        LoginItem.set(on)
                        opensAtLogin = SMAppService.mainApp.status == .enabled
                    }))
                    SwitchRow(L("Icon in the menu bar"), Binding(get: { settings.values.showsMenuIcon }, set: { on in settings.change { $0.showsMenuIcon = on } }))
                    if !settings.values.showsMenuIcon {
                        Text(L("Your widgets stay when you close this window. Want to change something? Open Widiko again from Applications or with Spotlight.")).font(.system(size: 12)).foregroundColor(.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    SwitchRow(L("Show widgets"), Binding(get: { store.document.showsWidgets }, set: { on in store.change { $0.showsWidgets = on } }))
                    // Only for who uses more than one screen.
                    if NSScreen.choices.count > 1 || store.document.widgets.contains(where: \.isAway) {
                        SwitchRow(L("Keep showing widgets of an unplugged screen"), Binding(get: { settings.values.showsGuests }, set: { on in settings.change { $0.showsGuests = on } }))
                            .help(L("They get a free place on your main screen, and go back when you connect the other screen."))
                    }
                }
                SettingsGroup(L("Weather")) { PlacePicker() }
                SettingsGroup("Velieko") { VeliekoStatus() }
                BackupSettings()
                SettingsGroup(L("About")) {
                    Row(L("How it works")) {
                        Button(L("Show me around")) { Tour.shared.start() }
                    }
                    if MacWidgets.exist { Row(L("Do you use the widgets of macOS?")) { Button(L("Replace them…")) { Editor.shared.replaceMacWidgets() } } }
                    UpdateSettings()
                    Row(L("Your widgets and images")) {
                        Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([AppInfo.support]) }
                    }
                    if let fonts = Fonts.folder {
                        Row(L("Fonts that come along")) { Button(L("Show licences")) { NSWorkspace.shared.open(fonts) } }
                        Note(Fonts.makers)
                    }
                    Row(L("Like Widiko?")) { CoffeeButton(dutch: L("language code") == "nl") }
                }
            }
            .frame(maxWidth: 560).padding(.vertical, 6).frame(maxWidth: .infinity)
        }
    }
}

enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        // A test is not the app that has to open.
        guard Hook.value("WIDIKO_HOME") == nil else { return }
        defer { LoginState.shared.refresh() }
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
            Store.shared.message = L("Opening at login could not be changed: %@", error.localizedDescription)
        }
    }
}

/// Whether the widgets come back after a restart. Asking macOS takes a moment, so only when the window opens or it changes.
final class LoginState: ObservableObject {
    static let shared = LoginState()
    @Published private(set) var isOn = LoginItem.isOn
    func refresh() { if isOn != LoginItem.isOn { isOn.toggle() } }
}

/// How the two apps work together, in one line.
private struct VeliekoStatus: View {
    @ObservedObject private var neighbour = Neighbour.shared

    var body: some View {
        Row(L("Works together")) {
            Label(neighbour.isRunning ? L("Connected") : L("Velieko is not running"), systemImage: neighbour.isRunning ? "checkmark.circle.fill" : "circle").foregroundColor(.quiet)
        }
        if neighbour.isRunning, !neighbour.canEdit { VeliekoTooOld() } else {
            Text(L("Its clock is between your widgets, new widgets keep clear of it, and Match wallpaper looks at the wallpaper Velieko shows.")).font(.system(size: 12)).foregroundColor(.quiet)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
