import SwiftUI

/// SwiftUI's `@State` is a macro in recent SDKs, and the Command Line Tools do not
/// include that macro. This is the same thing without it, so no Xcode is needed.
typealias Local<Value> = SwiftUI.State<Value>

extension KeyedDecodingContainer {
    /// A missing or unreadable setting gets its default, so files from older versions keep working.
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }
}

/// One item of a list. When it cannot be read, the others still can.
struct Lenient<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
        if value == nil { Document.skipped += 1 }
    }
}

// MARK: - Colours

/// The colours a theme provides. Widgets refer to these, so one change of theme
/// (later also: a change of wallpaper in Velieko) recolours everything.
enum Role: String, Codable, CaseIterable {
    case background, text, muted, accent, accent2

    var title: String {
        switch self {
        case .background: return L("Background")
        case .text: return L("Text")
        case .muted: return L("Soft text")
        case .accent: return L("Accent")
        case .accent2: return L("Second accent")
        }
    }
}

/// Either a colour of the theme ("accent") or a fixed one ("#RRGGBBAA").
struct Tint: Codable, Hashable {
    var raw: String

    init(_ role: Role) { raw = role.rawValue }
    init(hex: String) { raw = hex }
    init(from decoder: Decoder) throws { raw = try decoder.singleValueContainer().decode(String.self) }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    var role: Role? { Role(rawValue: raw) }
    /// A different colour, to make a gradient with this one.
    var other: Tint { role == .accent ? Tint(.accent2) : Tint(.accent) }
    func color(_ theme: Theme) -> Color { Color(hex: role.map { theme[$0] } ?? raw) }
}

struct Theme: Codable, Hashable {
    var id = "night"
    var background = "#12161FFF"
    var text = "#F5F6FAFF"
    var muted = "#A3ABBDFF"
    var accent = "#7CB8FFFF"
    var accent2 = "#FF9F7CFF"

    static let customID = "custom", matchID = "match", vividID = "vivid"

    subscript(role: Role) -> String {
        get {
            switch role {
            case .background: return background
            case .text: return text
            case .muted: return muted
            case .accent: return accent
            case .accent2: return accent2
            }
        }
        set {
            switch role {
            case .background: background = newValue
            case .text: text = newValue
            case .muted: muted = newValue
            case .accent: accent = newValue
            case .accent2: accent2 = newValue
            }
        }
    }

    var title: String { L(Self.names[id] ?? "My own theme") }
    var isDark: Bool { NSColor(hex: background).luminance < 0.5 }

    private static let names = [
        "night": "Night", "paper": "Paper", "forest": "Forest", "sunset": "Sunset",
        "ocean": "Ocean", "aurora": "Aurora", "rose": "Rose", "mono": "Black and white", "match": "Your wallpaper"
    ]

    static let all: [Theme] = [
        Theme(),
        Theme(id: "paper", background: "#FAF7F1FF", text: "#26231FFF", muted: "#7B746AFF", accent: "#C8553DFF", accent2: "#3D7C98FF"),
        Theme(id: "forest", background: "#14211BFF", text: "#F0F5EDFF", muted: "#9DB3A4FF", accent: "#8FD694FF", accent2: "#F2C46DFF"),
        Theme(id: "sunset", background: "#2B1830FF", text: "#FFF1E8FF", muted: "#CDA9B8FF", accent: "#FF9466FF", accent2: "#F2678FFF"),
        Theme(id: "ocean", background: "#0B2233FF", text: "#EAF6FBFF", muted: "#8FB2C5FF", accent: "#4FD1D9FF", accent2: "#FFD479FF"),
        Theme(id: "aurora", background: "#101430FF", text: "#EEF3FFFF", muted: "#9AA3CFFF", accent: "#6BF0B4FF", accent2: "#B58CFFFF"),
        Theme(id: "rose", background: "#FFF1F3FF", text: "#40232BFF", muted: "#8A626DFF", accent: "#D94A73FF", accent2: "#7C6BC4FF"),
        Theme(id: "mono", background: "#000000FF", text: "#FFFFFFFF", muted: "#9A9A9AFF", accent: "#FFFFFFFF", accent2: "#C8C8C8FF")
    ]
}

// MARK: - Widgets

enum ElementKind: String, Codable, CaseIterable {
    case time, date, analogClock, calendar, weather, agenda, countdown, stat, moon, text, phrase, image, symbol, shape, gradient, button, note, timer, habit, todo, wheel, palette, music, files, clipboard, plant, pet, game, folder

    var title: String {
        switch self {
        case .time: return L("Time")
        case .date: return L("Date")
        case .analogClock: return L("Clock with hands")
        case .calendar: return L("Month calendar")
        case .stat: return L("System meter")
        case .weather: return L("Weather")
        case .agenda: return L("Appointments")
        case .countdown: return L("Countdown")
        case .moon: return L("Moon")
        case .phrase: return L("Changing text")
        case .text: return L("Text")
        case .image: return L("Image")
        case .symbol: return L("Symbol")
        case .shape: return L("Shape")
        case .gradient: return L("Moving colours")
        case .button: return L("Button")
        case .note: return L("Note")
        case .timer: return L("Focus timer")
        case .habit: return L("Habit")
        case .todo: return L("To-do list")
        case .wheel: return L("Wheel of choices")
        case .palette: return L("Colour picker")
        case .music: return L("Music")
        case .files: return L("Files at hand")
        case .clipboard: return L("Copied texts")
        case .plant: return L("Plant")
        case .pet: return L("Pet")
        case .game: return L("Three in a row")
        case .folder: return L("Folder")
        }
    }

    var icon: String {
        switch self {
        case .time: return "textformat.123"
        case .date: return "calendar.day.timeline.left"
        case .analogClock: return "clock"
        case .calendar: return "calendar"
        case .stat: return "gauge.medium"
        case .weather: return "cloud.sun"
        case .agenda: return "list.bullet"
        case .countdown: return "hourglass"
        case .moon: return "moon"
        case .phrase: return "quote.bubble"
        case .text: return "textformat"
        case .image: return "photo"
        case .symbol: return "star"
        case .shape: return "square.on.circle"
        case .gradient: return "paintpalette"
        case .button: return "hand.tap"
        case .note: return "note.text"
        case .timer: return "timer"
        case .habit: return "checkmark.circle"
        case .todo: return "checklist"
        case .wheel: return "chart.pie"
        case .palette: return "eyedropper"
        case .music: return "music.note"
        case .files: return "tray.full"
        case .clipboard: return "doc.on.clipboard"
        case .plant: return "leaf"
        case .pet: return "pawprint"
        case .game: return "gamecontroller"
        case .folder: return "folder"
        }
    }

    /// Fits below a small picture.
    var shortTitle: String {
        switch self {
        case .analogClock: return L("Hands")
        case .calendar: return L("Calendar")
        case .stat: return L("Meter")
        case .agenda: return L("Agenda")
        case .phrase: return L("Saying")
        case .gradient: return L("Moving")
        case .timer: return L("Timer")
        case .wheel: return L("Wheel")
        case .palette: return L("Colours")
        case .files: return L("Files")
        case .clipboard: return L("Copied")
        case .todo: return L("To do")
        case .game: return L("Game")
        default: return title
        }
    }

    var usesFont: Bool { ![.analogClock, .image, .symbol, .shape, .gradient, .plant, .pet, .folder].contains(self) }
    /// Does something when it is clicked on the desktop.
    var isInteractive: Bool { [.button, .note, .timer, .habit, .todo, .wheel, .palette, .music, .files, .clipboard, .pet, .game, .folder].contains(self) }
}

enum StatKind: String, Codable, CaseIterable {
    case cpu, memory, disk, battery, download, upload, uptime, day, week, month, year

    var title: String {
        switch self {
        case .cpu: return L("Processor")
        case .memory: return L("Memory")
        case .disk: return L("Storage")
        case .battery: return L("Battery")
        case .download: return L("Download")
        case .upload: return L("Upload")
        case .uptime: return L("Time switched on")
        case .day: return L("Day so far")
        case .week: return L("Week so far")
        case .month: return L("Month so far")
        case .year: return L("Year so far")
        }
    }

    /// Follows from the time; nothing has to be measured.
    var isClock: Bool { [.day, .week, .month, .year].contains(self) }
    /// Not a part of something, so a ring or bar says nothing.
    var isTextOnly: Bool { [.download, .upload, .uptime].contains(self) }

    /// Goes up and down, so there is something to see over time.
    var hasGraph: Bool { !isClock && self != .uptime }
    /// Ways to show it that would say nothing.
    var closed: [StatStyle] { StatStyle.allCases.filter { $0 == .graph && !hasGraph || [.ring, .bar].contains($0) && isTextOnly } }

    /// How much of the day, week, month or year has passed.
    func passed(_ now: Date, calendar: Calendar = .current) -> Double? {
        let units: [StatKind: Calendar.Component] = [.day: .day, .week: .weekOfYear, .month: .month, .year: .year]
        guard let unit = units[self], let whole = calendar.dateInterval(of: unit, for: now) else { return nil }
        return now.timeIntervalSince(whole.start) / whole.duration
    }
}

enum WeatherPart: String, Codable, CaseIterable {
    case temperature, symbol, condition, highLow, feels, rain, wind, humidity, place, sunrise, sunset, forecast, sunPath, light, pathStart, pathEnd

    var title: String {
        switch self {
        case .temperature: return L("Temperature")
        case .symbol: return L("Symbol")
        case .condition: return L("Description")
        case .highLow: return L("Highest and lowest")
        case .feels: return L("Feels like")
        case .rain: return L("Chance of rain")
        case .wind: return L("Wind")
        case .humidity: return L("Humidity")
        case .place: return L("City")
        case .sunrise: return L("Sunrise")
        case .sunset: return L("Sunset")
        case .forecast: return L("Coming days")
        case .sunPath: return L("Path of the sun")
        case .light: return L("Until sunset or sunrise")
        case .pathStart: return L("Start of the day or night")
        case .pathEnd: return L("End of the day or night")
        }
    }
}

enum ButtonAction: String, Codable, CaseIterable {
    case matching, app, file, website, shortcut

    var title: String {
        switch self {
        case .matching: return L("Open the app that belongs to it")
        case .app: return L("Open an app")
        case .file: return L("Open a file or folder")
        case .website: return L("Open a website")
        case .shortcut: return L("Run a shortcut")
        }
    }
}

/// How a colour is written when it is copied.
enum CodeStyle: String, Codable, CaseIterable {
    case hex, rgb, hsl

    var title: String { rawValue.uppercased() }
}

enum ClockFace: String, Codable, CaseIterable {
    case ticks, numbers, hours, empty

    var title: String {
        switch self {
        case .ticks: return L("Lines")
        case .numbers: return L("Numbers")
        case .hours: return L("Only the hours")
        case .empty: return L("Nothing")
        }
    }
}

enum TimePart: String, Codable, CaseIterable {
    case all, hours, minutes

    var title: String {
        switch self {
        case .all: return L("Hours and minutes")
        case .hours: return L("Only the hours")
        case .minutes: return L("Only the minutes")
        }
    }
}

/// How today is marked in a calendar.
enum TodayMark: String, Codable, CaseIterable {
    case circle, square, ring, colour

    var title: String {
        switch self {
        case .circle: return L("Circle")
        case .square: return L("Square")
        case .ring: return L("Ring")
        case .colour: return L("Only the colour")
        }
    }
}

enum WeekStart: String, Codable, CaseIterable {
    case system, monday, sunday

    var title: String {
        switch self {
        case .system: return L("Like my Mac")
        case .monday: return L("Monday")
        case .sunday: return L("Sunday")
        }
    }
}

/// What a click opens.
struct Click: Codable, Hashable {
    var action = ButtonAction.app
    var target = ""

    init(_ action: ButtonAction = .app, _ target: String = "") { (self.action, self.target) = (action, target) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        action = c.value(.action, action); target = c.value(.target, target)
    }
}

enum CountStyle: String, Codable, CaseIterable {
    case number, unit, days, full

    var title: String {
        switch self {
        case .number: return L("Only the number")
        case .unit: return L("Only the word day or days")
        case .days: return L("Days")
        case .full: return L("Days, hours and minutes")
        }
    }
}

enum MoonPart: String, Codable, CaseIterable {
    case picture, name

    var title: String { self == .picture ? L("Picture") : L("Name") }
}

enum PhraseKind: String, Codable, CaseIterable {
    case proverb, greeting, own

    var title: String {
        switch self {
        case .proverb: return L("Saying of the day")
        case .greeting: return L("Greeting")
        case .own: return L("Your own texts")
        }
    }
}

enum StatStyle: String, Codable, CaseIterable {
    case text, ring, bar, graph

    var title: String {
        switch self {
        case .text: return L("Number")
        case .ring: return L("Ring")
        case .bar: return L("Bar")
        case .graph: return L("Graph")
        }
    }
}

enum HourStyle: String, Codable, CaseIterable {
    case system, h24, h12

    var title: String {
        switch self {
        case .system: return L("Like my Mac")
        case .h24: return L("24 hours")
        case .h12: return L("12 hours")
        }
    }
}

enum Side: String, Codable, CaseIterable {
    case leading, center, trailing

    var alignment: Alignment { self == .leading ? .leading : self == .center ? .center : .trailing }
    var text: TextAlignment { self == .leading ? .leading : self == .center ? .center : .trailing }
    var icon: String { self == .leading ? "text.alignleft" : self == .center ? "text.aligncenter" : "text.alignright" }
}

/// One part of a widget. All sizes are in points of the widget's own canvas,
/// measured from its top left corner.
struct Element: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind: ElementKind
    var x = 0.0, y = 0.0, width = 100.0, height = 40.0
    var rotation = 0.0
    var opacity = 1.0
    var shadow = false

    var color = Tint(.text)
    var color2 = Tint(.accent)
    var gradient = false

    /// "system", "rounded", "serif", "mono" or the name of an installed font family.
    var font = "rounded"
    var fontSize = 24.0
    var weight = 5
    var italic = false
    var uppercase = false
    var spacing = 0.0
    var align = Side.center

    var text = ""
    var hours = HourStyle.system
    var seconds = false
    var timeZone = ""
    var dateFormat = "EEEEdMMMM"
    var stat = StatKind.cpu
    var statStyle = StatStyle.ring
    var lineWidth = 8.0
    var symbol = "star.fill"
    var image = ""
    var fitsImage = false
    var ellipse = false
    var cornerRadius = 12.0

    var weather = WeatherPart.temperature
    var moment = Date(timeIntervalSince1970: 1_798_758_000)
    var yearly = false
    var countStyle = CountStyle.days
    var moon = MoonPart.picture
    /// Below the name of the moon: how long until the next phase.
    var showsNext = false
    var phrase = PhraseKind.proverb
    var reminders = false
    /// The calendars or lists that are left out.
    var hiddenCalendars: [String] = []
    /// A line below the reminders or tasks to type a new one.
    var canAdd = true
    /// The list new reminders go to; empty is the one of the Mac.
    var newList = ""
    var doneStyle = DoneStyle.bottom

    var action = ButtonAction.app
    /// A path, a web address or the name of a shortcut.
    var target = ""
    /// The icon of the app or file itself, instead of the symbol.
    var usesFileIcon = true
    var showsOwnIcon: Bool { usesFileIcon && (action == .app || action == .file) }
    var minutes = 25.0, breakMinutes = 5.0
    var code = CodeStyle.hex
    /// How long the moving colours take to come back to the start, in seconds.
    var duration = 20.0

    // Finer details. Their defaults look like a widget from before they existed.
    /// Direction of a gradient in degrees: 0 is downwards, 90 to the right.
    var angle = 45.0
    var shadowSize = 4.0, shadowStrength = 0.45
    var lineSpacing = 0.0
    var border = Tint(.text)
    var borderWidth = 0.0
    var face = ClockFace.ticks
    /// Weather symbols with a yellow sun and blue rain.
    var natural = false
    var openRing = false
    var roundEnds = true
    var trackOpacity = 0.2
    /// A bar in blocks; 0 is a smooth bar.
    var segments = 0
    var showsValue = true
    /// The name of the month above a calendar.
    var showsTitle = true
    var fadesWeekend = false
    var showsDays = true, showsStreak = true
    var blur = 0.0, saturation = 1.0, brightness = 0.0
    var sound = "Glass"
    /// Starts the break, and then the work, without a click.
    var goesOn = false

    /// A colour for a part that otherwise follows the others: the dial, the empty part of a ring, small text.
    var color3: Tint?
    var shadowColor = Tint(hex: "#000000FF")
    /// A background for just this element.
    var box: Tint?
    var boxOpacity = 0.25, boxRadius = 10.0, boxPadding = 4.0
    /// Words around a value: "Good morning" + ", Sam".
    var before = "", after = ""
    /// A date format of your own, as in "d MMM".
    var pattern = ""
    var part = TimePart.all
    var handWidth = 1.0
    var showsWeekdays = true, showsWeekNumbers = false
    var todayMark = TodayMark.circle
    var weekStart = WeekStart.system
    var dayCount = 5
    var showsLow = true, showsRain = false
    var showsWhen = true
    var rowSpace = 1.0
    var focusName = "", breakName = ""
    var showsIcon = true
    var tick = "checkmark.circle.fill"
    var swatchSize = 1.0
    var iconSize = 1.0
    var labelBeside = false
    /// Its place in the ready-made widget it came with; -1 when it was added later.
    var origin: Int?

    /// The other photos of an album, after `image`.
    var more: [String] = []
    /// Seconds until the next photo.
    var interval = 30.0
    var shuffles = false, fades = true, turnsOnClick = false
    /// Of a GIF.
    var speed = 1.0
    var player = MusicPlayer.any
    /// The cover of the song behind the whole widget, and how much darker it is.
    var coverFills = false, coverShade = 0.35
    /// The colours of the cover shine around the widget.
    var coverGlow = 0.0
    /// The colours of the whole widget made from the cover.
    var coverColours = CoverColours.off
    /// Which part of a music widget this is, and how it looks.
    var song = SongPart.all
    var coverLook = CoverLook.picture, spins = true
    var buttonLook = ButtonLook.plain, buttonSet = ButtonSet.three, endIcons = false
    var showsKnob = true
    var waveLook = WaveLook.middle, waveCount = 24
    var pet = PetKind.cat
    var folderLook = FolderLook.four
    /// How the meter is really drawn: not everything can be a ring, a bar or a graph.
    var drawn: StatStyle { stat.closed.contains(statStyle) ? .text : statStyle }

    init(_ kind: ElementKind) { self.kind = kind }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(try c.decode(ElementKind.self, forKey: .kind))
        id = c.value(.id, id)
        x = c.value(.x, x); y = c.value(.y, y)
        width = max(1, c.value(.width, width)); height = max(1, c.value(.height, height))
        rotation = c.value(.rotation, rotation); opacity = c.value(.opacity, opacity); shadow = c.value(.shadow, shadow)
        color = c.value(.color, color); color2 = c.value(.color2, color2); gradient = c.value(.gradient, gradient)
        font = c.value(.font, font); fontSize = max(1, c.value(.fontSize, fontSize)); weight = c.value(.weight, weight)
        italic = c.value(.italic, italic); uppercase = c.value(.uppercase, uppercase)
        spacing = c.value(.spacing, spacing); align = c.value(.align, align)
        text = c.value(.text, text); hours = c.value(.hours, hours); seconds = c.value(.seconds, seconds)
        timeZone = c.value(.timeZone, timeZone); dateFormat = c.value(.dateFormat, dateFormat)
        stat = c.value(.stat, stat); statStyle = c.value(.statStyle, statStyle); lineWidth = c.value(.lineWidth, lineWidth)
        symbol = c.value(.symbol, symbol); image = c.value(.image, image); fitsImage = c.value(.fitsImage, fitsImage)
        ellipse = c.value(.ellipse, ellipse); cornerRadius = c.value(.cornerRadius, cornerRadius)
        weather = c.value(.weather, weather); moment = c.value(.moment, moment); yearly = c.value(.yearly, yearly)
        countStyle = c.value(.countStyle, countStyle); moon = c.value(.moon, moon); showsNext = c.value(.showsNext, showsNext); phrase = c.value(.phrase, phrase); reminders = c.value(.reminders, reminders); hiddenCalendars = c.value(.hiddenCalendars, hiddenCalendars)
        // Widgets from before this existed stay as they were.
        canAdd = c.value(.canAdd, kind == .todo); newList = c.value(.newList, newList); doneStyle = c.value(.doneStyle, doneStyle)
        action = c.value(.action, action); target = c.value(.target, target); usesFileIcon = c.value(.usesFileIcon, usesFileIcon)
        minutes = min(max(1, c.value(.minutes, minutes)), 600); breakMinutes = min(max(1, c.value(.breakMinutes, breakMinutes)), 600)
        code = c.value(.code, code); duration = min(max(2, c.value(.duration, duration)), 600)
        angle = c.value(.angle, angle); shadowSize = c.value(.shadowSize, shadowSize); shadowStrength = c.value(.shadowStrength, shadowStrength)
        lineSpacing = c.value(.lineSpacing, lineSpacing); border = c.value(.border, border); borderWidth = c.value(.borderWidth, borderWidth)
        face = c.value(.face, face); natural = c.value(.natural, natural); openRing = c.value(.openRing, openRing); roundEnds = c.value(.roundEnds, roundEnds)
        trackOpacity = c.value(.trackOpacity, trackOpacity); segments = min(max(0, c.value(.segments, segments)), 60); showsValue = c.value(.showsValue, showsValue)
        showsTitle = c.value(.showsTitle, showsTitle); fadesWeekend = c.value(.fadesWeekend, fadesWeekend)
        showsDays = c.value(.showsDays, showsDays); showsStreak = c.value(.showsStreak, showsStreak)
        blur = c.value(.blur, blur); saturation = c.value(.saturation, saturation); brightness = c.value(.brightness, brightness)
        sound = c.value(.sound, sound); goesOn = c.value(.goesOn, goesOn)
        color3 = c.value(.color3, color3); shadowColor = c.value(.shadowColor, shadowColor)
        box = c.value(.box, box); boxOpacity = c.value(.boxOpacity, boxOpacity); boxRadius = c.value(.boxRadius, boxRadius); boxPadding = c.value(.boxPadding, boxPadding)
        before = c.value(.before, before); after = c.value(.after, after); pattern = c.value(.pattern, pattern); part = c.value(.part, part)
        handWidth = c.value(.handWidth, handWidth); showsWeekdays = c.value(.showsWeekdays, showsWeekdays); showsWeekNumbers = c.value(.showsWeekNumbers, showsWeekNumbers)
        todayMark = c.value(.todayMark, todayMark); weekStart = c.value(.weekStart, weekStart)
        dayCount = min(max(1, c.value(.dayCount, dayCount)), 7); showsLow = c.value(.showsLow, showsLow); showsRain = c.value(.showsRain, showsRain)
        showsWhen = c.value(.showsWhen, showsWhen); rowSpace = max(0.5, c.value(.rowSpace, rowSpace))
        focusName = c.value(.focusName, focusName); breakName = c.value(.breakName, breakName); showsIcon = c.value(.showsIcon, showsIcon)
        tick = c.value(.tick, tick); swatchSize = max(0.3, c.value(.swatchSize, swatchSize)); iconSize = max(0.1, c.value(.iconSize, iconSize)); labelBeside = c.value(.labelBeside, labelBeside)
        origin = c.value(.origin, origin)
        more = Array(c.value(.more, more).prefix(Images.most - 1)); interval = min(max(1, c.value(.interval, interval)), 86_400)
        shuffles = c.value(.shuffles, shuffles); fades = c.value(.fades, fades); turnsOnClick = c.value(.turnsOnClick, turnsOnClick)
        speed = min(max(0.1, c.value(.speed, speed)), 10); player = c.value(.player, player); pet = c.value(.pet, pet); folderLook = c.value(.folderLook, folderLook)
        coverFills = c.value(.coverFills, coverFills); coverGlow = min(max(0, c.value(.coverGlow, coverGlow)), 1); coverShade = min(max(0, c.value(.coverShade, coverShade)), 0.9)
        coverColours = c.value(.coverColours, coverColours); song = c.value(.song, song); coverLook = c.value(.coverLook, coverLook); spins = c.value(.spins, spins)
        buttonLook = c.value(.buttonLook, buttonLook); buttonSet = c.value(.buttonSet, buttonSet); endIcons = c.value(.endIcons, endIcons); showsKnob = c.value(.showsKnob, showsKnob)
        waveLook = c.value(.waveLook, waveLook); waveCount = min(max(3, c.value(.waveCount, waveCount)), 80)
    }

    var frame: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set { x = newValue.minX; y = newValue.minY; width = newValue.width; height = newValue.height }
    }
}

enum BackdropShape: String, Codable, CaseIterable {
    case none, rounded, capsule, cut, hexagon

    var title: String {
        switch self {
        case .none: return L("None")
        case .rounded: return L("Rectangle")
        case .capsule: return L("Round")
        case .cut: return L("Cut corners")
        case .hexagon: return L("Hexagon")
        }
    }
}

struct Backdrop: Codable, Hashable {
    var shape = BackdropShape.rounded
    var cornerRadius = 26.0
    var fill = Tint(.background)
    var fill2 = Tint(.accent)
    var gradient = false
    var opacity = 0.72
    var glass = true
    var border = Tint(.text)
    var borderWidth = 0.0
    var shadow = true
    var shadowSize = 7.0, shadowStrength = 0.35
    var angle = 45.0
    /// A thin light line along the edge, as on real glass.
    var edge = 0.16
    var shadowColor = Tint(hex: "#000000FF")
    /// Which corners are round: top left, top right, bottom right, bottom left.
    var corners = [true, true, true, true]
    /// A photo as the background.
    var image = ""
    var imageBlur = 0.0, imageDim = 0.2

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shape = c.value(.shape, shape); cornerRadius = c.value(.cornerRadius, cornerRadius)
        fill = c.value(.fill, fill); fill2 = c.value(.fill2, fill2); gradient = c.value(.gradient, gradient)
        opacity = c.value(.opacity, opacity); glass = c.value(.glass, glass)
        border = c.value(.border, border); borderWidth = c.value(.borderWidth, borderWidth); shadow = c.value(.shadow, shadow)
        shadowSize = c.value(.shadowSize, shadowSize); shadowStrength = c.value(.shadowStrength, shadowStrength); angle = c.value(.angle, angle)
        // Widgets from before this existed stay as they were.
        edge = c.value(.edge, 0)
        shadowColor = c.value(.shadowColor, shadowColor); corners = c.value(.corners, corners)
        if corners.count != 4 { corners = [true, true, true, true] }
        image = c.value(.image, image); imageBlur = c.value(.imageBlur, imageBlur); imageDim = c.value(.imageDim, imageDim)
    }
}

struct Widget: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var width = 170.0, height = 170.0
    var scale = 1.0
    var backdrop = Backdrop()
    var elements: [Element] = []
    var visible = true
    /// Colours of its own, instead of those of all widgets.
    var theme: Theme?
    /// The ready-made widget it started as, to go back to.
    var preset = ""
    var opacity = 1.0
    /// How much smaller the parts are to stay inside a round or cut shape.
    var inset = 1.0
    /// A click anywhere in the widget opens this.
    var click: Click?
    /// Behind the mountains or the person on the wallpaper, when those are clear.
    var isBehind = false
    /// Brought forward, above widgets that can be clicked, see `Layers.swift`.
    var isLifted = false
    /// Stays where it is, see `Locking.swift`.
    var isLocked = false
    /// Shares its place with others, or lies in the folder with this id, see `Stacks.swift`.
    var stack: Stack?
    var folder: UUID?

    /// The screen it belongs to, and its centre there from 0 to 1, so it keeps its
    /// place when the resolution changes or a screen is away for a while.
    var screen = ""
    var centerX = 0.5, centerY = 0.5
    /// In degrees, clockwise, see `Turning.swift`.
    var rotation = 0.0

    static let scales = 0.3...4.0
    var isInteractive: Bool { stack != nil || opensOnClick || elements.contains { $0.kind.isInteractive || $0.kind == .agenda && $0.reminders || $0.kind == .image && $0.turnsOnClick && $0.photos.count > 1 } }

    init(name: String) { self.name = name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: c.value(.name, "Widget"))
        id = c.value(.id, id)
        width = min(max(20, c.value(.width, width)), 2000); height = min(max(20, c.value(.height, height)), 2000)
        scale = min(max(Self.scales.lowerBound, c.value(.scale, scale)), Self.scales.upperBound)
        backdrop = c.value(.backdrop, backdrop)
        elements = try c.decodeIfPresent([Lenient<Element>].self, forKey: .elements)?.compactMap(\.value) ?? []
        visible = c.value(.visible, visible)
        theme = c.value(.theme, theme); preset = c.value(.preset, preset)
        opacity = c.value(.opacity, opacity); click = c.value(.click, click); isBehind = c.value(.isBehind, isBehind); isLifted = c.value(.isLifted, isLifted); isLocked = c.value(.isLocked, isLocked); stack = c.value(.stack, stack); folder = c.value(.folder, folder); inset = min(max(0.5, c.value(.inset, inset)), 1)
        screen = c.value(.screen, screen); centerX = c.value(.centerX, centerX); centerY = c.value(.centerY, centerY)
        rotation = Self.direction(c.value(.rotation, rotation))
        self = withPlainNumbers()
    }

    /// The design of the ready-made widget again. What someone filled in (names, photos, places) stays.
    func restored() -> Widget? {
        guard let original = Presets.original(self) else { return nil }
        var new = self
        (new.width, new.height, new.backdrop, new.theme) = (original.width, original.height, original.backdrop, nil)
        (new.preset, new.inset, new.opacity) = (original.preset, 1, 1)
        var old = elements
        new.elements = original.elements.map { part in
            guard let index = old.firstIndex(where: { $0.kind == part.kind && ($0.origin == nil || $0.origin == part.origin) }) else { return part }
            return part.keepingContent(of: old.remove(at: index))
        }
        return new
    }

    /// A copy that can live next to the original.
    func copied() -> Widget {
        var copy = self
        (copy.id, copy.stack, copy.folder, copy.isLocked) = (UUID(), nil, nil, false)
        for index in copy.elements.indices { copy.elements[index].id = UUID() }
        return copy
    }
}

/// Everything that is saved.
struct Document: Codable, Equatable {
    static let currentSchema = 1
    /// Widgets and parts that could not be read, for instance of a kind that only a newer Widiko knows.
    static var skipped = 0
    var schema = Document.currentSchema
    var theme = Theme()
    var widgets: [Widget] = []
    var showsWidgets = true
    /// The colours change along with the wallpaper.
    var followsWallpaper = false
    /// The letters all widgets have, also new ones; see `Typography.swift`. Empty: as each was designed.
    var letters = ""
    /// Templates someone made.
    var looks: [OwnLook] = []
    /// Whole widgets that were kept, to use again.
    var mine: [Widget] = []
    /// Which of the kept desktops this is, see `Desktops.swift`.
    var desktop: UUID?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = c.value(.schema, schema)
        theme = c.value(.theme, theme)
        widgets = try c.decode([Lenient<Widget>].self, forKey: .widgets).compactMap(\.value).withOwnNumbers
        showsWidgets = c.value(.showsWidgets, showsWidgets); followsWallpaper = c.value(.followsWallpaper, followsWallpaper); letters = c.value(.letters, letters).short(60); looks = c.value(.looks, [Lenient<OwnLook>]()).compactMap(\.value); mine = c.value(.mine, [Lenient<Widget>]()).compactMap(\.value); desktop = c.value(.desktop, desktop)
    }
}

// MARK: - Hex

extension NSColor {
    convenience init(hex: String) {
        var digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        if digits.count == 6 { digits += "FF" }
        let value = digits.count == 8 ? UInt32(digits, radix: 16) ?? 0xFF00FFFF : 0xFF00FFFF
        func part(_ shift: UInt32) -> CGFloat { CGFloat((value >> shift) & 0xFF) / 255 }
        self.init(srgbRed: part(24), green: part(16), blue: part(8), alpha: part(0))
    }

    var hex: String {
        let c = usingColorSpace(.sRGB) ?? .black
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent), byte(c.alphaComponent))
    }

    var luminance: Double {
        let c = usingColorSpace(.sRGB) ?? .black
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
    }
}

extension Color {
    init(hex: String) { self.init(nsColor: NSColor(hex: hex)) }
}
