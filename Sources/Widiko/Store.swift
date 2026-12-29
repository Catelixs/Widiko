import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers

enum AppInfo {
    static let name = "Widiko"
    static let bundleID = "io.github.catelixs.widiko"
    static let repository = "catelixs/Widiko"
    static var releasesPage: URL { URL(string: "https://github.com/\(repository)/releases/latest")! }
    /// True when it runs from the disk image, or from the hidden place macOS uses for downloads that were not moved yet.
    static var isRunningFromDownload: Bool { let path = Bundle.main.bundlePath; return path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") }
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// Tests set WIDIKO_HOME, so they never touch the user's own widgets.
    static let support: URL = {
        if let test = Hook.value("WIDIKO_HOME") { return URL(fileURLWithPath: test, isDirectory: true) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Widiko", isDirectory: true)
    }()
}

/// Holds all widgets, saves them, and remembers earlier versions for undo.
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var document = Document()
    @Published var message: String?
    private(set) var isFirstStart = false

    private let file: URL
    private var undoStack: [Document] = [], redoStack: [Document] = []
    private var lastGroup: String?, lastChange = Date.distantPast
    private lazy var saver = Saver(file) { [unowned self] in
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(document)
    } onProblem: { [weak self] in self?.message = L("Your widgets could not be saved: %@", $0.localizedDescription) }

    init(folder: URL = AppInfo.support) {
        file = folder.appendingPathComponent("widgets.json")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: file.path) else {
            isFirstStart = true
            return
        }
        do {
            Document.skipped = 0
            document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: file))
            // Made by a newer Widiko: keep the original, because saving may drop what we do not know.
            if document.schema > Document.currentSchema { Saver.keepCopy(of: file, "newer") }
            else if Document.skipped > 0, Saver.keepCopy(of: file) { saver.soon() }
            if Document.skipped > 0 { message = L("A part of your widgets could not be read and was left out. A copy of the file was kept.") }
            document.schema = Document.currentSchema
            Bundles.tidy(&document.widgets, from: [])
        } catch {
            NSLog("Widgets could not be read: %@ %d", (error as NSError).domain, (error as NSError).code)
            if Saver.keepCopy(of: file) { saver.soon() }
            message = L("Your widgets could not be read. A copy of the file was kept.")
        }
    }

    // MARK: Changing

    /// Changes with the same `group`, shortly after each other, are undone in one go.
    func change(group: String? = nil, within seconds: TimeInterval = 1, _ body: (inout Document) -> Void) {
        var new = document
        body(&new)
        Bundles.tidy(&new.widgets, from: document.widgets)
        guard new != document else { return }
        let continues = group != nil && group == lastGroup && Date().timeIntervalSince(lastChange) < seconds
        if !continues {
            undoStack.append(document)
            if undoStack.count > 100 { undoStack.removeFirst() }
        }
        redoStack.removeAll()
        lastGroup = group
        lastChange = Date()
        document = new
        saver.soon()
    }

    /// A change the app makes by itself, such as following the wallpaper: nothing to undo.
    func adapt(_ body: (inout Document) -> Void) {
        var new = document
        body(&new)
        Bundles.tidy(&new.widgets, from: document.widgets)
        guard new != document else { return }
        document = new
        saver.soon()
    }

    /// Gives this desktop, also in its earlier steps, the name it is kept under.
    func belongs(to id: UUID, unless known: Set<UUID>) {
        func mark(_ document: inout Document) { if document.desktop.map({ !known.contains($0) }) ?? true { document.desktop = id } }
        for index in undoStack.indices { mark(&undoStack[index]) }
        for index in redoStack.indices { mark(&redoStack[index]) }
        adapt(mark)
    }

    func changeWidget(_ id: UUID, group: String? = nil, within seconds: TimeInterval = 1, _ body: (inout Widget) -> Void) {
        change(group: group, within: seconds) { document in
            guard let index = document.widgets.firstIndex(where: { $0.id == id }) else { return }
            body(&document.widgets[index])
        }
    }

    func widget(_ id: UUID?) -> Widget? { document.widgets.first { $0.id == id } }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// What the app did itself (the first widgets) is not something to undo.
    func forgetHistory() {
        undoStack.removeAll()
        redoStack.removeAll()
    }

    func undo() { step(from: &undoStack, to: &redoStack) }
    func redo() { step(from: &redoStack, to: &undoStack) }

    private func step(from: inout [Document], to: inout [Document]) {
        guard let other = from.popLast() else { return }
        to.append(document)
        lastGroup = nil
        document = other
        saver.soon()
    }

    // MARK: Saving

    func saveNow() { saver.finish() }
}
