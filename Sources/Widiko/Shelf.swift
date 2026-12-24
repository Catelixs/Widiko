import AppKit
import SwiftUI

// Files and copied texts, close at hand on the desktop.

// MARK: - Files

/// A file that was put on a widget. Only where it is: the file itself stays in its own folder.
struct ShelfItem: Codable, Equatable, Identifiable {
    var path: String
    /// Finds it again after it was moved or got another name.
    var mark: Data?
    var id: String { path }

    init(_ url: URL) { (path, mark) = (url.path, try? url.bookmarkData(options: .minimalBookmark)) }

    var exists: Bool { FileManager.default.fileExists(atPath: path) }
    var name: String { FileManager.default.displayName(atPath: path) }

    /// Where it is now.
    var found: URL? {
        if exists { return URL(fileURLWithPath: path) }
        var isOld = false
        guard let mark, let url = try? URL(resolvingBookmarkData: mark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isOld), FileManager.default.fileExists(atPath: url.path), !url.path.contains("/.Trash/") else { return nil }
        return url
    }
}

extension Live {
    static let mostFiles = 60

    func files(_ id: UUID) -> [ShelfItem] { contents.files[id.uuidString] ?? [] }

    func put(_ urls: [URL], _ id: UUID) {
        var known = Set(files(id).map(\.path))
        // Of a thousand files at once, only those that fit are looked up.
        let old = files(id), new = urls.filter { $0.isFileURL && known.insert($0.path).inserted }.suffix(Self.mostFiles).map(ShelfItem.init)
        guard !new.isEmpty else { return }
        setFiles(Array((old + new).suffix(Self.mostFiles)), id)
    }

    func take(_ item: ShelfItem, _ id: UUID) { setFiles(files(id).filter { $0.path != item.path }, id) }

    /// The new place of files that were moved.
    func findFiles(_ id: UUID) {
        var seen = Set<String>()
        let old = files(id), new = old.map { item in item.exists ? item : item.found.map(ShelfItem.init) ?? item }.filter { seen.insert($0.path).inserted }
        if new != old { setFiles(new, id) }
    }
}

struct ShelfView: View {
    @ObservedObject var live: Live
    let element: Element
    let color: Color, color2: Color
    let k: Double
    let stage: Stage
    @Local private var isTarget = false

    private static let samples = [("Plan.pdf", "doc.richtext.fill"), ("Photos", "folder.fill"), ("Budget", "tablecells.fill"), ("Notes", "doc.text.fill"), ("Music", "music.note"), ("Film", "film.fill"), ("Travel", "map.fill"), ("Ideas", "lightbulb.fill")]

    var body: some View {
        // Only the one on the desktop takes files.
        if stage == .desktop {
            content.contentShape(Rectangle())
                .dropDestination(for: URL.self) { urls, _ in
                    guard urls.contains(where: \.isFileURL) else { return false }
                    live.put(urls, element.id)
                    return true
                } isTargeted: { isTarget = $0 }
                .onAppear { live.findFiles(element.id) }
        } else { content }
    }

    private var content: some View {
        let items = stage == .sample ? [] : live.files(element.id), size = element.fontSize * k
        return GeometryReader { space in
            let icon = size * 3 * element.iconSize, cell = CGSize(width: max(icon * 1.25, element.showsTitle ? size * 5.4 : 0), height: icon + (element.showsTitle ? size * 1.7 : 0)), gap = size * 0.5
            let columns = max(1, Int((space.size.width + gap) / (cell.width + gap))), rows = max(1, Int((space.size.height + gap) / (cell.height + gap))), room = columns * rows
            let wide = (space.size.width - Double(columns - 1) * gap) / Double(columns)
            if stage != .sample, items.isEmpty {
                RoundedRectangle(cornerRadius: size, style: .continuous).strokeBorder(color2.opacity(isTarget ? 1 : 0.6), style: StrokeStyle(lineWidth: max(1, 1.5 * k), dash: [6 * k, 5 * k]))
                    .overlay(VStack(spacing: size * 0.4) {
                        Image(systemName: "tray.and.arrow.down").font(.system(size: size * 1.6)).foregroundColor(color2)
                        Text(L("Drop files here")).font(Fonts.font(element, k)).foregroundColor(color).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                    }.padding(size * 0.5))
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(wide), spacing: gap), count: columns), alignment: .leading, spacing: gap) {
                    if stage == .sample {
                        ForEach(Self.samples.prefix(room), id: \.0) { name, symbol in
                            tile(L(name), icon, cell.height) { Image(systemName: symbol).resizable().scaledToFit().padding(icon * 0.12).foregroundColor(color2) }
                        }
                    } else {
                        // When there is no room for all of them, the newest are shown.
                        ForEach(items.suffix(room)) { item in file(item, icon, cell.height) }
                    }
                }
                .background(RoundedRectangle(cornerRadius: size * 0.7).fill(color2.opacity(isTarget ? 0.25 : 0)).padding(-size * 0.3))
            }
        }
    }

    private func tile<Picture: View>(_ name: String, _ icon: Double, _ height: Double, @ViewBuilder _ picture: () -> Picture) -> some View {
        VStack(spacing: element.fontSize * 0.2 * k) {
            picture().frame(width: icon, height: icon)
            if element.showsTitle { Text(name).font(Fonts.font(element, k)).foregroundColor(color).lineLimit(1).truncationMode(.middle) }
        }
        .frame(maxWidth: .infinity).frame(height: height)
    }

    private func file(_ item: ShelfItem, _ icon: Double, _ height: Double) -> some View {
        let exists = item.exists
        return tile(item.name, icon, height) {
            if exists { Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable().interpolation(.high).scaledToFit() } else { Image(systemName: "questionmark.folder").resizable().scaledToFit().padding(icon * 0.15).foregroundColor(color.opacity(0.5)) }
        }
        .opacity(exists ? 1 : 0.6).contentShape(Rectangle())
        .onTapGesture { use(item) { NSWorkspace.shared.open($0) } }
        .onDrag { item.found.flatMap(NSItemProvider.init(contentsOf:)) ?? NSItemProvider() }
        .contextMenu {
            Button(L("Open")) { use(item) { NSWorkspace.shared.open($0) } }
            Button(L("Show in Finder")) { use(item) { NSWorkspace.shared.activateFileViewerSelecting([$0]); return true } }
            Divider()
            Button(L("Take off this widget")) { live.take(item, element.id) }
        }
        .help(exists ? item.name : L("This file is gone")).accessibilityLabel(item.name).accessibilityAddTraits(.isButton)
    }

    private func use(_ item: ShelfItem, _ body: (URL) -> Bool) {
        guard let url = item.found, body(url) else { return NSSound.beep() }
        if !item.exists { live.findFiles(element.id) }
    }
}

// MARK: - Copied texts

/// The last texts that were copied. Only in memory and only while there is a widget for it; what a password app marks as secret is left out.
final class Clipboard: ObservableObject {
    static let shared = Clipboard()
    static let most = 30

    @Published private(set) var texts: [String] = []
    private let board: NSPasteboard
    private var count = 0
    private var timer: Timer?

    init(_ board: NSPasteboard = .general) { self.board = board }

    private static let secret: Set<String> = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword", "com.typeit4me.clipping", "de.petermaurer.TransientPasteboardType"]

    /// Newer versions of macOS ask at every look, unless the user always allows it. Then only a click looks.
    var isAutomatic: Bool {
        if #available(macOS 26, *) { return board.accessBehavior == .alwaysAllow }
        return true
    }

    private var isActive = false

    /// `sleeps`: the screen is off, so nobody copies anything. The list stays.
    func setActive(_ on: Bool, sleeps: Bool = false) {
        if on != isActive {
            isActive = on
            // What was copied before the widget was there is not its business.
            if on { count = board.changeCount } else { texts = [] }
        }
        guard (on && !sleeps) != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        if on, !sleeps { startTimer() }
    }

    /// Without permission there is nothing to look at: then only now and then, to notice when it was given.
    private var pause: Double { isAutomatic ? 1 : 10 }

    private func startTimer() {
        timer?.invalidate()
        let new = Timer(timeInterval: pause, repeats: true) { [weak self] timer in
            guard let self else { return }
            self.look()
            if timer.timeInterval != self.pause { self.startTimer() }
        }
        new.tolerance = pause * 0.4
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }

    /// Only a number is compared, so this costs nothing until something is copied.
    func look() {
        guard board.changeCount != count, isAutomatic else { return }
        read()
    }

    func read() {
        count = board.changeCount
        guard let types = board.types, !types.contains(where: { Self.secret.contains($0.rawValue) }), types.contains(.string),
              let text = board.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf16.count <= 50_000 else { return }
        texts = Array(([text] + texts.filter { $0 != text }).prefix(Self.most))
    }

    func copy(_ text: String) {
        board.clearContents()
        board.setString(text, forType: .string)
        count = board.changeCount
        texts = Array(([text] + texts.filter { $0 != text }).prefix(Self.most))
    }

    func remove(_ text: String) { texts.removeAll { $0 == text } }
    func clear() { texts = [] }
}

struct ClipboardView: View {
    @ObservedObject var clipboard: Clipboard
    let element: Element
    let color: Color, color2: Color, soft: Color
    let k: Double
    let sample: Bool
    @Local private var copied: String?

    var body: some View {
        let texts = sample ? [L("See you at eight!"), "github.com/catelixs/Widiko", L("Milk, bread, apples"), "#4FD1D9", L("Make today a good day."), "1600 × 900", "hello@example.com", L("One step at a time.")] : clipboard.texts
        let size = element.fontSize * k, row = size * 1.9 * element.rowSpace, room = max(1, Int(element.height * k / row) - 1)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: size * 0.5) {
                Text(L("Copied")).font(Fonts.font(element, k, bolder: true)).foregroundColor(color2)
                Spacer(minLength: 0)
                if !sample, !clipboard.isAutomatic { button("plus", L("Add what I copied")) { clipboard.read() } }
                if !texts.isEmpty { button("trash", L("Clear the list")) { clipboard.clear() } }
            }
            .frame(height: row)
            if texts.isEmpty {
                Text(clipboard.isAutomatic ? L("What you copy appears here.") : L("Copy something and click +. For always: System Settings, Privacy, Paste from other apps.")).font(Fonts.font(element, k)).foregroundColor(soft).minimumScaleFactor(0.6)
            }
            ForEach(texts.prefix(room), id: \.self) { text in
                Button { use(text) } label: {
                    HStack(spacing: size * 0.5) {
                        Image(systemName: copied == text ? "checkmark" : "doc.on.doc").font(.system(size: size * 0.8)).foregroundColor(color2).frame(width: size * 1.2)
                        Text(text.prefix(200).components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")).font(Fonts.font(element, k)).foregroundColor(color).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(height: row)
                }
                .buttonStyle(Pressed()).contextMenu { Button(L("Remove")) { clipboard.remove(text) } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).clipped()
    }

    private func button(_ icon: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: element.fontSize * 0.85 * k, weight: .semibold)).foregroundColor(soft).frame(width: element.fontSize * 1.7 * k, height: element.fontSize * 1.7 * k) }
            .buttonStyle(Pressed()).help(title).accessibilityLabel(title)
    }

    private func use(_ text: String) {
        clipboard.copy(text)
        copied = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if copied == text { copied = nil } }
    }
}
