import AppKit
import Combine
import SwiftUI

enum MusicPlayer: String, Codable, CaseIterable {
    case any, music, spotify

    var title: String {
        switch self {
        case .any: return L("Whichever plays")
        case .music: return "Apple Music"
        case .spotify: return "Spotify"
        }
    }

    var app: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    fileprivate var news: Notification.Name { Notification.Name(self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo") }
    static let real: [MusicPlayer] = [.music, .spotify]
    /// These do not tell a Mac what they play: only a button to open them.
    static let sites = [(name: "SoundCloud", address: "https://soundcloud.com", symbol: "waveform"), (name: "Deezer", address: "https://www.deezer.com", symbol: "headphones"),
                        (name: "YouTube Music", address: "https://music.youtube.com", symbol: "music.note.list"), (name: "Tidal", address: "https://tidal.com", symbol: "music.quarternote.3")]
}

/// What Apple Music or Spotify plays. Both tell every app on the Mac when the song changes, so watching costs nothing and needs no permission.
/// The buttons and the covers of Apple Music do: macOS asks for that at the first click. Spotify shows its covers to everyone.
final class Music: ObservableObject {
    static let shared = Music()

    struct Track: Equatable {
        var title = "", artist = "", album = "", isPlaying = false
        /// Only Spotify tells it, as in "spotify:track:…".
        var id = ""
        func isSameSong(_ other: Track?) -> Bool { other.map { ($0.title, $0.artist, $0.album) == (title, artist, album) } ?? false }
    }
    /// Locked: macOS has to allow it first.
    enum Cover { case picture(NSImage), none, failed, locked }

    @Published private(set) var tracks: [MusicPlayer: Track] = [:]
    @Published private(set) var covers: [MusicPlayer: NSImage] = [:]
    /// The cover for behind a whole widget. The old one stays until the next is there, so a widget does not flash between two songs.
    @Published private(set) var behind: [MusicPlayer: Art] = [:]
    /// Their cover needs a permission that macOS was not asked for yet.
    @Published private(set) var locked: Set<MusicPlayer> = []
    @Published private(set) var clocks: [MusicPlayer: SongClock] = [:]
    /// Volume, shuffle and repeat, once macOS allows to ask.
    @Published private(set) var states: [MusicPlayer: PlayerState] = [:]
    /// macOS does not let Widiko use these players.
    @Published private(set) var refused: Set<MusicPlayer> = []
    /// The one that was heard last.
    private var latest = MusicPlayer.music
    /// The song of which the cover was asked.
    private var coverOf: [MusicPlayer: Track] = [:]
    private var coming: [MusicPlayer: DispatchWorkItem] = [:]
    private var isOn = false, showsCovers = false, showsDetails = false
    private var asking: [MusicPlayer: DispatchWorkItem] = [:]
    private var network: AnyCancellable?
    /// Players that did what a button asked, so macOS has no question any more.
    private(set) var allowed: Set<MusicPlayer> = []
    private var observers: [Any] = [], quits: Any?
    private var waiting = 0
    private let queue = DispatchQueue(label: "music", qos: .userInitiated)
    /// Covers may take a while; the buttons never wait for them.
    private let covering = DispatchQueue(label: "music covers", qos: .utility)
    /// Tests put something else here, so they never touch a player.
    var readCover: (MusicPlayer, Track) -> Cover = Music.readCover

    static let sample = Track(title: "Clair de lune", artist: "Laor bidonanis IV", album: "Suite bergamasque", isPlaying: true)

    /// Which one a widget is about.
    func player(_ wish: MusicPlayer) -> MusicPlayer {
        guard wish == .any else { return wish }
        return MusicPlayer.real.first { tracks[$0]?.isPlaying == true && $0 != latest && tracks[latest]?.isPlaying != true } ?? latest
    }

    /// Without a widget that shows a cover, none is asked.
    func setActive(_ on: Bool, covers wants: Bool, details: Bool = false) {
        if wants != showsCovers {
            showsCovers = wants
            if wants { tracks.keys.forEach(findCover) } else { forgetCovers() }
        }
        if details != showsDetails {
            showsDetails = details
            if details, on, isOn { MusicPlayer.real.filter(isRunning).forEach(askSoon) }
        }
        guard on != isOn else { return }
        isOn = on
        guard on else {
            observers.forEach(DistributedNotificationCenter.default().removeObserver)
            quits.map(NSWorkspace.shared.notificationCenter.removeObserver)
            quits = nil
            (observers, tracks, network, clocks, states) = ([], [:], nil, [:], [:])
            asking.values.forEach { $0.cancel() }
            asking = [:]
            return forgetCovers()
        }
        network = NuvikoOnline.shared.$isOnline.removeDuplicates().dropFirst().filter { $0 }.delay(for: 2, scheduler: DispatchQueue.main).sink { [weak self] _ in self?.findCover(.spotify) }
        observers = MusicPlayer.real.map { player in
            DistributedNotificationCenter.default().addObserver(forName: player.news, object: nil, queue: .main) { [weak self] in self?.hear($0.userInfo ?? [:], player) }
        }
        // A player that was closed plays nothing, also when it did not say so.
        quits = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] in
            let id = ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            if let player = MusicPlayer.real.first(where: { $0.app == id }) { self?.take(nil, player) }
        }
        // What plays already, as long as that needs no question.
        for player in MusicPlayer.real where isRunning(player) {
            queue.async { [weak self] in
                guard Self.isAllowed(player) else { return }
                self?.ask(player)
            }
        }
    }

    func hear(_ facts: [AnyHashable: Any], _ player: MusicPlayer) {
        let state = (facts["Player State"] as? String ?? "").lowercased()
        func text(_ key: String) -> String { String((facts[key] as? String ?? "").prefix(200)) }
        func number(_ key: String) -> Double? { (facts[key] as? NSNumber)?.doubleValue }
        let isNew = tracks[player].map { $0.title != text("Name") || $0.artist != text("Artist") } ?? false, old = clocks[player]
        // Apple Music does not tell how far it is. A song that has just begun is at the start.
        if let length = number("Duration") ?? number("Total Time"), length > 0, let position = number("Playback Position") ?? (isNew ? 0 : old?.now()) {
            clocks[player] = SongClock(position: position, length: length / 1000, isPlaying: state == "playing")
        } else if isNew { clocks[player] = nil } else if let old { clocks[player] = SongClock(position: old.now(), length: old.length, isPlaying: state == "playing") }
        if showsDetails { askSoon(player) }
        take(state == "stopped" || state.isEmpty ? nil : Track(title: text("Name"), artist: text("Artist"), album: text("Album"), isPlaying: state == "playing", id: text("Track ID")), player)
    }

    private func take(_ track: Track?, _ player: MusicPlayer) {
        if track?.isPlaying == true { latest = player } else if tracks[latest] == nil, track != nil { latest = player }
        if tracks[player] != track { tracks[player] = track }
        if track == nil { (clocks[player], states[player]) = (nil, nil) }
        findCover(player)
    }

    // MARK: Covers

    private func forgetCovers() {
        coming.values.forEach { $0.cancel() }
        (covers, coverOf, coming, behind, locked) = ([:], [:], [:], [:], [])
    }

    /// The cover of the song that plays now, once for every song.
    private func findCover(_ player: MusicPlayer) {
        guard showsCovers else { return }
        guard let track = tracks[player] else {
            coming.removeValue(forKey: player)?.cancel()
            (covers[player], coverOf[player], behind[player]) = (nil, nil, nil)
            locked.remove(player)
            return
        }
        guard !track.isSameSong(coverOf[player]) else { return }
        coming.removeValue(forKey: player)?.cancel()
        (covers[player], coverOf[player]) = (nil, track)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.coming[player] = nil
            let read = self.readCover
            self.covering.async { [weak self] in
                let result = read(player, track)
                // Measured here, so the window never waits for it.
                var art: Art?
                if case let .picture(picture) = result { art = Art(picture) }
                DispatchQueue.main.async {
                    // Another song plays by now.
                    guard let self, track.isSameSong(self.coverOf[player]) else { return }
                    if case let .picture(picture) = result { (self.covers[player], self.behind[player]) = (picture, art) } else { self.behind[player] = nil }
                    if case .locked = result { self.locked.insert(player) } else { self.locked.remove(player) }
                    switch result {
                    case .picture, .none: break
                    // Asked again when it is paused, goes on, or the Mac is online again.
                    case .failed, .locked: self.coverOf[player] = nil
                    }
                }
            }
        }
        coming[player] = work
        // Someone who skips ten songs only needs the cover of the last one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    // MARK: Buttons

    enum Command: Equatable {
        case toggle, next, back, shuffle, loop
        /// In seconds.
        case seek(Double)
        /// From 0 to 100.
        case volume(Double)

        func script(_ player: MusicPlayer) -> [String] {
            let isSpotify = player == .spotify
            switch self {
            case .toggle: return ["playpause"]
            case .next: return ["next track"]
            case .back: return ["previous track"]
            case .shuffle: return [isSpotify ? "set shuffling to not shuffling" : "set shuffle enabled to not shuffle enabled"]
            case .loop: return isSpotify ? ["set repeating to not repeating"] : ["if song repeat is off then", "set song repeat to all", "else", "set song repeat to off", "end if"]
            case let .seek(place): return ["set player position to \(Int(min(max(0, place), 1_000_000)))"]
            case let .volume(volume): return ["set sound volume to \(Int(min(max(0, volume), 100).rounded()))"]
            }
        }
    }

    func perform(_ command: Command, _ wish: MusicPlayer) {
        let player = player(wish)
        guard isRunning(player) else {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.app) else { return NSSound.beep() }
            return NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
        // macOS may still be asking for permission; after that, a few quick clicks all count.
        guard waiting < (allowed.contains(player) ? 5 : 1) else { return }
        waiting += 1
        // Shown at once, the player follows.
        if case let .seek(place) = command { clocks[player].map { clocks[player] = SongClock(position: place, length: $0.length, isPlaying: $0.isPlaying) } }
        if case let .volume(volume) = command { states[player]?.volume = volume }
        queue.async { [weak self] in
            let (_, problem) = Self.run(["tell application id \"\(player.app)\""] + command.script(player) + ["end tell"], 60)
            if problem == nil {
                // The first click may have given permission: then the cover of this song can be read as well.
                DispatchQueue.main.async {
                    self?.allowed.insert(player)
                    if self?.covers[player] == nil, self?.coming[player] == nil { self?.coverOf[player] = nil }
                }
                self?.ask(player)
            }
            DispatchQueue.main.async {
                self?.waiting -= 1
                self?.note(problem, player)
            }
        }
    }

    /// Lets macOS ask its question, for the cover. Nothing changes in the player.
    func unlock(_ player: MusicPlayer) {
        guard waiting == 0 else { return }
        waiting += 1
        queue.async { [weak self] in
            let (_, problem) = Self.run(["tell application id \"\(player.app)\" to return player state as text"], 60)
            DispatchQueue.main.async {
                guard let self else { return }
                self.waiting -= 1
                self.note(problem, player)
                guard problem == nil else { return }
                self.allowed.insert(player)
                self.coverOf[player] = nil
                self.findCover(player)
            }
        }
    }

    private func note(_ problem: String?, _ player: MusicPlayer) {
        // -1743: not allowed.
        let isRefused = problem?.contains("-1743") == true
        if isRefused != refused.contains(player) { refused.formSymmetricDifference([player]) }
        if isRefused { allowed.remove(player) }
        if problem != nil { NSSound.beep() }
    }

    static func openPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") { NSWorkspace.shared.open(url) }
    }

    private func isRunning(_ player: MusicPlayer) -> Bool {
        #if DEBUG
        if Self.answers != nil { return player == .spotify }
        #endif
        return !NSRunningApplication.runningApplications(withBundleIdentifier: player.app).isEmpty
    }

    /// Only looks; it never makes macOS ask.
    private static func isAllowed(_ player: MusicPlayer) -> Bool {
        #if DEBUG
        if answers != nil { return true }
        #endif
        let target = NSAppleEventDescriptor(bundleIdentifier: player.app)
        guard let address = target.aeDesc else { return false }
        return withExtendedLifetime(target) { AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, false) == noErr }
    }

    /// After a song change, for what the news does not tell. Someone who skips ten songs only needs the last one.
    private func askSoon(_ player: MusicPlayer) {
        asking[player]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.queue.async { [weak self] in
                guard Self.isAllowed(player) else { return }
                self?.ask(player)
            }
        }
        asking[player] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Not on the main queue.
    private func ask(_ player: MusicPlayer) {
        let (answer, problem) = Self.run([
            "tell application id \"\(player.app)\"", "if player state is stopped then return \"\"", "set t to current track",
            "set r to (player state as text) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t)\(player == .spotify ? " & linefeed & (id of t)" : "")", "try",
            // Dutch Macs write 1,5: whole numbers are the same everywhere.
            "set r to r & linefeed & \"details\" & linefeed & (round (player position)) & linefeed & (round ((duration of t)\(player == .spotify ? " / 1000" : ""))) & linefeed & (sound volume) & linefeed & "
                + (player == .spotify ? "shuffling & linefeed & repeating" : "(shuffle enabled) & linefeed & (song repeat is not off)"),
            "end try", "return r", "end tell"
        ], 10)
        guard problem == nil else { return }
        let lines = answer.components(separatedBy: "\n")
        let asked = Date()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isOn else { return }
            let details = lines.lastIndex(of: "details").map { Array(lines[($0 + 1)...]) } ?? []
            if details.count >= 5, let position = Double(details[0]), let length = Double(details[1]) {
                // Seconds are rounded here: a clock that is right already keeps going smoothly.
                let old = self.clocks[player], isPlaying = lines[0] == "playing"
                if old.map({ abs($0.now(asked) - position) > 1.5 || abs($0.length - length) > 1.5 || $0.isPlaying != isPlaying }) ?? true { self.clocks[player] = SongClock(position: position, length: length, isPlaying: isPlaying, since: asked) }
                let state = PlayerState(volume: Double(details[2]) ?? 50, shuffles: details[3] == "true", repeats: details[4] == "true")
                if self.states[player] != state { self.states[player] = state }
            }
            self.take(lines.count < 4 ? nil : Track(title: String(lines[1].prefix(200)), artist: String(lines[2].prefix(200)), album: String(lines[3].prefix(200)), isPlaying: lines[0] == "playing", id: player == .spotify && lines.count > 4 ? lines[4] : ""), player)
        }
    }

    private static func readCover(_ player: MusicPlayer, _ track: Track) -> Cover {
        if player == .spotify, let address = songAddress(track.id) {
            let result = publicCover(address)
            if case .picture = result { return result }
            return isAllowed(player) ? spotifyCover(track) : result
        }
        // Files of your own have none in Spotify.
        if player == .spotify, track.id.hasPrefix("spotify:local") { return .none }
        guard isAllowed(player) else { return .locked }
        return player == .spotify ? spotifyCover(track) : musicCover()
    }

    private static func musicCover() -> Cover {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("widiko-cover-\(UUID())")
        defer { try? FileManager.default.removeItem(at: file) }
        let (_, problem) = run([
            "tell application id \"com.apple.Music\" to set d to raw data of artwork 1 of current track", "set f to open for access POSIX file \"\(file.path)\" with write permission", "write d to f", "close access f"
        ], 10)
        guard problem == nil, let picture = (try? Data(contentsOf: file)).flatMap(picture) else { return .none }
        return .picture(picture)
    }

    /// Where Spotify tells every website what a song looks like. No permission, account or key is needed.
    static func songAddress(_ id: String) -> URL? {
        guard id.range(of: "^spotify:(track|episode):[A-Za-z0-9]{22}\\z", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://open.spotify.com/oembed?url=" + id)
    }

    /// What goes to someone else: the link of Spotify, made here from the number of the song, or else its name.
    static func shared(_ track: Track) -> [Any] {
        if track.id.range(of: "^spotify:(track|episode):[A-Za-z0-9]{22}\\z", options: .regularExpression) != nil,
           let link = URL(string: "https://open.spotify.com/" + track.id.dropFirst("spotify:".count).replacingOccurrences(of: ":", with: "/")) { return [link] }
        return [[track.title, track.artist].filter { !$0.isEmpty }.joined(separator: " – ")]
    }

    /// The same picture in a larger size.
    static func larger(_ address: URL) -> URL? {
        let text = address.absoluteString
        return text.contains("/ab67616d00001e02") ? URL(string: text.replacingOccurrences(of: "/ab67616d00001e02", with: "/ab67616d0000b273")) : nil
    }

    static func publicCover(_ address: URL) -> Cover {
        guard let data = fetch(address) else { return .failed }
        guard let facts = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let small = (facts["thumbnail_url"] as? String).flatMap(coverAddress) else { return .none }
        if let large = larger(small), case let .picture(picture) = load(large) { return .picture(picture) }
        return load(small)
    }

    /// Spotify only tells where its cover is. It comes from the same place where Spotify gets it, without an account, a key or cookies.
    private static func spotifyCover(_ track: Track) -> Cover {
        let (answer, problem) = run(["tell application id \"com.spotify.client\" to return (name of current track) & linefeed & (artwork url of current track)"], 10)
        let lines = answer.components(separatedBy: "\n")
        // Files of your own have none.
        guard problem == nil, lines.count > 1, let address = coverAddress(lines[lines.count - 1]) else { return .none }
        // The next song has already started.
        guard lines[0].hasPrefix(track.title) else { return .failed }
        return load(address)
    }

    /// Nothing but the pictures of Spotify itself.
    static func coverAddress(_ text: String) -> URL? {
        guard var parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), let host = parts.host?.lowercased(), ["http", "https"].contains(parts.scheme?.lowercased()),
              ["scdn.co", "spotifycdn.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }), parts.user == nil, parts.password == nil, parts.port == nil else { return nil }
        parts.scheme = "https"
        return parts.url
    }

    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        (settings.httpShouldSetCookies, settings.urlCache) = (false, nil)
        (settings.timeoutIntervalForRequest, settings.timeoutIntervalForResource) = (10, 20)
        settings.httpAdditionalHeaders = ["User-Agent": "Widiko"]
        return URLSession(configuration: settings)
    }()

    static func load(_ address: URL) -> Cover {
        guard let data = fetch(address) else { return .failed }
        return picture(data).map(Cover.picture) ?? .none
    }

    private static func fetch(_ address: URL) -> Data? {
        guard NuvikoOnline.shared.isOnline else { return nil }
        let done = DispatchSemaphore(value: 0)
        var result: Data?
        session.dataTask(with: address) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200 { result = data }
            done.signal()
        }.resume()
        done.wait()
        return result
    }

    static func picture(_ data: Data) -> NSImage? {
        guard data.count < 20 << 20, let source = CGImageSourceCreateWithData(data as CFData, nil), Images.isWithinReason(source),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 640] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }

    #if DEBUG
    /// Tests answer here instead of a player.
    static var answers: (([String]) -> (answer: String, problem: String?))?
    #endif

    /// A program of macOS does it, so a player that does not answer never holds up the widgets.
    static func run(_ lines: [String], _ seconds: Double) -> (answer: String, problem: String?) {
        #if DEBUG
        if let answers { return answers(lines) }
        #endif
        let process = Process(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = lines.flatMap { ["-e", $0] }
        (process.standardOutput, process.standardError) = (output, errors)
        guard (try? process.run()) != nil else { return ("", "no osascript") }
        let stop = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: stop)
        let answer = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), problem = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        stop.cancel()
        return (answer.trimmingCharacters(in: .newlines), process.terminationStatus == 0 ? nil : problem)
    }
}

/// Where a music widget shows the cover.
enum CoverPlace: CaseIterable {
    case beside, whole, both, none

    var title: String {
        switch self {
        case .beside: return L("Next to the song")
        case .whole: return L("The whole widget")
        case .both: return L("Both")
        case .none: return L("Off")
        }
    }
}

extension Element {
    var coverPlace: CoverPlace {
        get { showsIcon ? coverFills ? .both : .beside : coverFills ? .whole : .none }
        set {
            // Twice the same picture is calmer when the one behind is soft.
            if newValue == .both, blur < 0.5 { blur = 14 } else if newValue == .whole, coverPlace == .both { blur = 0 }
            (showsIcon, coverFills) = (newValue == .beside || newValue == .both, newValue == .whole || newValue == .both)
        }
    }
}

/// A cover for a whole widget.
struct Art: Equatable {
    let image: NSImage
    /// Of its lighter parts, 0 to 1: white letters need more shade there.
    let brightness: Double

    private let dark: Theme, light: Theme, bright: Theme

    /// Colours for a widget from this cover; always readable.
    func theme(_ colours: CoverColours) -> Theme? {
        switch colours {
        case .off: return nil
        case .dark: return dark
        case .light: return light
        case .bright: return bright
        }
    }

    private static func bright(_ hue: Double?) -> Theme {
        let paper = NSColor(colorSpace: .sRGB, hue: hue ?? 0, saturation: hue == nil ? 0 : 0.68, brightness: hue == nil ? 0.62 : 0.86, alpha: 1)
        let ink = Widget.contrast(.white, paper) >= 4.5 ? NSColor.white : NSColor(srgbRed: 0.05, green: 0.05, blue: 0.07, alpha: 1)
        return Theme(id: Theme.matchID, background: paper.hex, text: ink.hex, muted: (ink.blended(withFraction: 0.18, of: paper) ?? ink).hex, accent: ink.hex, accent2: (ink.blended(withFraction: 0.3, of: paper) ?? ink).hex)
    }

    static func == (a: Art, b: Art) -> Bool { a.image === b.image }

    init(_ image: NSImage) {
        self.image = image
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { room -> Bool in
            guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let context = CGContext(data: room.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        let lights = stride(from: 0, to: pixels.count, by: 4).map { (Double(pixels[$0]) * 0.3 + Double(pixels[$0 + 1]) * 0.59 + Double(pixels[$0 + 2]) * 0.11) / 255 }.sorted()
        brightness = isDrawn ? lights[lights.count * 4 / 5] : 1
        let scene = image.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap { WallpaperScene([$0], aspect: 1) }
        (dark, light, bright) = (scene?.theme(dark: true) ?? Theme(), scene?.theme(dark: false) ?? Theme.all[1], Self.bright(scene?.hues.first))
    }

    /// How much black goes over it. White letters can be read on every cover, also on a white one.
    func shade(_ darker: Double) -> Double { 1 - (1 - min(max(0, darker), 1)) * min(1, 0.62 / max(brightness, 0.01)) }

    /// Circles in warm colours around a glowing middle, drawn here, for widgets to choose from.
    static let sample = drawn(filled: true)
    /// Behind the words of a widget it is calmer.
    static let calmSample = drawn(filled: false)

    private static func drawn(filled: Bool) -> Art {
        let side = 480.0, middle = CGPoint(x: side / 2, y: side * 0.26)
        guard let context = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Art(NSImage()) }
        let night = "#123B46FF", cream = "#F6E3C0FF", orange = "#F4A259FF", red = "#E4574CFF"
        context.setFillColor(NSColor(hex: night).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        for (hex, part) in [(cream, 0.76), (orange, 0.62), (red, 0.48), ("#8C2F5AFF", 0.34), (night, 0.21)] {
            context.setFillColor(NSColor(hex: hex).cgColor)
            context.fillEllipse(in: CGRect(x: middle.x - part * side, y: middle.y - part * side, width: part * side * 2, height: part * side * 2))
        }
        let sun = CGRect(x: middle.x - side * 0.145, y: middle.y - side * 0.145, width: side * 0.29, height: side * 0.29)
        if filled, let warm = CGGradient(colorsSpace: context.colorSpace, colors: ["#FFD98AFF", orange, red].map { NSColor(hex: $0).cgColor } as CFArray, locations: nil) {
            context.addEllipse(in: sun)
            context.clip()
            context.drawLinearGradient(warm, start: CGPoint(x: 0, y: sun.maxY), end: CGPoint(x: 0, y: sun.minY), options: [])
        }
        return Art(context.makeImage().map { NSImage(cgImage: $0, size: .zero) } ?? NSImage())
    }

    #if DEBUG
    /// For tests: how a widget looks while nothing plays.
    static var hidesSample = false
    #endif
}

extension Music {
    /// What belongs behind a whole widget. To look at while nothing plays, the window shows a sample.
    func art(_ element: Element, _ stage: Stage) -> Art? {
        #if DEBUG
        if stage == .sample, Art.hidesSample { return nil }
        #endif
        guard stage != .sample else { return .calmSample }
        let player = player(element.player)
        return behind[player] ?? (stage != .desktop && tracks[player] == nil ? .calmSample : nil)
    }
}

extension Music {
    func text(_ element: Element, _ stage: Stage) -> String {
        let track = stage == .sample ? Music.sample : tracks[player(element.player)]
        switch element.song {
        case .title: return track?.title ?? L("Nothing is playing")
        case .album: return track?.album ?? ""
        default: return track?.artist ?? (element.player == .any ? "Apple Music, Spotify" : element.player.title)
        }
    }
}

extension Theme {
    /// The colours of a theme on a dark picture: as light as needed to be read.
    var onCover: Theme {
        func light(_ hex: String, _ least: Double) -> String {
            let colour = NSColor(hex: hex)
            for step in 0...10 {
                let new = colour.blended(withFraction: Double(step) / 10, of: .white) ?? .white
                if new.luminance >= least { return new.hex }
            }
            return "#FFFFFFFF"
        }
        var new = self
        (new.background, new.text, new.muted, new.accent, new.accent2) = ("#000000FF", light(text, 0.9), light(muted, 0.72), light(accent, 0.6), light(accent2, 0.6))
        return new
    }
}

/// The cover of the song, in the shape of the whole widget.
struct CoverBehind: View {
    let art: Art?
    let element: Element
    let outline: Outline
    let k: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let art {
                let shade = art.shade(element.coverShade)
                Color.clear
                    .overlay(Image(nsImage: art.image).resizable().interpolation(.high).scaledToFill().blur(radius: element.blur * k, opaque: true))
                    .overlay(LinearGradient(colors: [.black.opacity(shade * 0.7), .black.opacity(shade)], startPoint: .top, endPoint: .center))
                    .clipShape(outline)
                    .id(ObjectIdentifier(art.image))
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: art)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct MusicView: View {
    @ObservedObject var music: Music
    let element: Element
    let color: Color, color2: Color, soft: Color
    let k: Double
    let stage: Stage

    var body: some View {
        let sample = stage == .sample, player = music.player(element.player), track = sample ? Music.sample : music.tracks[player]
        let isWide = element.width > element.height * 1.35, size = element.fontSize * k
        let layout = isWide ? AnyLayout(HStackLayout(spacing: size * 0.9)) : AnyLayout(VStackLayout(spacing: size * 0.5))
        layout {
            if element.showsIcon {
                cover(sample || stage != .desktop && track == nil ? element.coverFills ? Art.sample.image : nil : music.covers[player], sample).aspectRatio(1, contentMode: .fit).frame(maxHeight: isWide ? .infinity : element.height * k * 0.48)
            }
            VStack(alignment: isWide ? .leading : .center, spacing: size * 0.18) {
                if isWide || element.coverFills && !element.showsIcon { Spacer(minLength: 0) }
                Text(track?.title ?? L("Nothing is playing")).font(Fonts.font(element, k, bolder: true)).foregroundColor(color)
                if element.showsTitle { Text(track.map { $0.artist.isEmpty ? $0.album : $0.artist } ?? (element.player == .any ? "Apple Music, Spotify" : element.player.title)).font(Fonts.font(element, k, size: element.fontSize * 0.85)).foregroundColor(soft) }
                if !sample, music.refused.contains(player) {
                    Button(L("Allow the buttons…")) { Music.openPrivacy() }.buttonStyle(.plain).font(Fonts.font(element, k, size: element.fontSize * 0.8)).foregroundColor(color2)
                } else if !sample, music.locked.contains(player), element.showsIcon || element.coverFills {
                    Button(L("Show the cover…")) { music.unlock(player) }.buttonStyle(.plain).font(Fonts.font(element, k, size: element.fontSize * 0.8)).foregroundColor(color2)
                }
                if !element.coverFills || element.showsIcon { Spacer(minLength: 0) }
                HStack(spacing: size * 1.3) {
                    button("backward.fill", 1.05, L("Previous song"), .back)
                    button(track?.isPlaying == true ? "pause.fill" : "play.fill", 1.6, track?.isPlaying == true ? L("Pause") : L("Play"), .toggle)
                    button("forward.fill", 1.05, L("Next song"), .next)
                }
                .frame(maxWidth: .infinity, alignment: isWide ? .leading : .center)
                if isWide, !element.coverFills || element.showsIcon { Spacer(minLength: 0) }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A cover can be busy behind the letters.
        .shadow(color: .black.opacity(element.coverFills ? 0.35 : 0), radius: element.coverFills ? 3 * k : 0)
    }

    private func button(_ icon: String, _ size: Double, _ title: String, _ command: Music.Command) -> some View {
        Button { music.perform(command, element.player) } label: { Image(systemName: icon).font(.system(size: element.fontSize * size * k)).foregroundColor(color2).frame(minWidth: element.fontSize * 1.7 * k, minHeight: element.fontSize * 1.9 * k) }
            .buttonStyle(Pressed()).accessibilityLabel(title)
    }

    @ViewBuilder private func cover(_ image: NSImage?, _ sample: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: element.cornerRadius * k, style: .continuous)
        if let image { Color.clear.overlay(Image(nsImage: image).resizable().interpolation(.high).scaledToFill()).clipShape(shape) } else {
            shape.fill(LinearGradient(colors: [color2.opacity(0.85), color2.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(GeometryReader { space in Image(systemName: "music.note").font(.system(size: space.size.height * 0.42, weight: .semibold)).foregroundColor(Color(nsColor: NSColor(color2).luminance > 0.55 ? .black : .white).opacity(0.75)).frame(maxWidth: .infinity, maxHeight: .infinity) })
        }
    }
}
