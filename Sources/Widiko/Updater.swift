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
    private struct Problem: Error { let text: String }
    private static let lastCheckKey = "lastUpdateCheck"

    private static var latest: URL {
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["WIDIKO_UPDATE_TEST"].flatMap(URL.init) { return test }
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

    static func release(from answer: Data) -> Release? {
        guard let json = try? JSONSerialization.jsonObject(with: answer) as? [String: Any], let tag = json["tag_name"] as? String,
              let file = (json["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == "Widiko.dmg" }),
              let url = (file["browser_download_url"] as? String).flatMap(URL.init), url.scheme == "https" || latest.scheme == "http",
              let digest = file["digest"] as? String, digest.hasPrefix("sha256:") else { return nil }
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
        let hash = SHA256.hash(data: try Data(contentsOf: image, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard hash == release.digest.lowercased() else { throw Problem(text: "digest") }

        let disk = work.appendingPathComponent("disk", isDirectory: true)
        try run("/usr/bin/hdiutil", ["attach", image.path, "-nobrowse", "-readonly", "-noautoopen", "-quiet", "-mountpoint", disk.path])
        defer { try? run("/usr/bin/hdiutil", ["detach", disk.path, "-force", "-quiet"]) }
        // On the same disk as the app, so putting it in place is one step.
        let near = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: near) }
        let new = near.appendingPathComponent("Widiko.app")
        try run("/usr/bin/ditto", [disk.appendingPathComponent("Widiko.app").path, new.path])
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", new.path])
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == AppInfo.bundleID,
              info?["CFBundleShortVersionString"] as? String == release.version else { throw Problem(text: "contents") }
        _ = try files.replaceItemAt(app, withItemAt: new)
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
    enum State: Equatable { case unknown, checking, latest, failed, available(Updater.Release), installing }

    @Published private(set) var state = State.unknown
    private var timer: Timer?

    var available: Updater.Release? { if case let .available(release) = state { return release } else { return nil } }

    func start() {
        checkQuietly()
        // The app often stays open for weeks.
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in self?.checkQuietly() }
        timer?.tolerance = 600
    }

    private func checkQuietly() {
        guard AppSettings.shared.values.checksForUpdates, Updater.isDue, ProcessInfo.processInfo.environment["WIDIKO_HOME"] == nil else { return }
        Updater.check { [weak self] in if case let .newer(release) = $0, self?.state != .installing { self?.state = .available(release) } }
    }

    func check() {
        guard state != .checking, state != .installing else { return }
        state = .checking
        Updater.check { [weak self] in
            switch $0 {
            case .newer(let release): self?.state = .available(release)
            case .upToDate: self?.state = .latest
            case .failed: self?.state = .failed
            }
        }
    }

    func install(_ release: Updater.Release) {
        guard state != .installing else { return }
        guard Updater.canInstall else { NSWorkspace.shared.open(AppInfo.releasesPage); return }
        state = .installing
        Task.detached(priority: .userInitiated) { [weak self] in
            var worked = true
            do { try await Updater.install(release) } catch {
                NSLog("Update failed: %@", "\(error)")
                worked = false
            }
            await self?.installed(release, worked)
        }
    }

    @MainActor private func installed(_ release: Updater.Release, _ worked: Bool) {
        guard worked else {
            state = .available(release)
            Store.shared.message = L("The update did not work; you can download it yourself.")
            NSWorkspace.shared.open(AppInfo.releasesPage)
            return
        }
        // A test has its own widgets, and a new start would show the real ones.
        if ProcessInfo.processInfo.environment["WIDIKO_HOME"] == nil { Updater.reopenAfterQuit(withWindow: NSApp.activationPolicy() == .regular) }
        NSApp.terminate(nil)
    }
}

/// The version, and what can be done about it, in the settings.
struct UpdateSettings: View {
    @ObservedObject private var updates = Updates.shared
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Row(L("Version")) {
            HStack(spacing: 8) {
                switch updates.state {
                case .unknown: EmptyView()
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
                Button(Updater.canInstall ? L("Update now") : L("Go to download")) { updates.install(release) }.buttonStyle(.borderedProminent)
            } else {
                Button(L("Check now")) { updates.check() }.disabled(updates.state == .checking || updates.state == .installing)
            }
        }
        SwitchRow(L("Check once a day"), Binding(get: { settings.values.checksForUpdates }, set: { on in settings.change { $0.checksForUpdates = on } }))
        Text(L("Widiko then asks GitHub for the newest version. Nothing about you or your widgets is sent.")).font(.system(size: 12)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
