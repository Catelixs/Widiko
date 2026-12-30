import AppKit
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

/// Everything in one file, for a new Mac or for when something goes wrong: widgets, profiles, photos, notes, tasks, saved steps and settings.
/// First a line that says what it is, then a list of what is in it, and then the files themselves one after another.
/// Putting one back happens at the start of Widiko, before anything is read; what was there is kept, so there is a way back.
enum Backup {
    static let ending = "widikobackup"
    private static let mark = Data("WIDIKO-BACKUP\n".utf8), newest = 1
    static let lists = ["widgets.json", "desktops.json", "contents.json", "steps.json", "settings.json"], folders = ["Images", "Fronts"]
    private static let piece = 4 << 20, largestList = 200 << 20, mostFiles = 50_000, mostWidgets = 2_000, mostItems = 3_000_000

    enum Problem: Error { case unreadable, newer, noRoom, changed }

    struct Contents: Codable {
        struct Item: Codable { var name: String, size: Int, hash: String }
        var format = Backup.newest
        var date = Date()
        /// Only to know whether it comes from this Mac: a number that means nothing.
        var mac = ""
        /// Of that moment, the main one first.
        var screens: [String] = []
        var widgets = 0, profiles = 0, pictures = 0
        var files: [Item] = []
    }

    // MARK: Making one

    /// Reads what is saved in this folder. The lists at once, so they belong together; photos never change.
    static func make(from support: URL = AppInfo.support, to target: URL, screens: [String], widgets: Int, profiles: Int, date: Date = Date()) throws {
        let files = FileManager.default
        var contents = Contents(), small: [String: Data] = [:]
        (contents.date, contents.mac, contents.screens, contents.widgets, contents.profiles) = (date, macID(support), screens, widgets, profiles)
        for name in lists {
            let file = support.appendingPathComponent(name)
            guard files.fileExists(atPath: file.path) else { continue }
            let data = try Data(contentsOf: file)
            small[name] = data
            contents.files.append(.init(name: name, size: data.count, hash: hex(SHA256.hash(data: data))))
        }
        for folder in folders {
            for file in ((try? files.contentsOfDirectory(at: support.appendingPathComponent(folder), includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])) ?? []).sorted(by: { $0.path < $1.path }) {
                let name = folder + "/" + file.lastPathComponent
                guard isAllowed(name), let facts = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), facts.isRegularFile == true, let size = facts.fileSize else { continue }
                contents.files.append(.init(name: name, size: size, hash: try copy(file, size, to: nil)))
                if folder == "Images" { contents.pictures += 1 }
            }
        }
        // Next to its place, and only there when it is complete.
        let desk = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true), half = desk.appendingPathComponent(target.lastPathComponent)
        defer { try? files.removeItem(at: desk) }
        guard files.createFile(atPath: half.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let out = try FileHandle(forWritingTo: half)
        defer { try? out.close() }
        let list = try JSONEncoder().encode(contents)
        try out.write(contentsOf: mark + withUnsafeBytes(of: UInt32(list.count).bigEndian) { Data($0) } + list)
        for item in contents.files {
            if let data = small[item.name] { try out.write(contentsOf: data) } else {
                guard try copy(support.appendingPathComponent(item.name), item.size, to: out) == item.hash else { throw Problem.changed }
            }
        }
        try out.synchronize()
        _ = try files.replaceItemAt(target, withItemAt: half)
    }

    private static func hex<D: Digest>(_ digest: D) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    /// A bit at a time: a photo album does not have to fit in memory. Tells the hash of what it read.
    @discardableResult private static func copy(_ file: URL, _ size: Int, to out: FileHandle?) throws -> String {
        let from = try FileHandle(forReadingFrom: file)
        defer { try? from.close() }
        return try copy(from, size, to: out)
    }

    private static func copy(_ from: FileHandle, _ size: Int, to out: FileHandle?) throws -> String {
        var left = size, hash = SHA256()
        while left > 0 {
            try autoreleasepool {
                guard let data = try from.read(upToCount: min(left, piece)), !data.isEmpty else { throw Problem.unreadable }
                hash.update(data: data)
                try out?.write(contentsOf: data)
                left -= data.count
            }
        }
        return hex(hash.finalize())
    }

    // MARK: Reading one

    /// Only the files Widiko makes itself, and never outside its folder.
    static func isAllowed(_ name: String) -> Bool {
        if lists.contains(name) { return true }
        let parts = name.components(separatedBy: "/")
        return parts.count == 2 && folders.contains(parts[0]) && !parts[1].isEmpty && !parts[1].hasPrefix(".") && parts[1].utf8.count < 256 && !parts[1].unicodeScalars.contains { $0.value < 32 }
    }

    private static func open(_ url: URL) throws -> (FileHandle, Contents) {
        let url = url.resolvingSymlinksInPath()
        guard let facts = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), facts.isRegularFile == true, let whole = facts.fileSize, let file = try? FileHandle(forReadingFrom: url) else { throw Problem.unreadable }
        do {
            guard try file.read(upToCount: mark.count) == mark, let size = try file.read(upToCount: 4), size.count == 4 else { throw Problem.unreadable }
            let length = size.reduce(0) { $0 << 8 | Int($1) }
            guard length < 32 << 20, let list = try file.read(upToCount: length), list.count == length else { throw Problem.unreadable }
            struct Version: Decodable { var format: Int }
            guard let version = try? JSONDecoder().decode(Version.self, from: list) else { throw Problem.unreadable }
            guard version.format <= newest else { throw Problem.newer }
            guard let contents = try? JSONDecoder().decode(Contents.self, from: list) else { throw Problem.unreadable }
            let names = contents.files.map { $0.name.lowercased() }
            guard names.count <= mostFiles, Set(names).count == names.count, names.contains("widgets.json"),
                  contents.files.allSatisfy({ isAllowed($0.name) && $0.size >= 0 && $0.size <= whole && (!lists.contains($0.name) || $0.size <= largestList) }),
                  // Cut off, or something was added.
                  contents.files.reduce(mark.count + 4 + length, { $0 + $1.size }) == whole else { throw Problem.unreadable }
            return (file, contents)
        } catch {
            try? file.close()
            throw error
        }
    }

    static func read(_ url: URL) throws -> Contents {
        let (file, contents) = try open(url)
        try? file.close()
        return contents
    }

    /// Unpacks it next to what is there now. Nothing changes before the next start.
    static func prepare(_ url: URL, in support: URL = AppInfo.support, screens: [String]) throws {
        let (file, contents) = try open(url), files = FileManager.default, half = support.appendingPathComponent(Place.unpacking)
        defer { try? file.close() }
        try? files.removeItem(at: half)
        let needed = contents.files.reduce(0) { $0 + $1.size } + 100 << 20
        if let free = try? support.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, free > 0, free < Int64(needed) { throw Problem.noRoom }
        do {
            for folder in folders { try files.createDirectory(at: half.appendingPathComponent(folder), withIntermediateDirectories: true) }
            // From another Mac: what was on its screens comes on the ones that are here.
            let isStranger = contents.mac != macID(support) && Set(contents.screens).isDisjoint(with: screens)
            let swaps = isStranger ? zip(contents.screens, screens).filter { UUID(uuidString: $0) != nil && UUID(uuidString: $1) != nil } : []
            for item in contents.files {
                let target = half.appendingPathComponent(item.name)
                guard files.createFile(atPath: target.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
                let out = try FileHandle(forWritingTo: target)
                defer { try? out.close() }
                guard try copy(file, item.size, to: out) == item.hash else { throw Problem.unreadable }
                guard lists.contains(item.name) else { continue }
                guard var text = try? String(contentsOf: target, encoding: .utf8), let all = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { throw Problem.unreadable }
                // More than anyone makes: Widiko would hang at every start.
                var room = mostItems
                guard hasRoom(all, &room) else { throw Problem.unreadable }
                if item.name == "widgets.json" {
                    guard let widgets = all["widgets"] as? [Any], widgets.count <= mostWidgets else { throw Problem.unreadable }
                    guard all["schema"] as? Int ?? 1 <= Document.currentSchema else { throw Problem.newer }
                }
                for (old, new) in swaps { text = text.replacingOccurrences(of: old, with: new) }
                if !swaps.isEmpty { try Data(text.utf8).write(to: target, options: .atomic) }
            }
            try? files.removeItem(at: support.appendingPathComponent(Place.ready))
            try files.moveItem(at: half, to: support.appendingPathComponent(Place.ready))
        } catch {
            try? files.removeItem(at: half)
            throw error
        }
    }

    private static func hasRoom(_ item: Any, _ room: inout Int) -> Bool {
        room -= 1
        guard room > 0 else { return false }
        if let list = item as? [Any] { return list.allSatisfy { hasRoom($0, &room) } }
        if let table = item as? [String: Any] { return table.values.allSatisfy { hasRoom($0, &room) } }
        return true
    }

    /// Made on another Mac, or by someone else: its buttons may open anything.
    static func isStrange(_ contents: Contents, in support: URL = AppInfo.support) -> Bool { contents.mac != macID(support) }

    // MARK: Putting it back

    private enum Place { static let unpacking = "Unpacking", ready = "Restore", arriving = "Restoring", leaving = "Replacing", before = "Before restoring" }
    static let keptFor: TimeInterval = 30 * 86_400
    /// What the last start did, to tell it.
    private(set) static var result: Bool?
    /// It could not go on and not go back either: the next start tries again.
    private(set) static var isHalfway = false

    static func canGoBack(_ support: URL = AppInfo.support) -> Bool { FileManager.default.fileExists(atPath: support.appendingPathComponent(Place.before + "/widgets.json").path) }

    /// What was there before takes its place again, and what is there now is kept instead.
    static func goBack(in support: URL = AppInfo.support) throws {
        try? FileManager.default.removeItem(at: support.appendingPathComponent(Place.ready))
        try FileManager.default.moveItem(at: support.appendingPathComponent(Place.before), to: support.appendingPathComponent(Place.ready))
    }

    /// Before anything is read. Only moves within one folder, in an order that can go on after Widiko was stopped halfway:
    /// first everything old goes out, and only when that is done (the folder gets another name) everything new comes in.
    @discardableResult static func finish(in support: URL = AppInfo.support, now: Date = Date()) -> Bool? {
        let files = FileManager.default, all = lists + folders
        func place(_ name: String) -> URL { support.appendingPathComponent(name) }
        func exists(_ name: String) -> Bool { files.fileExists(atPath: place(name).path) }
        try? files.removeItem(at: place(Place.unpacking))
        if !exists(Place.ready), !exists(Place.arriving) {
            if let made = (try? place(Place.before).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, now.timeIntervalSince(made) > keptFor { try? files.removeItem(at: place(Place.before)) }
            return nil
        }
        let old = place(Place.leaving)
        do {
            if !exists(Place.arriving) {
                try files.createDirectory(at: old, withIntermediateDirectories: true)
                for name in all where exists(name) { try files.moveItem(at: place(name), to: old.appendingPathComponent(name)) }
                try files.moveItem(at: place(Place.ready), to: place(Place.arriving))
            }
            for name in all where exists(Place.arriving + "/" + name) {
                // Made after a start that could not finish this: it goes along with the old ones.
                if exists(name) {
                    try files.createDirectory(at: old, withIntermediateDirectories: true)
                    try files.moveItem(at: place(name), to: old.appendingPathComponent("\(UUID().uuidString) \(name)"))
                }
                try files.moveItem(at: place(Place.arriving + "/" + name), to: place(name))
            }
            try? files.removeItem(at: place(Place.arriving))
            if exists(Place.leaving) {
                try? files.removeItem(at: place(Place.before))
                try? files.moveItem(at: old, to: place(Place.before))
                try? files.setAttributes([.modificationDate: now], ofItemAtPath: place(Place.before).path)
            }
            result = true
        } catch {
            NSLog("Backup could not be put back: %@ %d", (error as NSError).domain, (error as NSError).code)
            // Already on the way in: what is new goes out again. Stopped here, the next start still knows where it was.
            if exists(Place.arriving) {
                for name in all where exists(name) && !exists(Place.arriving + "/" + name) { try? files.moveItem(at: place(name), to: place(Place.arriving + "/" + name)) }
                if !all.contains(where: exists) { try? files.moveItem(at: place(Place.arriving), to: place(Place.ready)) }
            }
            isHalfway = exists(Place.arriving)
            // All of the old comes back.
            if !isHalfway {
                for name in all where !exists(name) { try? files.moveItem(at: old.appendingPathComponent(name), to: place(name)) }
                // Another name first: half of it must never be put back.
                try? files.moveItem(at: place(Place.ready), to: place(Place.unpacking))
                try? files.removeItem(at: place(Place.unpacking))
                if ((try? files.contentsOfDirectory(atPath: old.path)) ?? []).isEmpty { try? files.removeItem(at: old) }
            }
            result = false
        }
        return result
    }

    /// Made once, only in this folder, and never in a backup.
    private static func macID(_ support: URL) -> String {
        let file = support.appendingPathComponent("this-mac")
        if let known = try? String(contentsOf: file, encoding: .utf8), UUID(uuidString: known) != nil { return known }
        let new = UUID().uuidString
        try? new.write(to: file, atomically: true, encoding: .utf8)
        return new
    }
}

/// The buttons for it, and what they say.
final class Backups: ObservableObject {
    static let shared = Backups()
    @Published private(set) var isBusy = false
    @Published private(set) var canGoBack = Backup.canGoBack()
    private var type: UTType { UTType(filenameExtension: Backup.ending) ?? .data }

    static func say(_ problem: Error) -> String {
        switch problem as? Backup.Problem {
        case .newer: return L("This backup was made with a newer Widiko. Update Widiko first.")
        case .noRoom: return L("There is not enough free space on your Mac for this backup.")
        case .unreadable: return L("This is not a backup of Widiko, or the file is damaged. Nothing was changed.")
        case .changed: return L("Something changed while the backup was made. Try it again.")
        case nil: return L("The file could not be saved: %@", problem.localizedDescription)
        }
    }

    static func count(_ contents: Backup.Contents) -> String {
        [contents.widgets == 1 ? L("1 widget") : L("%d widgets", contents.widgets), contents.profiles == 0 ? nil : contents.profiles == 1 ? L("1 profile") : L("%d profiles", contents.profiles),
         contents.pictures == 0 ? nil : contents.pictures == 1 ? L("1 photo") : L("%d photos", contents.pictures)].compactMap { $0 }.joined(separator: ", ")
    }

    /// Everything that waits is written first.
    private func save() {
        Editor.shared.finishFront()
        Desktops.shared.saveNow()
        Store.shared.saveNow(); Live.shared.saveNow(); SavedSteps.shared.saveNow(); AppSettings.shared.saveNow()
    }

    func make() {
        let panel = NSSavePanel(), day = DateFormatter()
        (day.locale, day.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd")
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = "Widiko \(day.string(from: Date())).\(Backup.ending)"
        panel.message = L("Also your notes and tasks are in this file. It is for you alone; to give someone a widget, use Share.")
        panel.prompt = L("Save")
        guard !isBusy, panel.runModal() == .OK, let url = panel.url else { return }
        save()
        isBusy = true
        let screens = NSScreen.screens.map(\.key), desktops = Desktops.shared, widgets = Set((Store.shared.document.widgets + desktops.all.flatMap { desktops.content(of: $0).widgets }).map(\.id)).count, profiles = desktops.all.count
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Backup.make(to: url, screens: screens, widgets: widgets, profiles: profiles) }
            DispatchQueue.main.async {
                self.isBusy = false
                switch result {
                case .success: NSWorkspace.shared.activateFileViewerSelecting([url])
                case let .failure(problem): Store.shared.message = Self.say(problem)
                }
            }
        }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [type]
        panel.prompt = L("Choose")
        guard !isBusy, panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let contents = try Backup.read(url), alert = NSAlert()
            alert.messageText = L("Put back the backup of %@?", DateFormatter.localizedString(from: contents.date, dateStyle: .long, timeStyle: .short))
            alert.informativeText = Self.count(contents) + ".\n\n" + (Backup.isStrange(contents) ? L("This backup was not made on this Mac. Only put it back when it is your own: its buttons can open anything.") + "\n\n" : "") + L("It takes the place of everything you have in Widiko now. That is kept for 30 days, so you can go back. Widiko opens again by itself.")
            alert.addButton(withTitle: L("Put back"))
            alert.addButton(withTitle: L("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        } catch { return Store.shared.message = Self.say(error) }
        isBusy = true
        let screens = NSScreen.screens.map(\.key)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Backup.prepare(url, screens: screens) }
            DispatchQueue.main.async {
                self.isBusy = false
                switch result {
                case .success: self.restart()
                case let .failure(problem): Store.shared.message = Self.say(problem)
                }
            }
        }
    }

    func goBack() {
        let alert = NSAlert()
        alert.messageText = L("Go back to how it was before?")
        alert.informativeText = L("What you have now is kept instead, so you can change your mind. Widiko opens again by itself.")
        alert.addButton(withTitle: L("Go back"))
        alert.addButton(withTitle: L("Cancel"))
        guard !isBusy, alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try Backup.goBack()
            restart()
        } catch { Store.shared.message = Self.say(error) }
    }

    private func restart() {
        // A test has its own folder, and a new start would show the real one.
        if Hook.value("WIDIKO_HOME") == nil { Updater.reopenAfterQuit(withWindow: true) }
        NSApp.terminate(nil)
    }
}

struct BackupSettings: View {
    @ObservedObject private var backups = Backups.shared

    var body: some View {
        SettingsGroup(L("Backup")) {
            Row(L("Everything in one file")) {
                HStack(spacing: 8) {
                    if backups.isBusy { ProgressView().controlSize(.small) }
                    Button(L("Make a backup…")) { backups.make() }.disabled(backups.isBusy)
                }
            }
            Row(L("Put a backup back")) { Button(L("Choose…")) { backups.choose() }.disabled(backups.isBusy) }
            if backups.canGoBack { Row(L("How it was before the last backup")) { Button(L("Go back…")) { backups.goBack() }.disabled(backups.isBusy) } }
            Text(L("Your widgets, profiles, photos, notes, tasks and settings. Handy for a new Mac, or to try something big.")).font(.system(size: 12)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
