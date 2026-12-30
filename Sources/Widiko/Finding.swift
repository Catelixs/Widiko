import AppKit
import SwiftUI

// Looking for a setting with ⌘F. The pages themselves tell what is on them: they are made once where nobody sees them, with
// everything unfolded, and every title notes where it is. So the list is always right, also for the parts of this one widget.

/// Where a title is on its page, and whether it is the one someone looked for.
struct SettingSpot {
    var notes: SettingNotes?
    var group = "", more = "", moreTitle = ""
    var found = ""

    func key(_ title: String) -> String { "\(group)|\(more)|\(title)" }
}

private struct SettingSpotKey: EnvironmentKey { static let defaultValue = SettingSpot() }
extension EnvironmentValues { var settingSpot: SettingSpot { get { self[SettingSpotKey.self] } set { self[SettingSpotKey.self] = newValue } } }

/// What one page wrote down.
final class SettingNotes {
    struct Note { var title: String, group: String, more: String, moreTitle: String, words: String }
    private(set) var all: [String: Note] = [:], order: [String] = []

    func add(_ title: String, _ spot: SettingSpot, words: String = "") {
        guard !title.isEmpty else { return }
        let key = spot.key(title)
        if all[key] == nil {
            all[key] = Note(title: title, group: spot.group, more: spot.more, moreTitle: spot.moreTitle, words: "")
            order.append(key)
        }
        if !words.isEmpty, all[key]?.words.contains(words) == false { all[key]?.words += " " + words }
    }
}

/// Marks a title, so the page can go to it and light it up.
struct Findable: ViewModifier {
    let title: String
    @Environment(\.settingSpot) private var spot

    func body(content: Content) -> some View {
        let _ = spot.notes?.add(title, spot)
        let isFound = !spot.found.isEmpty && spot.found == spot.key(title)
        content
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(isFound ? 0.35 : 0)).padding(.horizontal, -5).padding(.vertical, -3))
            .animation(.easeOut(duration: 0.3), value: isFound)
            .id(spot.key(title))
    }
}

/// A page of settings that goes to what was found.
struct SettingsScroll<Content: View>: View {
    @ObservedObject var finder = Finder.shared
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { pages in
            ScrollView { content.environment(\.settingSpot.found, finder.found) }
                .onAppear { go(pages) }
                .onChange(of: finder.found) { _ in go(pages) }
        }
    }

    private func go(_ pages: ScrollViewProxy) {
        let found = finder.found
        guard !found.isEmpty else { return }
        // Another page, or a group that unfolds: it has to be there first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { withAnimation { pages.scrollTo(found, anchor: .center) } }
    }
}

final class Finder: ObservableObject {
    static let shared = Finder()

    enum Page: Hashable { case app(Tab), widget(WidgetPage), part(UUID, ElementPage) }

    struct Item: Identifiable, Hashable {
        let page: Page
        let key, title, path, words, more: String
        var id: String { "\(page) \(key)" }
    }

    @Published var isOpen = false
    @Published var query = "" { didSet { if query != oldValue { chosen = 0 } } }
    @Published private(set) var items: [Item] = []
    @Published var chosen = 0
    /// The setting that is lit up now.
    @Published private(set) var found = ""
    @Published private(set) var isLooking = false
    private var round = 0

    // MARK: Looking

    var canOpen: Bool { Editor.shared.front == nil && Tour.shared.step == nil }

    func open() {
        guard canOpen, !isOpen else { return }
        (query, chosen, items, isOpen) = ("", 0, [], true)
        round += 1
        isLooking = true
        look(Self.pages(for: Editor.shared.widget, first: Editor.shared.isEditing ? Editor.shared.elementID : nil)[...], round)
    }

    func close() {
        guard isOpen else { return }
        round += 1
        isOpen = false
    }

    /// One page in every turn, so typing never waits.
    private func look(_ pages: ArraySlice<Page>, _ now: Int) {
        guard now == round else { return }
        guard let page = pages.first else { return isLooking = false }
        DispatchQueue.main.async { [self] in
            guard now == round else { return }
            items += autoreleasepool { Self.items(on: page, of: Editor.shared.widget) }
            look(pages.dropFirst(), now)
        }
    }

    /// What someone works on comes first.
    static func pages(for widget: Widget?, first: UUID? = nil) -> [Page] {
        let parts = widget?.elements.map(\.id) ?? [], sorted = parts.filter { $0 == first } + parts.filter { $0 != first }
        func all(_ ids: [UUID]) -> [Page] { ids.flatMap { id in ElementPage.allCases.map { .part(id, $0) } } }
        return all(sorted.filter { $0 == first }) + (widget == nil ? [] : WidgetPage.allCases.map { .widget($0) }) + all(sorted.filter { $0 != first }) + [.app(.settings), .app(.look)]
    }

    static func items(on page: Page, of widget: Widget?) -> [Item] {
        let notes = SettingNotes(), view: AnyView, place: [String]
        switch page {
        case .app(let tab): (view, place) = (AppPages.page(tab), [tab.title])
        case .widget(let page):
            guard let widget else { return [] }
            (view, place) = (Inspector.page(widget, nil, page: page), [L("Whole widget"), page.title])
        case .part(let id, let page):
            guard let widget, let part = widget.elements.first(where: { $0.id == id }) else { return [] }
            (view, place) = (Inspector.page(widget, part, partPage: page), [part.label, page.title])
        }
        let host = NSHostingView(rootView: view.environment(\.settingSpot.notes, notes).frame(width: 560))
        host.frame = CGRect(x: 0, y: 0, width: 560, height: 3000)
        host.layoutSubtreeIfNeeded()
        let all = notes.order.compactMap { notes.all[$0] }
        return notes.order.compactMap { key in
            guard let note = notes.all[key] else { return nil }
            // A heading above a setting with the same name would be the same line twice.
            if note.more.isEmpty, all.contains(where: { $0.title == note.title && $0.group == note.title && $0.more.isEmpty && note.group != note.title }) { return nil }
            let path = (place + [note.group, note.moreTitle]).reduce(into: [String]()) { if !$1.isEmpty, $0.last != $1, $1 != note.title { $0.append($1) } }
            return Item(page: page, key: key, title: note.title, path: path.joined(separator: " › "), words: note.words + " " + (words[note.title] ?? ""), more: note.more)
        }
    }

    var results: [Item] { Self.results(query, in: items) }

    /// Every word has to be somewhere; the better the title fits, the higher.
    static func results(_ query: String, in items: [Item], most: Int = 40) -> [Item] {
        let words = plain(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        func rank(_ item: Item) -> Int? {
            let title = plain(item.title), more = plain(item.words), path = plain(item.path)
            guard words.allSatisfy({ title.contains($0) || more.contains($0) || path.contains($0) }) else { return nil }
            if title == words.joined(separator: " ") { return 0 }
            if words.allSatisfy(title.contains) { return title.hasPrefix(words[0]) ? 1 : 2 }
            if words.allSatisfy({ title.contains($0) || more.contains($0) }) { return 3 }
            return words.contains { title.contains($0) || more.contains($0) } ? 4 : 5
        }
        let ranked = items.enumerated().compactMap { index, item in rank(item).map { (rank: $0, index: index, item: item) } }
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.prefix(most).map(\.item)
    }

    /// Also "backup" and "back-up" are the same.
    private static func plain(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "-", with: "") }

    // MARK: Going there

    func move(_ by: Int) { chosen = min(max(chosen + by, 0), max(results.count - 1, 0)) }
    /// The arrows and Escape, also while someone types.
    func handle(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 125: move(1)
        case 126: move(-1)
        case 53: close()
        default: return false
        }
        return true
    }
    func goToChosen() { let all = results; if all.indices.contains(chosen) { go(to: all[chosen]) } }

    func go(to item: Item) {
        let editor = Editor.shared
        close()
        switch item.page {
        case .app(let tab): editor.tab = tab
        case .widget(let page):
            (editor.tab, editor.isEditing, editor.widgetPage) = (.widgets, true, page)
            editor.elementID = nil
        case .part(let id, let page):
            (editor.tab, editor.isEditing, editor.elementPage) = (.widgets, true, page)
            editor.elementID = id
        }
        if !item.more.isEmpty { editor.opened.insert(item.more) }
        // Empty first: the same one can be looked for twice.
        found = ""
        found = item.key
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if self?.found == item.key { self?.found = "" } }
    }

    // MARK: Other words

    /// How people may call it, in both languages. By the English title.
    static let otherWords: [String: String] = [
        "Size on desktop": "bigger smaller larger scale groter kleiner schaal formaat grootte",
        "Size": "bigger smaller larger letters text groter kleiner letters tekst formaat",
        "Width": "size bigger wider breder smaller formaat groter",
        "Height": "size bigger taller hoger lager formaat groter",
        "Rotation": "turn rotate angle tilt draaien kantelen schuin hoek",
        "Opacity": "transparent transparency see-through alpha doorzichtig transparant doorschijnend",
        "Opacity of everything": "transparent transparency see-through alpha doorzichtig transparant doorschijnend",
        "Glass": "blur transparent frosted doorzichtig wazig matglas",
        "Font": "letter typeface lettertype letters",
        "Letter thickness": "bold weight thin vet dik dun gewicht",
        "Italic": "slanted schuin schuingedrukt",
        "Colour": "color tint kleur verf",
        "Second colour": "color tint kleur accent",
        "Colours of its own": "color theme palette kleur thema",
        "Gradient": "fade second colour direction two colours verloop tweede kleur richting overgang",
        "Shadow": "depth strength size diepte sterkte schaduw slagschaduw",
        "Border": "outline line edge frame rand lijn kader omlijning",
        "Light edge": "border outline shine rand glans lijn",
        "Rounding": "corner radius round hoeken rond afronding",
        "Round corners": "radius rounding hoeken rond afronding",
        "Which corners": "corner radius rounding hoeken rond",
        "Shape": "square circle round vierkant cirkel rond zeshoek vorm",
        "Photo": "image picture wallpaper background afbeelding plaatje achtergrond",
        "Behind mountains or people": "depth layer in front diepte laag achter voorgrond",
        "Alignment": "align left right centre center links rechts midden uitlijnen",
        "From the left": "position place move x positie plek verplaatsen",
        "From the top": "position place move y positie plek verplaatsen",
        "Look": "style theme template match wallpaper surprise stijl thema sjabloon verras",
        "Click": "open app website link action openen knop actie",
        "When you click": "open app website link action openen knop actie",
        "Name": "rename title naam hernoemen titel",
        "Language": "dutch english translation taal nederlands engels vertaling",
        "Open at login": "start startup boot automatically opstarten automatisch inloggen aanzetten",
        "Icon in the menu bar": "menubar hide menubalk verbergen icoon",
        "Show widgets": "hide desktop verbergen bureaublad tonen uit aan",
        "City": "weather location place weer plaats locatie stad",
        "New versions": "update upgrade download bijwerken nieuwe",
        "Version": "update about over bijwerken",
        "Letters": "font typeface lettertype",
        "Effect": "stars snow animation sterren sneeuw bewegen",
        "Start with a theme": "dark light mode style donker licht stijl kleuren",
        "Background": "wallpaper colour window achtergrond kleur venster",
        "Your widgets and images": "files folder data finder bestanden map",
        "Everything in one file": "backup export save copy new mac reservekopie back-up bewaren exporteren nieuwe mac overzetten",
        "Put a backup back": "restore import recover new mac terugzetten herstellen importeren reservekopie back-up nieuwe mac",
        "Lock in place": "pin fix move accident slot vergrendelen vastzetten verschuiven",
        "How it works": "help tour explanation uitleg hulp rondleiding"
    ]
    private static var words: [String: String] { Dictionary(otherWords.map { (L($0.key), $0.value) }) { "\($0) \($1)" } }
}

/// The search field with what it finds, over the window.
struct FinderPanel: View {
    @ObservedObject var finder: Finder
    @ObservedObject var editor: Editor
    @Environment(\.style) private var style
    @FocusState private var isTyping: Bool

    var body: some View {
        let results = finder.results, isEmpty = finder.query.trimmingCharacters(in: .whitespaces).isEmpty
        ZStack(alignment: .top) {
            Color.black.opacity(0.25).contentShape(Rectangle()).onTapGesture { finder.close() }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField(L("Search settings"), text: $finder.query).textFieldStyle(.plain).font(.system(size: 16)).focused($isTyping)
                        .onSubmit { finder.goToChosen() }.onExitCommand { finder.close() }
                    Button { finder.close() } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.secondary) }
                        .buttonStyle(.plain).help(L("Close")).accessibilityLabel(L("Close"))
                }
                .padding(.horizontal, 14).frame(height: 46)
                Divider()
                if results.isEmpty { hint(isEmpty).padding(14) } else { list(results) }
            }
            .frame(width: 480)
            .background(style.shape().fill(Color(nsColor: .windowBackgroundColor)))
            .overlay(style.shape().strokeBorder(Color(nsColor: style.border), lineWidth: 1))
            .clipShape(style.shape()).shadow(color: .black.opacity(0.35), radius: 24, y: 8)
            .padding(.top, 62)
        }
        .onAppear { DispatchQueue.main.async { isTyping = true } }
    }

    private func hint(_ isEmpty: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(isEmpty ? L("For example: shadow, font, transparent or language") : finder.isLooking ? L("Searching…") : L("No setting found for “%@”", finder.query))
            Text(editor.widget.map { L("Searches the settings of “%@” and of Widiko.", $0.name) } ?? L("Click a widget first to search its settings too.")).foregroundColor(.secondary)
        }
        .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
    }

    private func list(_ results: [Finder.Item]) -> some View {
        ScrollViewReader { rows in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                        let isChosen = index == finder.chosen
                        Button { finder.go(to: item) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: icon(item.page)).frame(width: 18).foregroundColor(isChosen ? style.onAccent : .secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                    Text(item.path).font(.system(size: 11)).foregroundColor(isChosen ? style.onAccent.opacity(0.85) : .secondary).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer(minLength: 0)
                            }
                            .foregroundColor(isChosen ? style.onAccent : .primary)
                            .padding(.horizontal, 10).frame(height: 42)
                            .background(RoundedRectangle(cornerRadius: 7).fill(isChosen ? style.accentColor : .clear)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("\(item.title), \(item.path)").accessibilityAddTraits(isChosen ? .isSelected : [])
                    }
                }
                .padding(6)
            }
            .frame(height: min(Double(results.count) * 44 + 12, 364))
            .onChange(of: finder.chosen) { if results.indices.contains($0) { rows.scrollTo(results[$0].id) } }
        }
    }

    private func icon(_ page: Finder.Page) -> String {
        switch page {
        case .app(let tab): return tab == .look ? "paintbrush" : "gearshape"
        case .widget: return "square.dashed"
        case .part(let id, _): return editor.widget?.elements.first { $0.id == id }?.kind.icon ?? "square"
        }
    }
}
