import SwiftUI

// Someone already has the widgets of macOS on the desktop. Widiko cannot see which ones: macOS keeps that to itself. So someone
// clicks what they have, Widiko puts its own there, and shows where to hide those of macOS. They are only hidden, never removed.

enum MacWidgets {
    /// Widgets on the desktop came with macOS 14.
    static var exist: Bool { ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 14, minorVersion: 0, patchVersion: 0)) }

    /// What macOS has, with the widget of Widiko that does the same.
    static let kinds: [(name: String, icon: String, preset: String)] = [
        ("Clock", "clock", "Clock with hands"), ("World clock", "globe", "World clock"), ("Weather", "cloud.sun", "Weather now"), ("Forecast", "calendar.day.timeline.left", "Weather in the coming days"),
        ("Month calendar", "calendar", "Month calendar"), ("Appointments", "list.bullet", "Appointments"), ("Reminders", "checklist", "Reminders"), ("Battery", "battery.75", "Battery"),
        ("Photos", "photo", "Photo"), ("Notes", "note.text", "Note")
    ]

    /// The switch of macOS: System Settings, Desktop & Dock, Widgets, On Desktop. Widiko only looks at it.
    static var areHidden: Bool {
        CFPreferencesAppSynchronize("com.apple.WindowManager" as CFString)
        return CFPreferencesCopyAppValue("StandardHideWidgets" as CFString, "com.apple.WindowManager" as CFString) as? Bool ?? false
    }

    static func openSettings() { if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") { NSWorkspace.shared.open(url) } }

    /// Its own versions on free places, in one step to undo. Tells for how many there was no room.
    @discardableResult static func replace(_ presets: [String]) -> Int {
        let key = Editor.shared.screen?.key ?? ""
        Neighbour.shared.refresh()
        var new: [Widget] = []
        Store.shared.change { document in
            for name in presets {
                guard var widget = Presets.all.first(where: { $0.id == name })?.widget.copied() else { continue }
                widget.screen = key
                // From the top left, where macOS puts them as well.
                (widget.centerX, widget.centerY) = (0.02, 0.98)
                if let screen = NSScreen.with(key: key) { Desktop.place(&widget, at: Desktop.inside(Desktop.frame(of: widget), screen, margin: 20)) }
                guard let place = Desktop.freePlace(for: widget, among: document.widgets) else { continue }
                Desktop.place(&widget, at: place)
                document.widgets.append(widget)
                new.append(widget)
            }
            document.showsWidgets = true
        }
        Editor.shared.pickWidgets(Set(new.map(\.id)))
        return presets.count - new.count
    }
}

extension Editor {
    func replaceMacWidgets() {
        show()
        chooseNothing()
        isReplacing = true
    }
}

struct ReplacePage: View {
    @ObservedObject var store: Store
    @ObservedObject var editor: Editor
    @Environment(\.style) private var style
    @Local private var chosen: Set<String> = []
    @Local private var isPlaced = false
    @Local private var missing = 0
    @Local private var areHidden = MacWidgets.areHidden

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button { editor.isReplacing = false } label: { Label(L("Back"), systemImage: "chevron.left") }
                Text(isPlaced ? L("Hide the widgets of macOS") : L("Which widgets of macOS do you have?")).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            if isPlaced { hide } else { choose }
        }
        .padding(.horizontal, 20).padding(.top, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            let now = MacWidgets.areHidden
            if now != areHidden { areHidden = now }
        }
    }

    @ViewBuilder private var choose: some View {
        Note(L("Click what you have. Widiko puts a version of its own on your desktop, and that one you can change in every way."))
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 14)], alignment: .leading, spacing: 14) {
                    ForEach(MacWidgets.kinds, id: \.preset) { kind in card(kind.name, kind.preset) }
                }
                Note(L("Your settings do not come along, such as the city of the weather: you choose those once in Widiko. Widiko has nothing like Stocks or Screen Time."))
            }
            .padding(3)
        }
        HStack {
            Spacer()
            Button(chosen.isEmpty ? L("Put them on my desktop") : L("Put %d on my desktop", chosen.count)) {
                missing = MacWidgets.replace(MacWidgets.kinds.map(\.preset).filter(chosen.contains))
                isPlaced = true
            }
            .buttonStyle(.borderedProminent).controlSize(.large).disabled(chosen.isEmpty)
        }
    }

    private func card(_ name: String, _ preset: String) -> some View {
        let on = chosen.contains(preset), widget = Presets.widget(preset)
        return Card(title: L(name), isSelected: on, about: widget, choose: { if on { chosen.remove(preset) } else { chosen.insert(preset) } }) {
            GeometryReader { space in
                WidgetView(widget: widget, theme: store.document.theme, k: min(space.size.width * 0.78 / widget.width, space.size.height * 0.76 / widget.height), stage: .sample)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(WallpaperPicture(screen: editor.screen?.key ?? "", theme: store.document.theme, small: true).overlay(Color.black.opacity(0.12)))
            .overlay(alignment: .topLeading) { if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(style.onAccent, style.accentColor).padding(7) } }
        }
    }

    private var hide: some View {
        VStack(alignment: .leading, spacing: 14) {
            if missing < chosen.count { Label(L("Your new widgets are on your desktop."), systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .medium)) }
            if missing > 0 { Label(L("No room for %d of them. Make other widgets smaller or remove one, and try again.", missing), systemImage: "exclamationmark.triangle.fill").font(.system(size: 13, weight: .medium)).foregroundColor(.orange).fixedSize(horizontal: false, vertical: true) }
            if areHidden {
                Label(L("The widgets of macOS are hidden."), systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .medium))
                Note(L("Do you want them back? Switch “On Desktop” on again in the same place."))
            } else {
                Text(L("The widgets of macOS are still there as well. Hide them with one switch:")).font(.system(size: 13))
                VStack(alignment: .leading, spacing: 8) {
                    step(1, L("Click “Open the setting” below."))
                    step(2, L("Go to “Widgets” and switch “On Desktop” off."))
                }
                Note(L("They are only hidden, not removed. With the same switch they come back."))
            }
            HStack {
                Button(L("Open the setting")) { MacWidgets.openSettings() }.modifier(Prominent(isOn: !areHidden))
                Button(L("To my desktop")) { editor.isReplacing = false }.modifier(Prominent(isOn: areHidden))
            }
            .controlSize(.large)
        }
        .padding(20).frame(maxWidth: 560, alignment: .leading)
        .background(style.shape().fill(Color(nsColor: style.box))).overlay(style.shape().strokeBorder(Color(nsColor: style.border), lineWidth: 1))
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 10) {
            Text("\(number)").font(.system(size: 12, weight: .bold)).foregroundColor(style.onAccent).frame(width: 22, height: 22).background(Circle().fill(style.accentColor))
            Text(text).font(.system(size: 13))
        }
    }
}

private struct Prominent: ViewModifier {
    let isOn: Bool
    func body(content: Content) -> some View { if isOn { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) } }
}
