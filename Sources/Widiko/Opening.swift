import SwiftUI
import UniformTypeIdentifiers

// A click on a widget opens the app that belongs to it: the calendar for appointments, Activity Monitor for how busy the Mac is.
// Not a fixed app: whatever someone chose on this Mac for calendars. Anything else can be chosen as well, such as a website.

enum MatchingApp: CaseIterable {
    case calendar, reminders, weather, clock, activity, battery, storage

    /// The app itself, or nil when it is a page of System Settings or is not on this Mac.
    var app: URL? {
        let workspace = NSWorkspace.shared
        func own(_ id: String) -> URL? { workspace.urlForApplication(withBundleIdentifier: id) }
        switch self {
        case .calendar:
            // For the calendar of macOS itself this gives a helper without a window, so then the app is asked by name.
            let chosen = UTType(filenameExtension: "ics").flatMap { workspace.urlForApplication(toOpen: $0) }
            return chosen.flatMap { Self.isOfApple($0) ? nil : $0 } ?? own("com.apple.iCal")
        case .reminders: return own("com.apple.reminders")
        case .weather: return own("com.apple.weather")
        case .clock: return own("com.apple.clock")
        case .activity: return own("com.apple.ActivityMonitor")
        case .battery, .storage: return nil
        }
    }

    static func isOfApple(_ app: URL) -> Bool { Bundle(url: app)?.bundleIdentifier?.hasPrefix("com.apple.") ?? true }

    private var page: URL? {
        switch self {
        case .battery: return URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")
        case .storage: return URL(string: "x-apple.systempreferences:com.apple.settings.Storage")
        default: return nil
        }
    }

    var target: URL? { app ?? page }

    var title: String {
        switch self {
        case .battery: return L("Open the battery settings")
        case .storage: return L("Open the storage settings")
        default: return app.map { L("Open %@", Element.name(ofTarget: $0.path)) } ?? L("Open the app that belongs to it")
        }
    }

    init?(_ kind: ElementKind, _ part: Element) {
        switch kind {
        case .agenda: self = part.reminders ? .reminders : .calendar
        case .calendar, .date: self = .calendar
        case .weather: self = .weather
        case .time, .analogClock: self = .clock
        case .stat:
            switch part.stat {
            case .cpu, .memory, .download, .upload: self = .activity
            case .battery: self = .battery
            case .disk: self = .storage
            case .uptime, .day, .week, .month, .year: return nil
            }
        default: return nil
        }
    }
}

extension Widget {
    /// What it is about decides: appointments before the time that is next to them.
    var matchingApp: MatchingApp? {
        for kind in [ElementKind.agenda, .calendar, .weather, .stat, .time, .analogClock, .date] {
            for part in elements where part.kind == kind { if let app = MatchingApp(kind, part) { return app } }
        }
        return nil
    }

    /// A ready-made widget opens something from the start, when that is clear. Not a clock: those are large and often just there to
    /// look at, and a widget that can be clicked is in front of what is below it on the desktop.
    var firstClick: Click? {
        // The source of the weather asks for a link where its data is shown.
        if elements.contains(where: { $0.kind == .weather }) { return Weather.link }
        guard let app = matchingApp, app != .clock, !elements.contains(where: \.kind.isInteractive) else { return nil }
        // The date below a clock does not make it a calendar.
        return elements.contains { [.agenda, .calendar, .stat].contains($0.kind) } ? Click(.matching) : nil
    }

    var opensOnClick: Bool { click.map { $0.action != .matching || matchingApp != nil } ?? false }

    func open() {
        guard let click, opensOnClick else { return }
        guard click.action == .matching else { return click.perform() }
        if !(matchingApp?.target.map { NSWorkspace.shared.open($0) } ?? false) { NSSound.beep() }
    }

    /// In words, for the explanation.
    var clickTitle: String? {
        guard opensOnClick, let click else { return nil }
        switch click.action {
        case .matching: return matchingApp?.title
        case .app, .file: return click.target.isEmpty ? nil : L("Open %@", Element.name(ofTarget: click.target))
        case .website: return click.website?.host.map { L("Open %@", $0) }
        case .shortcut: return click.target.isEmpty ? nil : L("Run a shortcut")
        }
    }
}

/// What a click on the widget opens: nothing, the app that belongs to it, or anything someone chooses.
struct WidgetClick: View {
    let widget: Widget
    let store: Store

    var body: some View {
        let app = widget.matchingApp, now = widget.click?.action
        MenuRow(L("When you click"), Binding(get: { now }, set: { new in if new != now { set(new.map { Click($0) }) } }),
                [(ButtonAction?.none, L("Nothing"))] + ButtonAction.allCases.filter { $0 != .matching || app != nil || now == .matching }.map { ($0, $0 == .matching ? app?.title ?? $0.title : $0.title) }, isWide: true)
        if let click = widget.click { ClickTarget(click: Binding(get: { store.widget(widget.id)?.click ?? click }, set: { set($0, group: "click\(widget.id)") })) }
    }

    private func set(_ click: Click?, group: String? = nil) { store.changeWidget(widget.id, group: group) { $0.click = click } }
}

/// Which app, file, address or shortcut.
struct ClickTarget: View {
    @Binding var click: Click

    var body: some View {
        switch click.action {
        case .matching: EmptyView()
        case .app, .file:
            Row(click.target.isEmpty ? L("Nothing chosen") : Element.name(ofTarget: click.target), hint: L("Which app, file or address it opens")) {
                Button(L("Choose…")) { if let target = Element.chooseTarget(click.action) { click.target = target } }.explained(L("Pick the app or file on your Mac"))
            }
        case .website:
            TextField(L("Address"), text: $click.target, prompt: Text(verbatim: "example.com")).textFieldStyle(.roundedBorder)
        case .shortcut:
            TextField(L("Name of the shortcut"), text: $click.target).textFieldStyle(.roundedBorder)
        }
    }
}
