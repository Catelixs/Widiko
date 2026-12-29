import AppKit
import CryptoKit
import SwiftUI

/// Looks on GitHub for a newer version, at most once a day, and installs it
/// when you ask for it. Nothing about the user or the Mac is sent.
enum Updater {
    struct Release: Equatable {
        let version: String
        let download: URL
        /// SHA-256 of the disk image, as GitHub calculated it.
        let digest: String
    }
    enum Result { case newer(Release), upToDate, failed }
    struct Problem: Error, Equatable {
        let text: String
        /// Not signed by the maker of Widiko.
        static let stranger = Problem(text: "signature")
    }
    private static let lastCheckKey = "lastUpdateCheck"

    /// Only updates that the maker signed, with the certificate of `Scripts/build-app.sh`. Someone who takes over the GitHub account does not have it.
    /// To move to another certificate: first a version, signed with this one, that also accepts the new one ("… or certificate leaf = H…").
    static let maker = "identifier \"\(AppInfo.bundleID)\" and certificate leaf = H\"e3d12cf853b529a214309ec7a9113d3fb3a7d3b7\""

    /// Complete, unchanged, and from the maker.
    static func isGenuine(_ app: URL) -> Bool { (try? run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "--all-architectures", "-R=\(maker)", app.path])) != nil }

    private static var latest: URL {
        #if DEBUG
        if let test = Hook.value("WIDIKO_UPDATE_TEST").flatMap(URL.init) { return test }
        #endif
        return URL(string: "https://api.github.com/repos/\(AppInfo.repository)/releases/latest")!
    }

    // MARK: - Checking

    /// Whether it is time to look again.
    static var isDue: Bool {
        let last = UserDefaults.standard.object(forKey: lastCheckKey) as? Date ?? .distantPast
        return Bundle.main.bundleIdentifier == AppInfo.bundleID && (Date().timeIntervalSince(last) > 86_400 || Date() < last)
    }

    static func check(_ completion: @escaping (Result) -> Void) {
        var request = URLRequest(url: latest, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Widiko", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode, release = status == 200 ? data.flatMap(release) : nil
            DispatchQueue.main.async {
                // Nothing was published yet.
                guard release != nil || status == 404 else { return completion(.failed) }
                UserDefaults.standard.set(Date(), forKey: lastCheckKey)
                completion(release.map { isNewer($0.version, than: AppInfo.version) ? .newer($0) : .upToDate } ?? .upToDate)
            }
        }.resume()
    }

    /// Widiko is about 10 MB; far more than that is something else.
    private static let largest = 200 << 20

    /// Nothing but the releases of Widiko itself.
    static func isOurs(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "github.com" && url.user == nil && url.port == nil && !url.path.contains("..") && url.path.lowercased().hasPrefix("/\(AppInfo.repository)/releases/download/".lowercased())
    }

    static func release(from answer: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: answer) as? [String: Any], let tag = json["tag_name"] as? String,
              let file = (json["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == "Widiko.dmg" }),
              let url = (file["browser_download_url"] as? String).flatMap(URL.init), isOurs(url) || latest.scheme == "http", file["size"] as? Int ?? 0 <= largest,
              let digest = file["digest"] as? String, digest.hasPrefix("sha256:"),
              tag.range(of: "^[vV]?[0-9]{1,4}(\\.[0-9]{1,4}){0,3}\\z", options: .regularExpression) != nil else { return nil }
        return Release(version: tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")), download: url, digest: String(digest.dropFirst(7)))
    }

    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    // MARK: - Installing

    /// False when the app cannot replace itself: it runs from the disk image, or
    /// is in a folder that belongs to someone else.
    static var canInstall: Bool {
        !AppInfo.isRunningFromDownload && Bundle.main.bundlePath.hasSuffix(".app")
            && FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
    }

    /// Puts the new version in place of this one. The current app stays as it is
    /// until the new one has been checked completely.
    static func install(_ release: Release) async throws {
        let files = FileManager.default, app = Bundle.main.bundleURL
        let work = files.temporaryDirectory.appendingPathComponent("Widiko-Update-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }

        let image = work.appendingPathComponent("Widiko.dmg")
        let (download, response) = try await URLSession.shared.download(from: release.download)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem(text: "download") }
        try files.moveItem(at: download, to: image)
        guard let size = try image.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= largest else { throw Problem(text: "size") }
        let hash = SHA256.hash(data: try Data(contentsOf: image, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard hash == release.digest.lowercased() else { throw Problem(text: "digest") }

        let disk = work.appendingPathComponent("disk", isDirectory: true)
        try run("/usr/bin/hdiutil", ["attach", image.path, "-nobrowse", "-readonly", "-noautoopen", "-quiet", "-mountpoint", disk.path])
        defer { try? run("/usr/bin/hdiutil", ["detach", disk.path, "-force", "-quiet"]) }
        // On the same disk as the app, so putting it in place is one step.
        let near = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: near) }
        let new = near.appendingPathComponent("Widiko.app")
        // The app itself, not a link to something else on this Mac.
        guard try disk.appendingPathComponent("Widiko.app").resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]).isSymbolicLink != true else { throw Problem(text: "link") }
        try run("/usr/bin/ditto", [disk.appendingPathComponent("Widiko.app").path, new.path])
        guard isGenuine(new) else { throw Problem.stranger }
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == AppInfo.bundleID,
              info?["CFBundleShortVersionString"] as? String == release.version else { throw Problem(text: "contents") }
        _ = try files.replaceItemAt(app, withItemAt: new)
    }

    /// What stayed behind when the Mac or Widiko stopped halfway: an update, a photo that was being read, or a file that was being saved.
    static func tidy(_ folder: URL = FileManager.default.temporaryDirectory, olderThan age: TimeInterval = 86_400) {
        let files = FileManager.default
        for file in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let name = file.lastPathComponent, isUpdate = name.hasPrefix("Widiko-Update-")
            guard isUpdate || name.hasPrefix("widiko-cover-") || name.range(of: "^[a-z]+\\.json\\.sb-[A-Za-z0-9-]+\\z", options: .regularExpression) != nil || name.range(of: "^widiko-[0-9A-F-]{36}\\.(gif|image)\\z", options: .regularExpression) != nil,
                  let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, Date().timeIntervalSince(date) > age else { continue }
            let disk = file.appendingPathComponent("disk")
            if isUpdate, files.fileExists(atPath: disk.path) { try? run("/usr/bin/hdiutil", ["detach", disk.path, "-force", "-quiet"]) }
            try? files.removeItem(at: file)
        }
    }

    /// Opens the new version as soon as this one has stopped.
    static func reopenAfterQuit(withWindow: Bool) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.2; done; if [ \"$2\" = 1 ]; then open \"$1\" --args --window; else open -g \"$1\" --args --background; fi",
                             "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundlePath, withWindow ? "1" : "0"]
        try? process.run()
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Problem(text: tool) }
    }
}

/// What the window and the menu show about new versions.
final class Updates: ObservableObject {
    static let shared = Updates()
    enum State: Equatable { case unknown, checking, latest, failed, offline, available(Updater.Release), installing }

    @Published private(set) var state = State.unknown
    private var timer: Timer?
    private var asked = Date.distantPast

    var available: Updater.Release? { if case let .available(release) = state { return release } else { return nil } }

    func start() {
        checkQuietly()
        // The app often stays open for weeks.
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.checkQuietly() }
        timer?.tolerance = 600
    }

    private func checkQuietly() {
        guard AppSettings.shared.values.checksForUpdates, Updater.isDue, Hook.value("WIDIKO_HOME") == nil else { return }
        Updater.check { [weak self] in if case let .newer(release) = $0, self?.state != .installing { self?.state = .available(release) } }
    }

    func check() {
        guard state != .checking, state != .installing else { return }
        guard NuvikoOnline.shared.isOnline else { return state = .offline }
        // GitHub only answers so many questions an hour: a minute later there is nothing new.
        guard state == .failed || state == .offline || abs(asked.timeIntervalSinceNow) > 60 else { return }
        guard abs(asked.timeIntervalSinceNow) > 3 else { return }
        asked = Date()
        state = .checking
        Updater.check { [weak self] in
            // Someone started the update meanwhile.
            guard self?.state == .checking else { return }
            switch $0 {
            case .newer(let release): self?.state = .available(release)
            case .upToDate: self?.state = .latest
            case .failed: self?.state = NuvikoOnline.shared.isOnline ? .failed : .offline
            }
        }
    }

    func install(_ release: Updater.Release) {
        guard state != .installing else { return }
        guard Updater.canInstall else { NSWorkspace.shared.open(AppInfo.releasesPage); return }
        state = .installing
        Task.detached(priority: .userInitiated) { [weak self] in
            var problem: Error?
            do { try await Updater.install(release) } catch {
                // Without paths: they contain the name of the user.
                NSLog("Update failed: %@", (error as? Updater.Problem)?.text ?? "\((error as NSError).domain) \((error as NSError).code)")
                problem = error
            }
            await self?.installed(release, problem)
        }
    }

    @MainActor private func installed(_ release: Updater.Release, _ problem: Error?) {
        if let problem {
            state = .available(release)
            // Then downloading it by hand is just as unsafe: do not send anyone there.
            if problem as? Updater.Problem == .stranger { return Store.shared.message = L("This update is not signed by the maker of Widiko, so it was not installed.") }
            // The settings say why, and a website would not open either.
            guard NuvikoOnline.shared.isOnline else { return }
            Store.shared.message = L("The update did not work; you can download it yourself.")
            NSWorkspace.shared.open(AppInfo.releasesPage)
            return
        }
        // A test has its own widgets, and a new start would show the real ones.
        if Hook.value("WIDIKO_HOME") == nil { Updater.reopenAfterQuit(withWindow: NSApp.activationPolicy() == .regular) }
        NSApp.terminate(nil)
    }
}

/// The version, and what can be done about it, in the settings.
struct UpdateSettings: View {
    @ObservedObject private var updates = Updates.shared
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var online = NuvikoOnline.shared

    var body: some View {
        Row(L("Version")) {
            HStack(spacing: 8) {
                switch updates.state {
                case .unknown, .offline: EmptyView()
                case .checking: Text(L("Checking…"))
                case .latest: Label(L("You have the latest version"), systemImage: "checkmark.circle.fill")
                case .failed: Text(L("Could not check. Are you online?"))
                case .available(let release): Text(L("Version %@ is available", release.version))
                case .installing: ProgressView().controlSize(.small); Text(L("Installing…"))
                }
                Text("\(AppInfo.version) Beta")
            }
            .foregroundColor(.secondary)
        }
        Row(L("New versions")) {
            if let release = updates.available {
                Button(Updater.canInstall ? L("Update now") : L("Go to download")) { updates.install(release) }.buttonStyle(.borderedProminent).disabled(!online.isOnline)
            } else {
                Button(L("Check now")) { updates.check() }.disabled(updates.state == .checking || updates.state == .installing)
            }
        }
        if updates.state == .offline || updates.available != nil { OfflineNotice(.updates, dutch: L("language code") == "nl") }
        SwitchRow(L("Check once a day"), Binding(get: { settings.values.checksForUpdates }, set: { on in settings.change { $0.checksForUpdates = on } }))
        Text(L("Widiko then asks GitHub for the newest version. Nothing about you or your widgets is sent.")).font(.system(size: 12)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
