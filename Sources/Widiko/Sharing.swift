import AppKit
import UniformTypeIdentifiers

/// A `.widiko` file: one widget or a complete desktop, with its photos. What someone else made is never trusted:
/// photos are made again, numbers stay within reason, and buttons can only open apps, websites and the usual folders.
struct SharedFile: Codable {
    static let newest = 1, ending = "widiko"
    private static let largest = 300 << 20
    static var type: UTType { UTType(AppInfo.bundleID + ".desktop") ?? UTType(filenameExtension: ending) ?? .data }

    enum Problem: Error { case newer, unreadable, tooLarge }

    var format = SharedFile.newest
    var name = ""
    /// Only a widget, to add to the desktop that is there.
    var isWidget = false
    var theme = Theme()
    var followsWallpaper = false
    var widgets: [Widget] = []
    /// Of the screen it was made on, in points.
    var width = 0.0, height = 0.0
    var images: [String: Data] = [:]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = c.value(.format, format); name = c.value(.name, name); isWidget = c.value(.isWidget, isWidget); theme = c.value(.theme, theme); followsWallpaper = c.value(.followsWallpaper, followsWallpaper)
        widgets = try c.decode([Lenient<Widget>].self, forKey: .widgets).compactMap(\.value)
        width = c.value(.width, width); height = c.value(.height, height); images = c.value(.images, images)
    }

    // MARK: Making one

    init(_ desktop: SavedDesktop, isWidget: Bool = false, screens: [(key: String, size: CGSize)]) throws {
        (name, self.isWidget, theme, followsWallpaper) = (desktop.name, isWidget, desktop.theme, desktop.followsWallpaper)
        (width, height) = (Double(screens.first?.size.width ?? 0), Double(screens.first?.size.height ?? 0))
        // The number of a screen, not its name: that one belongs to this Mac.
        var known = screens.map(\.key)
        for widget in desktop.widgets where !widget.screen.isEmpty && !known.contains(widget.screen) { known.append(widget.screen) }
        widgets = desktop.widgets.map { widget in
            var new = widget.withSafeButtons()
            new.screen = isWidget ? "" : Self.screen(known.firstIndex(of: widget.screen) ?? 0)
            return new
        }
        var size = 0
        for name in Set(widgets.flatMap(\.images)) {
            guard let url = Images.url(name), let data = try? Data(contentsOf: url) else { continue }
            size += data.count
            if size > Self.largest * 2 / 3 { throw Problem.tooLarge }
            // Added before Widiko took out what a moving picture tells about its maker.
            images[name] = Images.isMoving(name) ? Moving.plain(data, url.pathExtension) ?? data : data
        }
    }

    private static func screen(_ index: Int) -> String { index == 0 ? "" : "screen \(index + 1)" }

    func data() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(self)
    }

    // MARK: Reading one

    static func read(_ url: URL) throws -> SharedFile {
        // A link says how long the link is, and reading a pipe or a device never ends.
        let url = url.resolvingSymlinksInPath()
        guard let facts = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), facts.isRegularFile == true, let size = facts.fileSize else { throw Problem.unreadable }
        guard size <= largest else { throw Problem.tooLarge }
        guard let data = try? Data(contentsOf: url) else { throw Problem.unreadable }
        return try read(data)
    }

    static func read(_ data: Data) throws -> SharedFile {
        guard try isWithinReason(data) else { throw Problem.tooLarge }
        guard var file = try? PropertyListDecoder().decode(SharedFile.self, from: data) else { throw Problem.unreadable }
        guard file.format <= newest else { throw Problem.newer }
        // Numbers that are no numbers cannot be written this way, so what comes back only has real ones.
        guard let plain = try? JSONEncoder().encode(file.widgets), let widgets = try? JSONDecoder().decode([Widget].self, from: plain), !widgets.isEmpty || !file.isWidget else { throw Problem.unreadable }
        file.widgets = widgets.prefix(200).map { $0.withSafeButtons().withinReason() }
        if file.isWidget { file.widgets = Array(file.widgets.prefix(1)) }
        file.name = file.name.components(separatedBy: .newlines).joined(separator: " ").short(60)
        return file
    }

    /// In these files a list can hold the same item a million times and still be tiny. Looking at it costs nothing, making
    /// a widget of every item would fill the memory of the Mac. So it is counted first.
    private static func isWithinReason(_ data: Data) throws -> Bool {
        guard let all = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else { throw Problem.unreadable }
        let widgets = all["widgets"] as? [Any] ?? []
        guard widgets.count <= 1000, (all["images"] as? [String: Any])?.count ?? 0 <= 2000 else { return false }
        var parts = 0, room = 1_000_000
        for widget in widgets {
            parts += ((widget as? [String: Any])?["elements"] as? [Any])?.count ?? 0
            guard parts <= 20_000 else { return false }
        }
        func count(_ item: Any, _ depth: Int) -> Bool {
            room -= 1
            guard room > 0, depth < 30 else { return false }
            if let list = item as? NSArray { return list.count < room && list.allSatisfy { count($0, depth + 1) } }
            if let table = item as? NSDictionary { return table.count < room && table.allValues.allSatisfy { count($0, depth + 1) } }
            return true
        }
        return count(all, 0)
    }

    /// Everything new: ids, names of photos, and a size that suits this screen. Takes a while with many photos.
    func unpacked(screens: [(key: String, size: CGSize)]) -> SavedDesktop {
        var names: [String: String] = [:]
        for name in Set(widgets.flatMap(\.images)) {
            guard let data = images[name] else { continue }
            autoreleasepool {
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("widiko-\(UUID()).\(name.hasSuffix(".gif") ? "gif" : "image")")
                defer { try? FileManager.default.removeItem(at: file) }
                if (try? data.write(to: file)) != nil, let new = Images.add(file, most: 40_000_000) { names[name] = new }
            }
        }
        let here = screens.first?.size ?? .zero, factor = width > 0 && height > 0 && here.width > 0 ? min(max(min(here.width / width, here.height / height), 0.4), 1.6) : 1
        var new = SavedDesktop(name: name)
        (new.theme, new.followsWallpaper) = (theme, followsWallpaper)
        new.widgets = widgets.copiedTogether().map { old in
            var widget = old
            for index in widget.elements.indices { widget.elements[index].photos = widget.elements[index].photos.compactMap { names[$0] } }
            widget.backdrop.image = names[widget.backdrop.image] ?? ""
            if !isWidget { widget.scale = min(max(widget.scale * factor, Widget.scales.lowerBound), Widget.scales.upperBound) }
            // A screen that is not here: then it is treated like one that is unplugged.
            if let index = screens.indices.first(where: { Self.screen($0) == widget.screen }) { widget.screen = screens[index].key }
            return widget
        }
        return new
    }
}

extension String {
    /// Not more letters than this. One letter can carry a million accents, so those are counted as well.
    func short(_ most: Int) -> String {
        let text = String(prefix(most)), parts = text.unicodeScalars
        guard let end = parts.index(parts.startIndex, offsetBy: most * 4 + 40, limitedBy: parts.endIndex), end < parts.endIndex else { return text }
        return String(parts[..<end])
    }
}

extension Widget {
    /// The names of all photos in it.
    var images: [String] { (elements.flatMap(\.photos) + [backdrop.image]).filter { !$0.isEmpty } }

    func withSafeButtons() -> Widget {
        var new = self
        if let click, !click.isSafeToShare { new.click = nil }
        // Someone else chooses the place first.
        new.isLocked = false
        // The calendars of this Mac mean nothing to someone else.
        for index in new.elements.indices { (new.elements[index].hiddenCalendars, new.elements[index].newList) = ([], "") }
        for index in new.elements.indices where new.elements[index].kind != .button || !new.elements[index].click.isSafeToShare { new.elements[index].target = "" }
        return new
    }

    /// No number so large that drawing it would take forever, or stop Widiko. For every widget that is read, also from the own file.
    func withPlainNumbers() -> Widget {
        var new = self
        for index in new.elements.indices {
            var part = new.elements[index]
            for path: WritableKeyPath<Element, Double> in [\.x, \.y, \.width, \.height] { part[keyPath: path] = min(max(part[keyPath: path], -4000), 4000) }
            for path: WritableKeyPath<Element, Double> in [\.fontSize, \.lineWidth, \.cornerRadius, \.shadowSize, \.spacing, \.lineSpacing, \.borderWidth, \.boxRadius, \.boxPadding, \.blur, \.rowSpace, \.swatchSize, \.iconSize, \.handWidth, \.rotation, \.angle] {
                part[keyPath: path] = min(max(part[keyPath: path], -1000), 1000)
            }
            (part.width, part.height) = (max(1, part.width), max(1, part.height))
            (part.blur, part.shadowSize) = (min(part.blur, 200), min(part.shadowSize, 200))
            new.elements[index] = part
        }
        for path: WritableKeyPath<Widget, Double> in [\.backdrop.cornerRadius, \.backdrop.borderWidth, \.backdrop.shadowSize, \.backdrop.imageBlur] { new[keyPath: path] = min(max(new[keyPath: path], 0), 500) }
        // The slider ends at 40.
        new.backdrop.shadowSize = min(new.backdrop.shadowSize, 100)
        (new.centerX, new.centerY) = (min(max(new.centerX, 0.01), 0.99), min(max(new.centerY, 0.01), 0.99))
        return new
    }

    /// From someone else: also not too many parts, and no endless texts.
    func withinReason() -> Widget {
        var new = self
        new.elements = new.elements.prefix(100).map { element in
            var part = element
            (part.text, part.before, part.after, part.pattern) = (part.text.short(5000), part.before.short(200), part.after.short(200), part.pattern.short(100))
            return part
        }
        new.name = new.name.short(60)
        return new
    }
}

extension Click {
    private static let folders: Set<String> = ["~", "~/Downloads", "~/Documents", "~/Desktop", "~/Pictures", "~/Music", "~/Movies", "/Applications"]

    /// Works on every Mac, says nothing about the one it was made on, and cannot run anything unexpected.
    var isSafeToShare: Bool {
        switch action {
        case .website: return website != nil && website?.user == nil && website?.password == nil
        case .file: return Self.folders.contains(target)
        case .app: return target.hasSuffix(".app") && !target.contains("/../") && ["/Applications/", "/System/Applications/"].contains(where: target.hasPrefix)
        case .matching: return target.isEmpty
        case .shortcut: return false
        }
    }
}

enum Sharing {
    private static var screens: [(key: String, size: CGSize)] { NSScreen.screens.map { ($0.key, $0.frame.size) } }

    static func share(_ widget: Widget, theme: Theme) {
        var desktop = SavedDesktop(name: widget.name)
        (desktop.widgets, desktop.theme) = ([widget], theme)
        // Alone, it has to bring its own colours.
        if widget.theme == nil { desktop.widgets[0].theme = theme }
        share(desktop, isWidget: true)
    }

    static func share(_ desktop: SavedDesktop, isWidget: Bool = false) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [SharedFile.type]
        panel.nameFieldStringValue = fileName(desktop.name) + "." + SharedFile.ending
        panel.message = L("The texts and photos in the widgets go along. Your notes, habits and saved colours do not, and neither do buttons for your own files and shortcuts.")
        panel.prompt = L("Save")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let screens = screens
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try SharedFile(desktop, isWidget: isWidget, screens: screens).data().write(to: url, options: .atomic) }
            DispatchQueue.main.async {
                switch result {
                case .success: NSWorkspace.shared.activateFileViewerSelecting([url])
                case .failure(SharedFile.Problem.tooLarge): Store.shared.message = L("These photos are too large to share together. Use fewer photos or a smaller GIF.")
                case let .failure(error): Store.shared.message = L("The file could not be saved: %@", error.localizedDescription)
                }
            }
        }
    }

    /// Never empty and never with a dot in front: the Finder would hide that file.
    static func fileName(_ name: String) -> String {
        let plain = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines))
        return plain.isEmpty ? AppInfo.name : plain
    }

    static func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [SharedFile.type]
        panel.prompt = L("Open")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url)
    }

    /// Files that wait for their turn: every one has its own question, and clicking twice asks only once.
    private static var waiting: [URL] = []
    private static let mostWaiting = 20

    static func open(_ url: URL) {
        guard !waiting.contains(url), waiting.count < mostWaiting else { return }
        waiting.append(url)
        if waiting.count == 1 { read(url) }
    }

    private static func next() {
        if !waiting.isEmpty { waiting.removeFirst() }
        if let url = waiting.first { read(url) }
    }

    private static func read(_ url: URL) {
        let screens = screens
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try SharedFile.read(url) }
            DispatchQueue.main.async {
                switch result {
                case let .success(file):
                    guard let shows = ask(file) else { return next() }
                    DispatchQueue.global(qos: .userInitiated).async {
                        let desktop = file.unpacked(screens: screens)
                        DispatchQueue.main.async { use(desktop, isWidget: file.isWidget, shows: shows); next() }
                    }
                case let .failure(problem):
                    switch problem as? SharedFile.Problem {
                    case .newer: Store.shared.message = L("This file was made with a newer Widiko. Update Widiko to open it.")
                    case .tooLarge: Store.shared.message = L("This file is too large.")
                    default: Store.shared.message = L("This is not a file from Widiko, or it is damaged.")
                    }
                    next()
                }
            }
        }
    }

    /// Nil when it should not be added; otherwise whether it should be shown right away.
    private static func ask(_ file: SharedFile) -> Bool? {
        let alert = NSAlert()
        let name = file.name.isEmpty ? L("My profile") : file.name
        alert.messageText = file.isWidget ? L("Add the widget “%@”?", name) : L("Add the profile “%@”?", name)
        alert.informativeText = file.isWidget ? L("It comes next to the widgets you have.") : L("The desktop you have now is kept, you find it under Profiles.")
        alert.addButton(withTitle: file.isWidget ? L("Add") : L("Add and show"))
        if !file.isWidget { alert.addButton(withTitle: L("Only add")) }
        alert.addButton(withTitle: L("Cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return true
        case .alertSecondButtonReturn: return file.isWidget ? nil : false
        default: return nil
        }
    }

    static func use(_ desktop: SavedDesktop, isWidget: Bool, shows: Bool) {
        let editor = Editor.shared
        if isWidget {
            guard let widget = desktop.widgets.first else { return }
            editor.add(widget)
            return editor.show()
        }
        Desktops.shared.add(desktop)
        if shows { Desktops.shared.show(desktop.id) }
        editor.show()
        editor.isChoosing = !shows
    }
}
