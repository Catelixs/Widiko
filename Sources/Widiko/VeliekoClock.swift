import AppKit
import SwiftUI

/// The clock Velieko draws on the wallpaper, with all its settings. Velieko keeps them; Widiko asks it to change them.
struct VeliekoClock: Codable, Equatable {
    static let sizes = 0.05...0.5
    struct Town: Codable, Equatable { let name: String, latitude, longitude: Double }

    var isOn = false
    var kind = "digital", letters = "standard", datePlace = "above", dateForm = "full", hours = "mac", colour = "#FFFFFF"
    var family: String?
    /// The colour at the bottom, and that of the date, when those are different.
    var fadesTo, dateColour: String?
    var plate = "none", shadow = 0.28
    var isOutlined = false, glows = false, showsBattery = false, showsWeather = false, moves = false
    var isBehind = true
    /// The date goes behind it as well. Nil when this Velieko does not know that yet.
    var dateBehind: Bool?
    var town: Town?
    var x = 0.5, y = 0.76, size = 0.16, dateX = 0.5, dateY = 0.9, dateSize = 1.0, opacity = 1.0
    var thickness = 5
    var showsSeconds = false, showsDate = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isOn = c.value(.isOn, isOn); kind = c.value(.kind, kind); letters = c.value(.letters, letters); datePlace = c.value(.datePlace, datePlace)
        dateForm = c.value(.dateForm, dateForm); hours = c.value(.hours, hours); colour = c.value(.colour, colour); family = c.value(.family, family)
        x = c.value(.x, x); y = c.value(.y, y); size = min(max(0.05, c.value(.size, size)), 0.5)
        dateX = c.value(.dateX, dateX); dateY = c.value(.dateY, dateY); dateSize = min(max(0.5, c.value(.dateSize, dateSize)), 3)
        opacity = c.value(.opacity, opacity); thickness = c.value(.thickness, thickness)
        showsSeconds = c.value(.showsSeconds, showsSeconds); showsDate = c.value(.showsDate, showsDate)
        fadesTo = c.value(.fadesTo, fadesTo); dateColour = c.value(.dateColour, dateColour); plate = c.value(.plate, plate); shadow = c.value(.shadow, shadow)
        isOutlined = c.value(.isOutlined, isOutlined); glows = c.value(.glows, glows); showsBattery = c.value(.showsBattery, showsBattery)
        showsWeather = c.value(.showsWeather, showsWeather); moves = c.value(.moves, moves); isBehind = c.value(.isBehind, isBehind); dateBehind = c.value(.dateBehind, dateBehind); town = c.value(.town, town)
    }

    var hasHands: Bool { kind == "hands" || kind == "numbers" }

    /// The one Velieko is set to, for the date and the words.
    static var language = "en"
    var date: String { VeliekoDrawing.date(self) }

    func places(in screen: CGSize) -> VeliekoDrawing.Places { VeliekoDrawing(clock: self, now: Date()).places(in: screen) }
    /// The digits with the date, or only the digits when the date has a place of its own.
    func whole(in screen: CGSize) -> CGRect { places(in: screen).whole }

    /// What is different, in the words of Velieko's settings; null when a colour was taken away.
    static func patch(from old: VeliekoClock, to new: VeliekoClock) -> [String: Any] {
        func all(_ clock: VeliekoClock) -> [String: Any] {
            (try? JSONEncoder().encode(clock)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        }
        let (a, b) = (all(old), all(new))
        var patch: [String: Any] = [:]
        for key in Set(a.keys).union(b.keys) where !((a[key] as? NSObject)?.isEqual(b[key]) ?? (b[key] == nil)) { patch[key] = b[key] ?? NSNull() }
        return patch
    }
}

/// Velieko's clock in the preview, so you see what is really on the desktop.
struct VeliekoClockView: View {
    let screen: NSScreen
    let k: Double
    @ObservedObject private var neighbour = Neighbour.shared
    @ObservedObject private var wallpaper = Wallpaper.shared

    var body: some View {
        if neighbour.clock.isOn, neighbour.screens.contains(screen.key) {
            let clock = neighbour.clock, area = CGRect(origin: .zero, size: screen.frame.size)
            let sky = clock.isBehind ? wallpaper.clockSkies[screen.key]?.place(from: area, on: area, k, wallpaper.fit(on: screen.key)) : nil
            ClockTime(seconds: clock.showsSeconds) { now in
                let drawing = VeliekoDrawing(clock: clock, now: now), places = drawing.places(in: area.size), digits = places.digits.insetBy(dx: -places.edge, dy: -places.edge)
                ZStack(alignment: .topLeading) {
                    behind(sky) { picture(drawing.digits(places.height, scale: 2 * k), digits, area.height, places.height * (clock.glows ? 0.12 : 0.07)) }
                    if let date = places.date { behind(clock.dateBehind == true ? sky : nil) { picture(drawing.date(places.small, scale: 2 * k), date, area.height, places.small * 5 * (clock.glows ? 0.12 : 0.05)) } }
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    /// As large as the screen, so the landscape lies in its place over it.
    private func behind<Content: View>(_ sky: SkyMask?, @ViewBuilder _ content: () -> Content) -> some View {
        ZStack(alignment: .topLeading) { Color.clear; content() }.modifier(BehindLandscape(sky: sky))
    }

    @ViewBuilder private func picture(_ image: NSImage?, _ frame: CGRect, _ high: Double, _ shadow: Double) -> some View {
        if let image {
            let clock = neighbour.clock
            Image(nsImage: image).resizable().interpolation(.high).frame(width: frame.width * k, height: frame.height * k)
                .shadow(color: (clock.glows ? Color(hex: clock.colour) : .black).opacity(clock.shadow), radius: shadow * k).opacity(clock.opacity)
                .offset(x: frame.minX * k, y: (high - frame.maxY) * k)
        }
    }
}

/// Draws again when the time on a clock changes.
private struct ClockTime<Content: View>: View {
    let seconds: Bool
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        if seconds { TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { content($0.date) } } else { TimelineView(.everyMinute) { content($0.date) } }
    }
}

/// Lies over Velieko's clock in the preview: click it to change it, drag it like a widget.
struct VeliekoClockHandle: View {
    let screen: NSScreen
    let k: Double
    @Binding var guides: (x: Double?, y: Double?)
    @ObservedObject private var neighbour = Neighbour.shared
    @ObservedObject private var editor = Editor.shared
    @Environment(\.style) private var style
    @Local private var start: (clock: VeliekoClock, name: String)?

    var body: some View {
        if neighbour.clock.isOn, neighbour.screens.contains(screen.key) {
            let size = screen.frame.size, clock = neighbour.clock
            ZStack(alignment: .topLeading) {
                Color.clear.allowsHitTesting(false)
                handle(clock.whole(in: size), size, isDate: false)
                if clock.showsDate, clock.datePlace == "own", let date = clock.places(in: size).date { handle(date, size, isDate: true) }
            }
        }
    }

    private func handle(_ frame: CGRect, _ size: CGSize, isDate: Bool) -> some View {
        let selected = editor.isClock
        return Rectangle().fill(Color.white.opacity(0.001))
            .overlay { if selected { RoundedRectangle(cornerRadius: 4).stroke(style.accentColor, lineWidth: 1.5).padding(-3) } }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("desktop")).onChanged { move($0.translation, size, isDate) }.onEnded { _ in end() })
            .onTapGesture { editor.chooseClock() }
            .overlay(alignment: .bottomTrailing) {
                if selected, !isDate, neighbour.canEdit {
                    Circle().fill(Color.white).overlay(Circle().stroke(style.accentColor, lineWidth: 1.5)).frame(width: 10, height: 10)
                        .padding(5).contentShape(Rectangle()).offset(x: 13, y: 13)
                        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("desktop")).onChanged { resize($0.translation, size) }.onEnded { _ in end() })
                }
            }
            .frame(width: frame.width * k, height: frame.height * k)
            .offset(x: frame.minX * k, y: (size.height - frame.maxY) * k)
            .accessibilityLabel(isDate ? L("Date") : L("Velieko's clock"))
    }

    private func begin() -> (clock: VeliekoClock, name: String) {
        if let start { return start }
        let new = (neighbour.clock, "clock\(UUID())")
        start = new
        editor.chooseClock()
        return new
    }

    private func move(_ by: CGSize, _ size: CGSize, _ isDate: Bool) {
        let start = begin()
        guard neighbour.canEdit, let old = isDate ? start.clock.places(in: size).date : start.clock.whole(in: size) else { return }
        var x = old.midX + by.width / k, y = old.midY - by.height / k
        let snaps = abs(x - size.width / 2) < 5 / k
        if snaps { x = size.width / 2 }
        guides = (snaps ? screen.frame.midX : nil, nil)
        // It never leaves the screen.
        x = min(max(x, old.width / 2), max(old.width / 2, size.width - old.width / 2)) / size.width
        y = min(max(y, old.height / 2), max(old.height / 2, size.height - old.height / 2)) / size.height
        neighbour.change(start.name, within: .infinity) { if isDate { ($0.dateX, $0.dateY) = (x, y) } else { ($0.x, $0.y) = (x, y) } }
    }

    /// The top left corner stays.
    private func resize(_ by: CGSize, _ size: CGSize) {
        let start = begin(), old = start.clock.whole(in: size)
        guard old.width > 1, old.height > 1 else { return }
        let wish = start.clock.size * max((old.width + by.width / k) / old.width, (old.height + by.height / k) / old.height)
        neighbour.change(start.name, within: .infinity) {
            $0.size = min(max(wish, VeliekoClock.sizes.lowerBound), VeliekoClock.sizes.upperBound)
            let new = $0.whole(in: size)
            ($0.x, $0.y) = (min(max((old.minX + new.width / 2) / size.width, 0), 1), min(max((old.maxY - new.height / 2) / size.height, 0), 1))
        }
    }

    private func end() {
        start = nil
        guides = (nil, nil)
    }
}

/// Its card between those of the widgets.
struct VeliekoCard: View {
    let screen: NSScreen?
    let theme: Theme
    @ObservedObject private var neighbour = Neighbour.shared
    @ObservedObject private var editor = Editor.shared

    var body: some View {
        // One that is off and cannot be turned on from here would only be in the way.
        if neighbour.isRunning, neighbour.clock.isOn || neighbour.canEdit {
            Card(title: L("Velieko's clock"), isSelected: editor.isClock, choose: { editor.chooseClock() }) {
                GeometryReader { space in
                    let clock = neighbour.clock
                    ClockTime(seconds: false) { now in
                        if let image = VeliekoDrawing(clock: clock, now: now).digits(100, scale: 1) {
                            Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(width: space.size.width * 0.9, height: space.size.height * 0.9)
                                .frame(maxWidth: .infinity, maxHeight: .infinity).opacity(clock.isOn ? clock.opacity : 0.4)
                        }
                    }
                }
                .background(WallpaperPicture(screen: screen?.key ?? "", theme: theme, small: true).overlay(Color.black.opacity(0.12)))
            }
            .frame(width: 104)
        }
    }
}

/// Everything about Velieko's clock, next to the preview. Velieko does the work.
struct VeliekoClockPanel: View {
    @ObservedObject private var neighbour = Neighbour.shared
    @ObservedObject private var wallpaper = Wallpaper.shared
    private var clock: VeliekoClock { neighbour.clock }

    private func bind<T>(_ path: WritableKeyPath<VeliekoClock, T>) -> Binding<T> {
        Binding(get: { neighbour.clock[keyPath: path] }, set: { new in neighbour.change("\(path.hashValue)") { $0[keyPath: path] = new } })
    }

    private func back<T: Equatable>(_ path: WritableKeyPath<VeliekoClock, T>) -> (() -> Void)? {
        let standard = VeliekoClock()[keyPath: path]
        return Setting.isSame(clock[keyPath: path], standard) ? nil : { neighbour.change { $0[keyPath: path] = standard } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("Velieko's clock")).familyHeading(16).lineLimit(1)
                Spacer()
                if neighbour.canEdit { Toggle(L("Show on desktop"), isOn: bind(\.isOn)).toggleStyle(.switch).labelsHidden().help(L("Show on desktop")) }
            }
            if neighbour.canEdit {
                Text(L("This clock belongs to Velieko, but you can change it here like a widget.")).font(.system(size: 12)).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
                if clock.isOn { settings }
            } else {
                VeliekoTooOld()
            }
            Button(L("Open Velieko")) { neighbour.openVelieko() }.explained(L("Opens the app this clock belongs to"))
        }
    }

    @ViewBuilder private var settings: some View {
        MagicButtons(title: L("Velieko's clock"), match: { neighbour.match(on: Editor.shared.screen) }, surprise: { neighbour.surprise() })
        MenuRow(L("Kind of clock"), bind(\.kind), [("digital", L("Digital")), ("stacked", L("Under each other")), ("hands", L("Hands")), ("numbers", L("Hands with numbers")), ("words", L("In words"))], reset: back(\.kind))
        Amount(title: L("Size"), value: bind(\.size), range: VeliekoClock.sizes, percent: true, reset: back(\.size))
        if clock.kind != "hands" {
            Row(L("Font"), reset: clock.letters == "standard" && clock.family == nil ? nil : { neighbour.change { ($0.letters, $0.family) = ("standard", nil) } }) {
                // Families can be called anything, so those of the system get a mark.
                Picker(L("Font"), selection: Binding(get: { clock.family.map { "f" + $0 } ?? "l" + clock.letters }, set: { new in
                    let name = String(new.dropFirst())
                    neighbour.change { if new.hasPrefix("f") { $0.family = name } else { ($0.letters, $0.family) = (name, nil) } }
                })) {
                    ForEach([("standard", "system"), ("rounded", "rounded"), ("serif", "serif"), ("mono", "mono")], id: \.0) { Text(Fonts.title($0.1)).tag("l" + $0.0) }
                    Divider()
                    ForEach(Fonts.families, id: \.self) { Text($0).tag("f" + $0) }
                    if let own = clock.family, !Fonts.families.contains(own) { Text(own).tag("f" + own) }
                }
                .frame(maxWidth: 150)
            }
            Amount(title: L("Letter thickness"), value: Binding(get: { Double(clock.thickness + 1) }, set: { new in neighbour.change("thickness") { $0.thickness = min(max(Int(new.rounded()) - 1, 0), 8) } }), range: 1...9, reset: back(\.thickness))
        }
        colour(L("Colour"), Binding(get: { clock.colour }, set: { new in neighbour.change("colour") { $0.colour = new } }), reset: back(\.colour))
        SwitchRow(L("Behind mountains or people"), bind(\.isBehind), reset: back(\.isBehind))
        if clock.isBehind, let key = Editor.shared.screen?.key, wallpaper.searched.contains(key), wallpaper.clockSkies[key] == nil {
            Text(L("This wallpaper has no clear landscape or person, so the clock stays in front.")).font(.system(size: 12)).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        }
        More("velieko", L("More about the clock")) {
            SwitchRow(L("Gradient"), Binding(get: { clock.fadesTo != nil }, set: { on in neighbour.change { $0.fadesTo = on ? "#FF5CA8" : nil } }))
            if let second = clock.fadesTo { colour(L("Second colour"), Binding(get: { second }, set: { new in neighbour.change("fadesTo") { $0.fadesTo = new } }), reset: nil) }
            Amount(title: L("Opacity"), value: bind(\.opacity), range: 0.1...1, percent: true, reset: back(\.opacity))
            SwitchRow(L("Glow"), bind(\.glows), reset: back(\.glows))
            Amount(title: clock.glows ? L("Strength of the glow") : L("Strength of the shadow"), value: bind(\.shadow), range: 0...1, percent: true, reset: back(\.shadow))
            SwitchRow(L("Only outlines"), bind(\.isOutlined), reset: back(\.isOutlined))
            MenuRow(L("Plate behind it"), bind(\.plate), [("none", L("None")), ("dark", L("Dark")), ("light", L("Light"))], reset: back(\.plate))
            MenuRow(L("Hours"), bind(\.hours), [("mac", L("Like my Mac")), ("twentyFour", L("24 hours")), ("twelve", L("12 hours"))], reset: back(\.hours))
            SwitchRow(L("Seconds"), bind(\.showsSeconds), reset: back(\.showsSeconds))
            SwitchRow(L("Moves with the mouse"), bind(\.moves), reset: back(\.moves))
        }
        Divider()
        SwitchRow(L("Date"), bind(\.showsDate), hint: L("Shows the date with the clock"), reset: back(\.showsDate))
        if clock.showsDate {
            MenuRow(L("Position"), bind(\.datePlace), [("above", L("Above the clock")), ("below", L("Below the clock")), ("own", L("Own place"))], reset: back(\.datePlace))
            if clock.datePlace == "own" { Text(L("Drag the date in the preview.")).font(.system(size: 12)).foregroundColor(.quiet) }
            More("veliekodate", L("More about the date")) {
                MenuRow(L("Notation"), bind(\.dateForm), ["full", "short", "numbers", "weekday"].map { form in (form, { var other = clock; other.dateForm = form; return other.date }()) }, reset: back(\.dateForm), isWide: true)
                Amount(title: L("Size of the date"), value: bind(\.dateSize), range: 0.5...3, percent: true, reset: back(\.dateSize))
                colour(L("Colour of the date"), Binding(get: { clock.dateColour ?? clock.colour }, set: { new in neighbour.change("dateColour") { $0.dateColour = new } }), reset: back(\.dateColour))
                if let isOn = clock.dateBehind {
                    let isMissing = Editor.shared.screen.map { wallpaper.searched.contains($0.key) && wallpaper.clockSkies[$0.key] == nil } == true
                    SwitchRow(L("Behind the foreground too"), Binding(get: { isOn }, set: { new in neighbour.change { $0.dateBehind = new } }), reset: isOn ? { neighbour.change { $0.dateBehind = false } } : nil)
                        .blocked(!clock.isBehind ? L("First turn on “Behind mountains or people”.") : isMissing ? L("This wallpaper has no clear landscape or person.") : nil)
                }
                SwitchRow(L("Battery"), bind(\.showsBattery), reset: back(\.showsBattery))
                // The town is chosen in Velieko.
                if clock.town != nil { SwitchRow(L("Weather"), bind(\.showsWeather), reset: back(\.showsWeather)) }
            }
        }
    }

    private func colour(_ title: String, _ hex: Binding<String>, reset: (() -> Void)?) -> some View {
        Row(title, hint: title == L("Colour of the date") ? L("The colour of the date, apart from the clock") : nil, reset: reset) {
            ColorPicker(title, selection: Binding(get: { Color(hex: hex.wrappedValue) }, set: { hex.wrappedValue = String(NSColor($0).hex.prefix(7)) }), supportsOpacity: false)
        }
    }
}

/// The Velieko that is running does not listen to Widiko. Often the new one is already there, but the old one is still open.
struct VeliekoTooOld: View {
    @ObservedObject private var neighbour = Neighbour.shared

    var body: some View {
        if neighbour.isRestarting {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(L("Velieko is starting again…")).foregroundColor(.quiet) }
        } else if neighbour.hasNewerVelieko {
            Text(L("Velieko was updated, but the old version is still open. Start it again once, and you can change its clock here.")).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
            Button { neighbour.restartVelieko() } label: { Label(L("Start Velieko again"), systemImage: "arrow.clockwise").frame(maxWidth: .infinity) }.buttonStyle(.familyMain).controlSize(.large).explained(L("Closes and opens Velieko once, your wallpaper comes back"))
        } else {
            Text(L("This version of Velieko cannot be changed from here yet. Get the newest version of Velieko.")).foregroundColor(.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }
}
