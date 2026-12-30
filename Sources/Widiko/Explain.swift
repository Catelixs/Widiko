import SwiftUI

// What a widget does, for someone who sees it for the first time: a small "i" on every picture and next to its name.

extension ElementKind {
    /// Only decoration: not what a widget is for.
    var isDecoration: Bool { [.text, .symbol, .shape, .gradient].contains(self) }

    /// One or two lines: what it shows, and what a click does.
    var about: String {
        switch self {
        case .time: return L("Shows the time, here or in another city.")
        case .date: return L("Shows the day, the date or the week number.")
        case .analogClock: return L("A clock with hands, for here or for another city.")
        case .calendar: return L("The whole month at a glance, with today marked.")
        case .weather: return L("The weather where you live, or in any other place.")
        case .agenda: return L("What is coming up in the calendar or the reminders of your Mac.")
        case .countdown: return L("Counts the days until something you look forward to.")
        case .stat: return L("Measures your Mac or the time, as a number, a ring, a bar or a graph.")
        case .moon: return L("Shows how the moon looks tonight.")
        case .text: return L("Your own words, in any font and colour.")
        case .phrase: return L("Another line every day, or a greeting that suits the hour.")
        case .image: return L("Your own photo, a GIF, or an album that changes by itself.")
        case .symbol: return L("A small picture to decorate a widget with.")
        case .shape: return L("A circle, a line or a box to decorate a widget with.")
        case .gradient: return L("Colours that move slowly, for a calm background.")
        case .button: return L("Opens an app, a folder, a website or a shortcut with one click.")
        case .note: return L("Click it and type. Your text stays on your desktop.")
        case .timer: return L("Work for a while, then a break. Click to start or to pause.")
        case .habit: return L("Tick off what you want to do every day, and see how many days in a row you did it.")
        case .todo: return L("Type what you have to do, and click a task to tick it off.")
        case .wheel: return L("Cannot choose? Fill in the choices and click to let it spin.")
        case .palette: return L("Picks a colour from anywhere on your screen. Click a colour to copy its code.")
        case .music: return L("What Apple Music or Spotify plays now, with buttons to pause or skip.")
        case .files: return L("Drop files on it to keep them at hand. Click one to open it.")
        case .clipboard: return L("The texts you copied last. Click one to copy it again.")
        case .plant: return L("Grows when you tick off your habits, and hangs its head when you forget them.")
        case .pet: return L("Looks around, sleeps at night, and likes to be stroked with a click.")
        case .folder: return L("Keeps other widgets close by. Click it to show them, and again to put them away.")
        case .game: return L("Three in a row against your Mac. Click a square to play.")
        }
    }
}

extension StatKind {
    var about: String {
        switch self {
        case .cpu: return L("How busy your Mac is now.")
        case .memory: return L("How much memory is in use.")
        case .disk: return L("How full your Mac is.")
        case .battery: return L("How full the battery is, and whether it is charging.")
        case .download, .upload: return L("How fast data comes in and goes out.")
        case .uptime: return L("How long your Mac has been on.")
        case .day, .week, .month, .year: return L("How far the day, the week, the month or the year is.")
        }
    }
}

extension Widget {
    /// What it does, the most important first, without saying anything twice.
    var about: [String] {
        let main = elements.filter { !$0.kind.isDecoration }, parts = main.isEmpty ? elements : main
        var lines: [String] = []
        for part in parts.filter(\.kind.isInteractive) + parts.filter({ !$0.kind.isInteractive }) {
            let line = part.kind == .stat ? part.stat.about : part.kind == .weather && part.weather == .sunPath ? L("Shows where the sun is now. At night the moon takes its place.") : part.kind == .moon && part.showsNext ? L("Shows how the moon looks tonight, and when the next phase is.") : part.kind == .agenda ? (part.reminders ? L("What you still have to do, from the reminders of your Mac.") : L("What is coming up, from the calendar of your Mac.")) : part.kind.about
            if !lines.contains(line) { lines.append(line) }
        }
        return lines.isEmpty ? [L("Empty: you choose yourself what goes in it.")] : Array(lines.prefix(4))
    }

    /// What it needs, said before someone is surprised by it.
    var needs: [(icon: String, text: String)] {
        let kinds = Set(elements.map(\.kind))
        var all: [(String, String)] = []
        if kinds.contains(.weather) { all.append(("wifi", L("Needs the internet for the forecast. Offline you see the last one."))) }
        if kinds.contains(.agenda) { all.append(("lock.open", L("macOS asks once whether Widiko may look. Nothing leaves your Mac."))) }
        if kinds.contains(.music) { all.append(("lock.open", L("macOS asks once whether Widiko may use your music app."))) }
        if kinds.contains(.clipboard) { all.append(("lock", L("What you copy stays on your Mac."))) }
        return all
    }
}

/// The small "i". It explains one widget, and nothing changes.
struct AboutButton: View {
    let widget: Widget
    /// On a picture it needs a background of its own.
    var onPicture = false
    /// The mouse is above the picture.
    var isSeen = true
    @Local private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            if onPicture {
                Image(systemName: "info").font(.system(size: 10, weight: .bold)).foregroundColor(.white).frame(width: 18, height: 18)
                    .background(Circle().fill(Color.black.opacity(isSeen || isOpen ? 0.7 : 0.35))).padding(6).contentShape(Rectangle())
            } else {
                Image(systemName: "info.circle").font(.system(size: 13)).foregroundColor(.secondary).padding(2).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain).help(L("What does this widget do?")).accessibilityLabel(L("What does “%@” do?", widget.name))
        .popover(isPresented: $isOpen, arrowEdge: .bottom) { AboutWidget(widget: widget) }
    }
}

struct AboutWidget: View {
    let widget: Widget

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(widget.name).font(.system(size: 14, weight: .semibold))
            ForEach(widget.about, id: \.self) { Text($0).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true) }
            if let title = widget.clickTitle {
                Label { Text(L("On your desktop, a click does this: %@", title)).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "cursorarrow.click").frame(width: 16) }
                    .font(.system(size: 12)).foregroundColor(.secondary)
            }
            ForEach(widget.needs, id: \.text) { need in
                Label { Text(need.text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: need.icon).frame(width: 16) }
                    .font(.system(size: 12)).foregroundColor(.secondary)
            }
        }
        .padding(14).frame(width: 270, alignment: .leading)
    }
}
