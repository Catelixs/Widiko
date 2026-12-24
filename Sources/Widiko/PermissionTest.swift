#if DEBUG
import AppKit
import EventKit

/// `--permission-test`: asks macOS for real, in a signed app that was opened with `open`. Someone has to answer the questions.
/// It says how many things it found, never what they are called. The players go quiet first and get their volume back.
enum PermissionTest {
    static let isOn = CommandLine.arguments.contains("--permission-test")

    static func run() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let library = dlopen(nil, RTLD_NOW).flatMap { dlsym($0, "widiko_break_marker") }
        print("strange library:", library == nil ? "none" : "INSIDE")
        // With widgets that need them, or Widiko finds that nothing has to be looked at.
        Store.shared.change { $0.widgets = ["Weather now", "Agenda", "Reminders", "Song with cover"].compactMap { name in Presets.all.first { $0.id == name }?.widget } + Presets.all.filter { $0.widget.elements.contains { $0.kind == .music || $0.kind == .agenda } }.map(\.widget) }
        wait(120, { !isUndecided }) {
            print("calendar:", word(.event), "reminders:", word(.reminder))
            wait(8, { false }) {
                print("found:", Agenda.shared.events.count, "appointments,", Agenda.shared.reminders.count, "reminders in", EKEventStore().calendars(for: .reminder).count, "lists; weather:", Weather.shared.forecast == nil ? "none" : "yes")
                player(.music) { player(.spotify) { print("done"); NSApp.terminate(nil) } }
            }
        }
    }

    private static func player(_ player: MusicPlayer, _ next: @escaping () -> Void) {
        let music = Music.shared
        func isRunning() -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: player.app).isEmpty }
        let wasOpen = isRunning()
        let next = {
            // As it was.
            if !wasOpen { NSRunningApplication.runningApplications(withBundleIdentifier: player.app).forEach { $0.terminate() } }
            next()
        }
        if !wasOpen, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.app) {
            let quietly = NSWorkspace.OpenConfiguration()
            (quietly.activates, quietly.hides) = (false, true)
            NSWorkspace.shared.openApplication(at: url, configuration: quietly)
        }
        wait(20, isRunning) {
            wait(6, { false }) {
                music.unlock(player)
                wait(70, { music.isAnswered(player) }) {
                    print(player, "allowed:", music.isAllowedNow(player))
                    let old = Music.run(["tell application id \"\(player.app)\" to return sound volume"], 10)
                    guard music.isAllowedNow(player), let volume = Double(old.answer) else { print("no volume", old.problem ?? ""); return next() }
                    let steps: [(String, () -> Void)] = [
                        ("quiet", { music.perform(.volume(0), player) }), ("play or pause", { music.perform(.toggle, player) }), ("next", { music.perform(.next, player) }),
                        ("back", { music.perform(.back, player) }), ("play or pause again", { music.perform(.toggle, player) }), ("volume back", { music.perform(.volume(volume), player) })
                    ]
                    func step(_ index: Int) {
                        guard index < steps.count else {
                            // Spotify ends one lower than it was asked.
                            let now = Double(Music.run(["tell application id \"\(player.app)\" to return sound volume"], 10).answer) ?? volume
                            if now < volume { _ = Music.run(["tell application id \"\(player.app)\" to set sound volume to \(Int(volume) + 1)"], 10) }
                            return next()
                        }
                        steps[index].1()
                        wait(4, { false }) {
                            let now = Music.run(["tell application id \"\(player.app)\" to return (player state as text) & \" \" & sound volume"], 10)
                            print(player, steps[index].0, "→", now.problem ?? now.answer, "| in the widget: song", music.tracks[player] != nil, "playing", music.tracks[player]?.isPlaying == true, "cover", music.covers[player] != nil)
                            step(index + 1)
                        }
                    }
                    step(0)
                }
            }
        }
    }

    private static var isUndecided: Bool { [EKEntityType.event, .reminder].contains { EKEventStore.authorizationStatus(for: $0) == .notDetermined } }
    private static func word(_ type: EKEntityType) -> String {
        switch EKEventStore.authorizationStatus(for: type).rawValue { case 0: return "no answer"; case 1: return "restricted"; case 2: return "refused"; case 3: return "allowed"; default: return "only writing" }
    }

    /// Until something is true, or the time is over.
    private static func wait(_ seconds: Double, _ isDone: @escaping () -> Bool, _ next: @escaping () -> Void) {
        let end = Date().addingTimeInterval(seconds)
        func look() { if isDone() || Date() > end { next() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: look) } }
        look()
    }
}

extension Music {
    func isAllowedNow(_ player: MusicPlayer) -> Bool { allowed.contains(player) }
    func isAnswered(_ player: MusicPlayer) -> Bool { allowed.contains(player) || refused.contains(player) }
}
#endif
