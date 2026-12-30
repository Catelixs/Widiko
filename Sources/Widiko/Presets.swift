import Foundation

enum Category: String, CaseIterable {
    case clock, calendar, weather, system, tools, music, fun, text, photo

    var title: String {
        switch self {
        case .clock: return L("Clocks")
        case .calendar: return L("Date and agenda")
        case .weather: return L("Weather and sky")
        case .system: return L("System")
        case .tools: return L("Handy")
        case .music: return L("Music")
        case .fun: return L("Fun")
        case .text: return L("Text")
        case .photo: return L("Photos and colour")
        }
    }

    var icon: String {
        switch self {
        case .clock: return "clock"
        case .calendar: return "calendar"
        case .weather: return "cloud.sun"
        case .system: return "gauge.medium"
        case .tools: return "hand.tap"
        case .music: return "music.note"
        case .fun: return "pawprint"
        case .text: return "textformat"
        case .photo: return "photo"
        }
    }

    /// Follows from what is in the widget, so widgets of your own can be found the same way.
    static func of(_ widget: Widget) -> Set<Category> {
        var found = Set<Category>()
        for element in widget.elements {
            switch element.kind {
            case .time, .analogClock: found.insert(.clock)
            case .date, .calendar, .agenda, .countdown: found.insert(.calendar)
            case .weather, .moon: found.insert(.weather)
            case .stat: found.insert(element.stat.isClock ? .calendar : .system)
            case .image, .gradient: found.insert(.photo)
            case .button: found.formUnion(MusicPlayer.sites.contains { $0.address == element.target } ? [.tools, .music] : [.tools])
            case .timer, .habit, .todo, .wheel, .palette, .files, .clipboard, .folder: found.insert(.tools)
            case .music: found.insert(.music)
            case .plant, .pet, .game: found.insert(.fun)
            case .note: found.formUnion([.tools, .text])
            case .phrase: found.insert(.text)
            case .text, .symbol, .shape: break
            }
        }
        if found.isEmpty, widget.elements.contains(where: { $0.kind == .text }) { found.insert(.text) }
        return found
    }
}

/// A ready-made widget in the list.
struct Preset: Identifiable {
    let id: String
    let widget: Widget
    let category: Category?
    /// Other words people may look for, in both languages.
    let words: String
}

enum Search {
    private static func plain(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// Every word that was typed has to be found somewhere.
    static func matches(_ query: String, in texts: [String]) -> Bool {
        let all = plain(texts.joined(separator: " "))
        return plain(query).split(whereSeparator: \.isWhitespace).allSatisfy { all.contains($0) }
    }

    static func presets(_ query: String, _ category: Category?) -> [Preset] {
        Presets.shown.filter { preset in
            (category == nil || preset.category == category || (category == .text && preset.widget.elements.contains { $0.kind == .note })) && matches(query, in: [preset.id, preset.widget.name, preset.category?.title ?? "", preset.words])
        }
    }
}

/// Ready-made widgets, all designed for Widiko. They consist of the same elements the user
/// works with, so every one of them can be changed completely.
enum Presets {
    // Sizes that fit together with 16 points in between: two small ones are as wide as a wide one.
    private static let small = 170.0, wide = 356.0, flat = 77.0

    static var all: [Preset] {
        [
            preset("Start from scratch", nil, "empty new blank own leeg nieuw zelf eigen", 200, 200, [])
        ] + clocks + calendars + weather + system + tools + music + fun + texts + photos
    }

    private static var known: (language: String, day: Date, presets: [Preset]) = ("", .distantPast, [])

    /// The same list to look at and to choose from. It is made once: with new widgets every time, SwiftUI would build every
    /// picture of them again at each step of a drag. What goes to the desktop is always a copy. Some count the days, so it lasts a day.
    static var shown: [Preset] {
        let language = L("language code"), day = Calendar.current.startOfDay(for: Date())
        if known.language != language || known.day != day { known = (language, day, all) }
        return known.presets
    }

    private static var originals: (language: String, widgets: [String: Widget]) = ("", [:])

    /// The ready-made widget this one started as.
    static func original(_ widget: Widget) -> Widget? {
        let language = L("language code")
        if originals.widgets.isEmpty || originals.language != language { originals = (language, Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.widget) })) }
        return widget.preset.isEmpty ? originals.widgets.values.first { $0.name == widget.name } : originals.widgets[widget.preset]
    }

    static func widget(_ id: String) -> Widget { all.first { $0.id == id }!.widget }

    /// The first widgets on a new Mac: a clock with two widgets side by side below it.
    static func starter(on screen: CGSize) -> [Widget] {
        var a = widget("Clock with date"), b = widget("Month calendar"), c = widget("System")
        let gap = 16.0, left = (screen.width - b.width - gap - c.width) / 2, top = screen.height * 0.6
        a.centerY = 0.74
        b.centerX = (left + b.width / 2) / screen.width
        b.centerY = (top - b.height / 2) / screen.height
        c.centerX = (left + b.width + gap + c.width / 2) / screen.width
        c.centerY = (top - c.height / 2) / screen.height
        return [a, b, c]
    }

    private static func preset(_ name: String, _ category: Category?, _ words: String, _ width: Double, _ height: Double, _ elements: [Element],
                               _ adjust: (inout Backdrop) -> Void = { _ in }) -> Preset {
        var widget = Widget(name: L(name))
        widget.width = width
        widget.height = height
        widget.elements = elements
        for index in elements.indices { widget.elements[index].origin = index }
        adjust(&widget.backdrop)
        widget.preset = name
        widget.click = widget.firstClick
        return Preset(id: name, widget: widget, category: category, words: words)
    }

    static func element(_ kind: ElementKind, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ adjust: (inout Element) -> Void = { _ in }) -> Element {
        var element = Element(kind)
        (element.x, element.y, element.width, element.height) = (x, y, width, height)
        adjust(&element)
        return element
    }

    /// A line of text.
    private static func label(_ text: String, _ x: Double, _ y: Double, _ width: Double, _ size: Double, _ align: Side = .center, _ role: Role = .muted, weight: Int = 5) -> Element {
        element(.text, x, y, width, size * 1.6) { $0.text = text; $0.fontSize = size; $0.align = align; $0.color = Tint(role); $0.weight = weight }
    }

    /// A thin line between rows.
    private static func rule(_ x: Double, _ y: Double, _ width: Double) -> Element {
        element(.shape, x, y, width, 1) { $0.color = Tint(.muted); $0.opacity = 0.22; $0.cornerRadius = 0 }
    }

    // MARK: Clocks

    private static let cities = [("New York", "America/New_York"), ("London", "Europe/London"), ("Tokyo", "Asia/Tokyo")]

    private static var clocks: [Preset] {
        [
            preset("Clock", .clock, "digital time tijd digitaal", wide, small, [
                element(.date, 22, 18, 312, 26) { $0.fontSize = 17; $0.weight = 5; $0.align = .leading; $0.color = Tint(.accent) },
                element(.time, 20, 44, 316, 112) { $0.fontSize = 104; $0.weight = 6; $0.spacing = -2; $0.align = .leading }
            ]),
            preset("Clock with date", .clock, "big digital time groot tijd datum digitaal", 420, 180, [
                element(.time, 10, 5, 400, 125) { $0.fontSize = 120; $0.weight = 6; $0.spacing = -2; $0.shadow = true; $0.shadowSize = 8; $0.shadowStrength = 0.35 },
                element(.date, 10, 132, 400, 34) { $0.fontSize = 25; $0.weight = 4; $0.shadow = true; $0.shadowStrength = 0.5 }
            ]) { $0.shape = .none },
            preset("Clock with hands", .clock, "analog round time analoog rond wijzers tijd", small, small, [
                element(.analogClock, 12, 12, 146, 146) { $0.seconds = true; $0.color2 = Tint(.accent2) }
            ]) { $0.shape = .capsule },
            preset("Clock with numbers", .clock, "analog time numerals analoog cijfers wijzers tijd", small, small, [
                element(.analogClock, 11, 11, 148, 148) { $0.face = .numbers; $0.seconds = true; $0.weight = 5 }
            ]),
            preset("Hours above minutes", .clock, "stacked digital time tijd gestapeld onder elkaar digitaal uren minuten", small, small, [
                element(.time, 12, 14, 146, 74) { $0.part = .hours; $0.fontSize = 82; $0.weight = 7; $0.spacing = -2 },
                element(.time, 12, 82, 146, 74) { $0.part = .minutes; $0.fontSize = 82; $0.weight = 7; $0.spacing = -2; $0.color = Tint(.accent) }
            ]),
            preset("Clock with seconds", .clock, "exact time precies tijd", wide, flat, [
                element(.time, 20, 6, 316, 65) { $0.fontSize = 50; $0.weight = 5; $0.seconds = true; $0.spacing = 1 }
            ]),
            preset("World clock", .clock, "city time zone abroad stad tijdzone buitenland wereldtijd", wide, small, cities.enumerated().flatMap { row, city in
                let y = 16 + Double(row) * 48
                return [
                    element(.text, 22, y, 180, 42) { $0.text = L(city.0); $0.fontSize = 18; $0.align = .leading; $0.weight = 4 },
                    element(.time, 204, y, 130, 42) { $0.timeZone = city.1; $0.fontSize = 28; $0.align = .trailing; $0.weight = 6 }
                ] + (row < 2 ? [rule(22, y + 44.5, 312)] : [])
            }),
            preset("Three cities", .clock, "analog world city time zone analoog wereldklok stad tijdzone", wide, small, cities.enumerated().flatMap { column, city in
                let x = 22 + Double(column) * 108
                return [element(.analogClock, x, 20, 96, 96) { $0.timeZone = city.1; $0.face = .hours; $0.color2 = Tint(.accent) }, label(L(city.0), x - 4, 124, 104, 14, .center, .text)]
            })
        ]
    }

    // MARK: Date and agenda

    /// The next time it is this day.
    private static func soon(_ month: Int, _ day: Int) -> Date {
        Calendar.current.nextDate(after: Date(), matching: DateComponents(month: month, day: day), matchingPolicy: .nextTime) ?? Date()
    }

    private static func countdown(_ name: String, _ words: String, _ symbol: String, _ caption: String, _ date: Date, yearly: Bool, _ role: Role) -> Preset {
        preset(name, .calendar, "countdown count days until aftellen dagen nog " + words, small, small, [
            element(.shape, 18, 18, 34, 34) { $0.ellipse = true; $0.color = Tint(role); $0.opacity = 0.2 },
            element(.symbol, 26, 26, 18, 18) { $0.symbol = symbol; $0.color = Tint(role) },
            element(.countdown, 17, 54, 136, 58) { $0.moment = date; $0.yearly = yearly; $0.countStyle = .number; $0.fontSize = 54; $0.weight = 6; $0.spacing = -1; $0.align = .leading },
            element(.countdown, 18, 110, 134, 20) { $0.moment = date; $0.yearly = yearly; $0.countStyle = .unit; $0.fontSize = 15; $0.weight = 6; $0.align = .leading },
            label(caption, 18, 130, 134, 14, .leading)
        ])
    }

    private static func passed(_ name: String, _ stat: StatKind, _ words: String, _ role: Role, _ segments: Int) -> Preset {
        preset(name, .calendar, "progress voortgang percentage " + words, wide, flat, [
            label(stat.title, 20, 13, 200, 16, .leading, .text),
            element(.stat, 236, 12, 100, 28) { $0.stat = stat; $0.statStyle = .text; $0.fontSize = 20; $0.align = .trailing; $0.weight = 6 },
            element(.stat, 20, 48, 316, 12) { $0.stat = stat; $0.statStyle = .bar; $0.segments = segments; $0.color2 = Tint(role) }
        ])
    }

    private static func dayNumber(_ x: Double, _ width: Double, _ align: Side) -> [Element] {
        [
            element(.date, x, 17, width, 22) { $0.dateFormat = "EEEE"; $0.fontSize = 15; $0.weight = 6; $0.align = align; $0.color = Tint(.accent2) },
            element(.date, x - 1, 38, width, 82) { $0.dateFormat = "d"; $0.fontSize = 78; $0.weight = 6; $0.spacing = -2; $0.align = align },
            element(.date, x, 126, width, 24) { $0.dateFormat = "MMMM"; $0.fontSize = 17; $0.align = align; $0.color = Tint(.muted) }
        ]
    }

    private static var calendars: [Preset] {
        [
            preset("Month calendar", .calendar, "days month datum dagen maand", small, small, [element(.calendar, 12, 11, 146, 148) { $0.fadesWeekend = true }]),
            preset("Large month calendar", .calendar, "days month big datum dagen maand groot", wide, wide, [element(.calendar, 20, 18, 316, 320) { $0.fadesWeekend = true }]),
            preset("Day", .calendar, "today date vandaag datum", small, small, dayNumber(19, 134, .leading)),
            preset("Day and month", .calendar, "today calendar date vandaag kalender datum", wide, small, dayNumber(20, 142, .leading) + [
                element(.calendar, 182, 13, 158, 146) { $0.showsTitle = false; $0.fadesWeekend = true }
            ]),
            preset("Date with week number", .calendar, "week number weeknummer datum", wide, flat, [
                element(.date, 20, 11, 316, 32) { $0.fontSize = 24; $0.weight = 6; $0.align = .leading },
                element(.date, 20, 43, 316, 22) { $0.dateFormat = "w"; $0.fontSize = 15; $0.align = .leading; $0.color = Tint(.accent) }
            ]),
            preset("Appointments", .calendar, "agenda events meeting calendar afspraken afspraak vergadering kalender", wide, small, dayNumber(20, 118, .leading) + [
                element(.agenda, 152, 18, 188, 138) { $0.fontSize = 14 }
            ]),
            preset("Reminders", .calendar, "todo to-do tasks list taken takenlijst lijst herinneringen boodschappen", wide, small, [
                label(L("To do"), 20, 14, 300, 15, .leading, .accent, weight: 6),
                element(.agenda, 20, 43, 316, 113) { $0.reminders = true; $0.fontSize = 16; $0.color2 = Tint(.accent) }
            ]),
            countdown("Days until New Year", "oud en nieuw jaarwisseling party feest", "party.popper.fill", L("until New Year"), soon(1, 1), yearly: true, .accent2),
            countdown("Days until Christmas", "kerst kerstmis holiday feestdag", "gift.fill", L("until Christmas"), soon(12, 25), yearly: true, .accent),
            countdown("Days until your holiday", "vacation trip travel vakantie reis", "airplane", L("until my holiday"), soon(7, 15), yearly: false, .accent),
            countdown("Days until a birthday", "birthday party verjaardag jarig feest", "birthday.cake.fill", L("until the birthday"), soon(6, 1), yearly: true, .accent2),
            passed("Year so far", .year, "year jaar", .accent, 12), passed("Day so far", .day, "day dag vandaag", .accent2, 24)
        ]
    }

    // MARK: Weather and sky

    private static func weatherPart(_ part: WeatherPart, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ size: Double, _ align: Side = .center, _ role: Role = .text, weight: Int = 5) -> Element {
        element(.weather, x, y, width, height) { $0.weather = part; $0.fontSize = size; $0.align = align; $0.color = Tint(role); $0.weight = weight }
    }

    /// The licence of the data asks for the source where it is shown.
    private static func source(_ x: Double, _ y: Double, _ width: Double, _ align: Side = .leading) -> Element {
        element(.text, x, y, width, 12) { $0.text = "Open-Meteo.com"; $0.fontSize = 8; $0.align = align; $0.color = Tint(.muted); $0.opacity = 0.7 }
    }

    private static func fact(_ part: WeatherPart, _ symbol: String, _ x: Double, _ hex: String) -> [Element] {
        [
            element(.symbol, x + 35, 30, 30, 30) { $0.symbol = symbol; $0.color = Tint(hex: hex) },
            weatherPart(part, x, 70, 100, 36, 25, weight: 6), label(part.title, x, 106, 100, 13)
        ]
    }

    private static func sunRow(_ part: WeatherPart, _ symbol: String, _ y: Double, _ hex: String) -> [Element] {
        [
            element(.symbol, 18, y + 5, 36, 30) { $0.symbol = symbol; $0.color = Tint(hex: hex) },
            weatherPart(part, 66, y - 3, 90, 28, 23, .leading, weight: 6), label(part.title, 66, y + 23, 92, 12, .leading)
        ]
    }

    private static func natural(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Element {
        element(.weather, x, y, width, height) { $0.weather = .symbol; $0.natural = true }
    }

    private static func sunPath(_ width: Double) -> Element {
        element(.weather, 0, 0, width, small) { $0.weather = .sunPath; $0.natural = true; $0.color = Tint(hex: "#FFD35CFF"); $0.color2 = Tint(hex: "#FFFFFFFF"); $0.cornerRadius = 26 }
    }

    /// Words on the ground below the sky, which is always dark.
    private static func onGround(_ part: WeatherPart, _ x: Double, _ y: Double, _ width: Double, _ size: Double, _ align: Side, weight: Int = 5, opacity: Double = 1) -> Element {
        element(.weather, x, y, width, size * 1.5) { $0.weather = part; $0.fontSize = size; $0.align = align; $0.weight = weight; $0.color = Tint(hex: "#FFFFFFFF"); $0.opacity = opacity }
    }

    private static func sourceOnGround(_ width: Double) -> Element {
        element(.text, 18, 153, width - 36, 11) { $0.text = "Open-Meteo.com"; $0.fontSize = 8; $0.color = Tint(hex: "#FFFFFFFF"); $0.opacity = 0.55 }
    }

    private static var weather: [Preset] {
        [
            preset("Weather now", .weather, "temperature forecast temperatuur weerbericht graden", small, small, [
                weatherPart(.place, 18, 15, 134, 21, 15, .leading, weight: 6), weatherPart(.temperature, 17, 35, 84, 56, 44, .leading, weight: 5),
                natural(110, 44, 42, 38), weatherPart(.condition, 18, 95, 134, 21, 15, .leading),
                weatherPart(.highLow, 18, 116, 134, 20, 14, .leading, .muted), source(18, 144, 134)
            ]),
            preset("Weather in the coming days", .weather, "forecast week temperature voorspelling weerbericht temperatuur", wide, small, [
                natural(20, 16, 42, 34), weatherPart(.temperature, 74, 11, 90, 44, 35, .leading, weight: 5),
                weatherPart(.place, 166, 13, 170, 21, 15, .trailing, weight: 6), weatherPart(.condition, 166, 33, 170, 19, 13, .trailing, .muted),
                element(.weather, 12, 58, 332, 90) { $0.weather = .forecast; $0.natural = true }, source(20, 153, 316, .trailing)
            ]),
            preset("Small weather", .weather, "temperature compact temperatuur klein", small, flat, [
                natural(20, 18, 46, 36), weatherPart(.temperature, 78, 10, 74, 46, 36, .leading, weight: 6), source(78, 57, 80)
            ]),
            preset("Rain and wind", .weather, "umbrella humidity regen paraplu vochtigheid", wide, small,
                   fact(.rain, "umbrella.fill", 18, "#4AA8FFFF") + fact(.wind, "wind", 128, "#5CC9B5FF") + fact(.humidity, "humidity.fill", 238, "#7C9CFFFF") + [source(18, 146, 320, .center)]),
            preset("Sunrise and sunset", .weather, "sun zon zonsopkomst zonsondergang", small, small,
                   sunRow(.sunrise, "sunrise.fill", 24, "#FFB62EFF") + sunRow(.sunset, "sunset.fill", 86, "#FF7E5AFF") + [source(18, 146, 134)]),
            preset("Path of the sun", .weather, "sun moon sky arc day night light zon maan zonneboog boog lucht dag nacht licht zonsopkomst zonsondergang", small, small, [
                sunPath(small), onGround(.light, 12, 114, 146, 13, .center, weight: 6), onGround(.pathStart, 18, 133, 60, 11, .leading, opacity: 0.8), onGround(.pathEnd, 92, 133, 60, 11, .trailing, opacity: 0.8), sourceOnGround(small)
            ]),
            preset("Large path of the sun", .weather, "sun moon sky arc day night light zon maan zonneboog boog lucht dag nacht licht groot", wide, small, [
                sunPath(wide), onGround(.pathStart, 20, 123, 80, 15, .leading, weight: 6), onGround(.light, 98, 123, 160, 15, .center, weight: 6), onGround(.pathEnd, 256, 123, 80, 15, .trailing, weight: 6), sourceOnGround(wide)
            ]),
            preset("Moon", .weather, "phase night sky maanstand nacht hemel maan", small, small, [
                element(.moon, 38, 14, 94, 94) { $0.color = Tint(hex: "#F3F1EAFF"); $0.color2 = Tint(hex: "#B9B7B0FF") }, element(.moon, 10, 114, 150, 42) { $0.moon = .name; $0.fontSize = 14; $0.showsNext = true }
            ])
        ]
    }

    // MARK: System

    private static func gauge(_ name: String, _ stat: StatKind, _ symbol: String, _ words: String, _ role: Role) -> Preset {
        preset(name, .system, words, small, small, [
            element(.stat, 27, 18, 116, 116) { $0.stat = stat; $0.fontSize = 27; $0.lineWidth = 11; $0.weight = 6; $0.openRing = true; $0.color2 = Tint(role) },
            element(.symbol, 76, 108, 18, 18) { $0.symbol = symbol; $0.color = Tint(role) },
            label(stat.title, 15, 130, 140, 15, .center, .text)
        ])
    }

    private static func meter(_ stat: StatKind, _ x: Double, _ role: Role) -> [Element] {
        [
            element(.stat, x, 20, 92, 92) { $0.stat = stat; $0.fontSize = 21; $0.lineWidth = 9; $0.color2 = Tint(role); $0.weight = 6 },
            label(stat.title, x - 6, 122, 104, 14)
        ]
    }

    private static func bar(_ stat: StatKind, _ symbol: String, _ row: Int, _ role: Role) -> [Element] {
        let y = 18 + Double(row) * 35
        return [
            element(.symbol, 20, y + 4, 22, 20) { $0.symbol = symbol; $0.color = Tint(role) },
            label(stat.title, 52, y + 2, 94, 15, .leading, .text),
            element(.stat, 150, y + 9, 130, 10) { $0.stat = stat; $0.statStyle = .bar; $0.color2 = Tint(role) },
            element(.stat, 284, y, 52, 28) { $0.stat = stat; $0.statStyle = .text; $0.fontSize = 16; $0.align = .trailing; $0.weight = 6 }
        ]
    }

    private static func traffic(_ stat: StatKind, _ symbol: String, _ y: Double, _ role: Role) -> [Element] {
        [
            element(.symbol, 18, y + 5, 28, 28) { $0.symbol = symbol; $0.color = Tint(role) },
            element(.stat, 58, y - 3, 98, 27) { $0.stat = stat; $0.statStyle = .text; $0.fontSize = 19; $0.align = .leading; $0.weight = 6 },
            label(stat.title, 58, y + 22, 98, 12, .leading)
        ]
    }

    private static func graph(_ name: String, _ stat: StatKind, _ words: String, _ role: Role) -> Preset {
        preset(name, .system, "graph history chart grafiek verloop " + words, wide, small, [
            label(stat.title, 22, 16, 200, 16, .leading, .text, weight: 6),
            element(.stat, 236, 15, 98, 28) { $0.stat = stat; $0.statStyle = .text; $0.fontSize = 20; $0.align = .trailing; $0.weight = 6 },
            element(.stat, 22, 54, 312, 96) { $0.stat = stat; $0.statStyle = .graph; $0.showsValue = false; $0.lineWidth = 3; $0.color2 = Tint(role); $0.trackOpacity = 0.25 }
        ])
    }

    private static var system: [Preset] {
        [
            preset("System", .system, "cpu processor memory ram disk storage geheugen opslag schijf", wide, small, meter(.cpu, 22, .accent) + meter(.memory, 132, .accent2) + meter(.disk, 242, .text)),
            gauge("Processor", .cpu, "cpu", "chip speed snelheid", .accent),
            gauge("Memory", .memory, "memorychip", "ram geheugen", .accent2),
            gauge("Storage", .disk, "internaldrive.fill", "disk ssd space schijf ruimte opslag", .accent),
            preset("Battery", .system, "power charge accu stroom opladen", wide, flat, [
                element(.symbol, 20, 17, 18, 22) { $0.symbol = "bolt.fill"; $0.color = Tint(.accent) },
                label(StatKind.battery.title, 48, 15, 180, 16, .leading, .text),
                element(.stat, 246, 13, 90, 28) { $0.stat = .battery; $0.statStyle = .text; $0.fontSize = 20; $0.align = .trailing; $0.weight = 6 },
                element(.stat, 20, 49, 316, 12) { $0.stat = .battery; $0.statStyle = .bar; $0.segments = 20 }
            ]),
            preset("Internet speed", .system, "network wifi download upload netwerk internet snelheid", small, small,
                   traffic(.download, "arrow.down.circle.fill", 30, .accent) + [rule(18, 85, 134)] + traffic(.upload, "arrow.up.circle.fill", 102, .accent2)),
            preset("My Mac", .system, "everything overview dashboard alles overzicht", wide, small,
                   bar(.cpu, "cpu", 0, .accent) + bar(.memory, "memorychip", 1, .accent2) + bar(.disk, "internaldrive.fill", 2, .accent) + bar(.battery, "bolt.fill", 3, .accent2)),
            graph("Processor over time", .cpu, "cpu chip speed snelheid", .accent),
            preset("Internet over time", .system, "graph history chart network wifi download upload grafiek verloop netwerk snelheid", wide, small, [(StatKind.download, 22.0, Role.accent), (.upload, 188, .accent2)].flatMap { stat, x, role in
                [
                    label(stat.title, x, 16, 146, 14, .leading), element(.stat, x, 36, 146, 28) { $0.stat = stat; $0.statStyle = .text; $0.fontSize = 20; $0.align = .leading; $0.weight = 6 },
                    element(.stat, x, 74, 146, 76) { $0.stat = stat; $0.statStyle = .graph; $0.showsValue = false; $0.lineWidth = 2.5; $0.color2 = Tint(role); $0.trackOpacity = 0.25 }
                ]
            })
        ]
    }

    // MARK: Handy

    private static func opens(_ action: ButtonAction, _ target: String, _ text: String, _ symbol: String? = nil, _ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Element {
        element(.button, x, y, width, height) {
            $0.action = action; $0.target = target; $0.text = text; $0.fontSize = 12
            if let symbol { $0.symbol = symbol; $0.usesFileIcon = false }
        }
    }

    private static var tools: [Preset] {
        let apps = ["Mail", "Calendar", "Notes", "Photos", "Music", "Reminders", "Calculator", "System Settings"].map { "/System/Applications/\($0).app" }
        let folders = [("~/Downloads", L("Downloads"), "arrow.down.circle.fill"), ("~/Documents", L("Documents"), "doc.fill"), ("~/Desktop", L("Desktop"), "menubar.dock.rectangle"), ("~", L("Home folder"), "house.fill")]
        return [
            preset("Folder", .tools, "group stack open close launcher map groep stapel openen sluiten uitklappen bundel", small, small, [
                element(.folder, 28, 16, 114, 114) { $0.symbol = "folder.fill"; $0.color2 = Tint(.accent) }, label(L("Folder"), 12, 137, 146, 14, .center, .text)
            ]),
            preset("Files at hand", .tools, "shelf drop files folders stash bestanden mappen neerzetten slepen plank snel", wide, small, [element(.files, 18, 18, 320, 136) { $0.fontSize = 11 }]),
            preset("Copied texts", .tools, "clipboard history copy paste klembord geschiedenis kopieren plakken knippen", wide, small, [element(.clipboard, 20, 14, 316, 142) { $0.fontSize = 14 }]),
            preset("My apps", .tools, "launcher dock shortcut open start buttons programma knoppen snelkoppeling openen hub", wide, small,
                   apps.enumerated().map { opens(.app, $1, $1.hasSuffix("System Settings.app") ? L("Settings") : Element.name(ofTarget: $1), nil, 17 + Double($0 % 4) * 83, 16 + Double($0 / 4) * 71, 73, 66) }),
            preset("App bar", .tools, "launcher dock apps shortcut open buttons programma knoppen snelkoppeling hub balk", wide, flat,
                   apps.prefix(6).enumerated().map { opens(.app, $1, "", nil, 17 + Double($0) * 55, 14, 49, 49) }),
            preset("My folders", .tools, "files finder downloads documents launcher mappen bestanden snelkoppeling hub", small, small, folders.enumerated().map { index, folder in
                var button = opens(.file, folder.0, folder.1, folder.2, 14 + Double(index % 2) * 73, 18 + Double(index / 2) * 70, 69, 62)
                button.color2 = Tint(index % 3 == 0 ? .accent : .accent2)
                return button
            }),
            preset("Note", .tools, "sticky memo remember write quick text notitie briefje memo onthouden schrijven", 200, 200, [
                element(.note, 14, 16, 172, 168) { $0.fontSize = 17; $0.align = .leading; $0.color = Tint(hex: "#3B3420FF") }
            ]) { $0.fill = Tint(hex: "#FFE27AFF"); $0.opacity = 1; $0.glass = false; $0.edge = 0; $0.cornerRadius = 6 },
            preset("To-do list", .tools, "todo tasks checklist shopping list taken takenlijst afvinken boodschappen lijstje", wide, 230, [
                label(L("To do"), 20, 14, 300, 15, .leading, .accent, weight: 6),
                element(.todo, 20, 42, 316, 174) { $0.fontSize = 16; $0.color2 = Tint(.accent) }
            ]),
            preset("Focus timer", .tools, "pomodoro concentrate work break stopwatch concentreren werken pauze wekker", small, small, [
                element(.timer, 14, 14, 142, 142) { $0.fontSize = 34; $0.weight = 6; $0.lineWidth = 9 }
            ]),
            preset("Habits", .tools, "goals routine tracker streak gewoontes doelen bijhouden dagelijks", wide, small, [
                label(L("Every day"), 20, 14, 200, 15, .leading, .accent, weight: 6)
            ] + [L("Drink water"), L("Go for a walk"), L("Read")].enumerated().map { row, name in
                element(.habit, 20, 45 + Double(row) * 37, 316, 34) { $0.text = name; $0.fontSize = 16 }
            }),
            preset("Wheel of choices", .tools, "decision random spin choose fun keuzewiel rad kiezen draaien toeval beslissen", 230, 230, [
                element(.wheel, 14, 14, 202, 202) { $0.text = [L("Pizza"), L("Pasta"), L("Soup"), L("Salad"), L("Rice"), L("Pancakes")].joined(separator: "\n"); $0.fontSize = 15 }
            ]) { $0.shape = .capsule },
            preset("Colour picker", .tools, "color hex rgb palette eyedropper designer pipet kleur palet kleurcode", wide, small, [
                element(.palette, 20, 18, 316, 134) { $0.fontSize = 17; $0.weight = 6 }
            ])
        ]
    }

    // MARK: Fun

    private static func plant(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Element {
        element(.plant, x, y, width, height) { $0.color = Tint(hex: "#FF8FA3FF"); $0.color2 = Tint(hex: "#5FB36BFF") }
    }

    private static func pet(_ name: String, _ kind: PetKind, _ fur: String, _ words: String) -> Preset {
        preset(name, .fun, "pet animal buddy huisdier dier maatje aaien " + words, small, small, [element(.pet, 19, 17, 132, 132) { $0.pet = kind; $0.color = Tint(hex: fur); $0.color2 = Tint(.accent) }])
    }

    private static var fun: [Preset] {
        [
            preset("Plant that grows with you", .fun, "plant flower garden habits grow bloem gewoontes groeien tuin", wide, small, [plant(14, 12, 122, 146)] + [L("Drink water"), L("Go for a walk"), L("Read")].enumerated().map { row, name in
                element(.habit, 146, 24 + Double(row) * 43, 190, 36) { $0.text = name; $0.fontSize = 15; $0.showsDays = false; $0.color2 = Tint(hex: "#5FB36BFF") }
            }),
            preset("Plant", .fun, "flower garden habits grow bloem gewoontes groeien tuin", small, small, [plant(24, 10, 122, 148)]),
            pet("Cat", .cat, "#F2A65AFF", "kitten kat poes"), pet("Dog", .dog, "#D9A878FF", "puppy hond"), pet("Rabbit", .bunny, "#E9E4DFFF", "bunny konijn haas"), pet("Bear", .bear, "#9C6B4AFF", "teddy beer"),
            preset("Three in a row", .fun, "game tic tac toe play spel boter kaas en eieren spelen", small, small, [element(.game, 16, 13, 138, 146) { $0.fontSize = 14; $0.weight = 6 }])
        ]
    }

    // MARK: Text and photos

    private static var texts: [Preset] {
        [
            preset("Text", .text, "own words quote eigen woorden citaat", wide, small, [
                element(.text, 26, 18, 304, 134) { $0.text = L("Make today a good day."); $0.font = "serif"; $0.fontSize = 36; $0.weight = 4; $0.italic = true; $0.lineSpacing = 2 }
            ]),
            preset("Saying of the day", .text, "quote proverb wisdom spreuk gezegde citaat wijsheid", wide, small, [
                element(.symbol, 22, 22, 26, 22) { $0.symbol = "quote.opening"; $0.color = Tint(.accent) },
                element(.phrase, 22, 54, 312, 94) { $0.font = "serif"; $0.fontSize = 26; $0.weight = 4; $0.align = .leading; $0.lineSpacing = 2 }
            ]),
            preset("Your own quotes", .text, "quotes messages daily eigen teksten citaten berichten per dag", wide, small, [
                element(.symbol, 22, 22, 26, 22) { $0.symbol = "heart.fill"; $0.color = Tint(.accent2) },
                element(.phrase, 22, 54, 312, 94) { $0.phrase = .own; $0.text = [L("You are doing great."), L("One step at a time."), L("Make today a good day.")].joined(separator: "\n"); $0.fontSize = 26; $0.weight = 5; $0.align = .leading }
            ]),
            preset("Greeting", .text, "hello good morning welcome hallo goedemorgen welkom groet", 420, 110, [
                element(.phrase, 10, 6, 400, 62) { $0.phrase = .greeting; $0.fontSize = 50; $0.weight = 6; $0.spacing = -0.5; $0.shadow = true; $0.shadowSize = 7; $0.shadowStrength = 0.4 },
                element(.date, 10, 70, 400, 30) { $0.fontSize = 20; $0.weight = 4; $0.shadow = true; $0.shadowStrength = 0.5 }
            ]) { $0.shape = .none }
        ]
    }

    private static let white = Tint(hex: "#FFFFFFFF")

    private static var photos: [Preset] {
        /// Fills the whole widget, with a thin light edge.
        func photo(_ width: Double, _ height: Double, _ adjust: (inout Element) -> Void = { _ in }) -> Element {
            element(.image, 0, 0, width, height) { $0.cornerRadius = 26; $0.border = Tint(hex: "#FFFFFF40"); $0.borderWidth = 1; adjust(&$0) }
        }
        /// Darker towards the bottom, so white text can always be read.
        func shade(_ width: Double, _ height: Double) -> Element {
            element(.shape, 0, 0, width, height) { $0.cornerRadius = 26; $0.gradient = true; $0.angle = 0; $0.color = Tint(hex: "#00000000"); $0.color2 = Tint(hex: "#000000A6") }
        }
        return [
            preset("Photo", .photo, "picture image frame foto afbeelding lijst", wide, small, [photo(wide, small)]),
            preset("Photo album", .photo, "pictures images slideshow photos foto's afbeeldingen diavoorstelling wisselen album", wide, small, [photo(wide, small) { $0.text = "1/8"; $0.turnsOnClick = true }]),
            preset("GIF", .photo, "animated moving picture animation bewegend plaatje animatie", small, small, [photo(small, small) { $0.text = "GIF" }]) { $0.opacity = 0; $0.glass = false },
            preset("Round photo", .photo, "picture image circle foto afbeelding rond cirkel", small, small, [photo(small, small) { $0.ellipse = true }]) { $0.shape = .capsule },
            preset("Photo with caption", .photo, "polaroid picture memory foto onderschrift herinnering", small, 204, [
                element(.image, 11, 11, 148, 148) { $0.cornerRadius = 2; $0.color = Tint(hex: "#333333FF") },
                element(.text, 11, 165, 148, 30) { $0.text = L("A good memory"); $0.font = "serif"; $0.italic = true; $0.fontSize = 15; $0.weight = 4; $0.color = Tint(hex: "#333333FF") }
            ]) { $0.fill = Tint(hex: "#FCFBF8FF"); $0.opacity = 1; $0.glass = false; $0.edge = 0; $0.cornerRadius = 4 },
            preset("Photo with clock", .photo, "picture image time foto afbeelding tijd klok", wide, small, [
                photo(wide, small), shade(wide, small),
                element(.time, 20, 78, 200, 56) { $0.fontSize = 50; $0.weight = 6; $0.spacing = -1; $0.align = .leading; $0.color = white },
                element(.date, 21, 131, 300, 24) { $0.fontSize = 16; $0.align = .leading; $0.color = white; $0.opacity = 0.9 }
            ]),
            preset("Mood board", .photo, "moodboard collage inspiration photos inspiratie sfeer foto's collage plakboek", wide, 260, [
                element(.image, 20, 20, 150, 112) { $0.cornerRadius = 8; $0.rotation = -3; $0.border = white; $0.borderWidth = 4; $0.shadow = true },
                element(.image, 184, 16, 152, 132) { $0.cornerRadius = 8; $0.rotation = 2; $0.border = white; $0.borderWidth = 4; $0.shadow = true },
                element(.image, 26, 142, 116, 100) { $0.cornerRadius = 8; $0.rotation = 2.5; $0.border = white; $0.borderWidth = 4; $0.shadow = true },
                element(.image, 154, 158, 110, 84) { $0.cornerRadius = 8; $0.rotation = -2; $0.border = white; $0.borderWidth = 4; $0.shadow = true }
            ] + [Role.accent, .accent2, .text].enumerated().map { row, role in element(.shape, 290, 164 + Double(row) * 27, 22, 22) { $0.ellipse = true; $0.cornerRadius = 5; $0.color = Tint(role) } }),
            preset("Moving colours", .photo, "gradient animated dynamic kleurverloop bewegend animatie", wide, small, [
                element(.gradient, 0, 0, wide, small) { $0.color = Tint(hex: "#FF9A62FF"); $0.color2 = Tint(hex: "#8A4FE0FF"); $0.cornerRadius = 26 }
            ]) { $0.opacity = 0; $0.glass = false },
            preset("Clock on moving colours", .photo, "gradient animated time kleurverloop bewegend tijd klok", wide, small, [
                element(.gradient, 0, 0, wide, small) { $0.color = Tint(hex: "#5B4BD6FF"); $0.color2 = Tint(hex: "#D9487AFF"); $0.cornerRadius = 26 },
                element(.time, 20, 22, 316, 96) { $0.fontSize = 88; $0.weight = 6; $0.spacing = -2; $0.color = white },
                element(.date, 20, 118, 316, 28) { $0.fontSize = 18; $0.color = white; $0.opacity = 0.9 }
            ]) { $0.opacity = 0; $0.glass = false }
        ]
    }

    // MARK: Music

    /// A loose part of a music widget.
    private static func song(_ part: SongPart, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ adjust: (inout Element) -> Void = { _ in }) -> Element {
        element(.music, x, y, width, height) {
            $0.song = part
            $0.lineWidth = 3.5
            $0.fontSize = part == .title ? 18 : part == .progress ? 10 : 13
            $0.weight = part == .title ? 7 : 5
            if part == .artist || part == .album || part == .progress { $0.color = Tint(.muted) }
            if part.isText { $0.align = .leading }
            adjust(&$0)
        }
    }

    /// The same change for all parts: colours and cover belong to the whole widget.
    private static func all(_ parts: [Element], _ change: (inout Element) -> Void) -> [Element] {
        parts.map { var new = $0; change(&new); return new }
    }

    private static var music: [Preset] {
        let words = "song player spotify apple music cover album art artwork play pause muziek nummer liedje hoes albumhoes afspelen speler "
        let tall = 230.0
        return [
            preset("Music on the web", .music, "soundcloud deezer youtube music tidal link website streaming muziek luisteren openen", wide, small,
                   MusicPlayer.sites.enumerated().map { opens(.website, $1.address, $1.name, $1.symbol, 17 + Double($0 % 2) * 166, 16 + Double($0 / 2) * 71, 156, 66) }),
            preset("Music", .music, "song player spotify apple music play pause next muziek nummer liedje afspelen volgende", wide, small, [element(.music, 20, 20, 316, 130) { $0.fontSize = 18; $0.weight = 5; $0.cornerRadius = 14 }]),
            preset("Small music", .music, "song player spotify apple music play pause next muziek nummer liedje afspelen klein", small, small, [element(.music, 15, 15, 140, 142) { $0.fontSize = 13; $0.weight = 5; $0.cornerRadius = 12 }]),
            preset("Song on its cover", .music, "song player spotify apple music cover album art artwork muziek nummer liedje hoes albumhoes", small, small, [element(.music, 16, 16, 138, 140) { $0.fontSize = 14; $0.weight = 5; $0.coverPlace = .whole }]),
            preset("Song with a soft cover", .music, "song player spotify apple music cover album art artwork blur muziek nummer liedje hoes albumhoes wazig", wide, small, [element(.music, 20, 20, 316, 130) { $0.fontSize = 18; $0.weight = 5; $0.cornerRadius = 14; $0.coverPlace = .both }]),
            preset("Song with a share button", .music, words + "share send friend link big delen sturen vriend grote", wide, small, all([
                song(.cover, 14, 14, 142, 142) { $0.cornerRadius = 10 },
                song(.artist, 172, 28, 168, 18), song(.title, 172, 48, 168, 54) { $0.fontSize = 20 },
                song(.buttons, 172, 114, 36, 36) { $0.buttonSet = .play; $0.buttonLook = .disc; $0.color2 = Tint(.text) },
                song(.share, 222, 114, 36, 36) { $0.buttonLook = .discs; $0.color = Tint(.text) }
            ]) { $0.coverColours = .dark }),
            preset("Large player", .music, words + "large tall progress bar shuffle repeat groot balk", tall, 346, [
                song(.cover, 16, 16, 198, 198) { $0.cornerRadius = 14 },
                song(.title, 16, 224, 198, 24), song(.artist, 16, 248, 198, 18),
                song(.progress, 16, 272, 198, 24) { $0.color2 = Tint(.text) },
                song(.buttons, 16, 300, 198, 34) { $0.buttonSet = .five; $0.buttonLook = .disc; $0.endIcons = true; $0.color2 = Tint(.text) }
            ]),
            preset("Player in the colours of the cover", .music, words + "colour colours dark kleur kleuren donker", tall, 346, all([
                song(.cover, 16, 16, 198, 198) { $0.cornerRadius = 6 },
                song(.title, 16, 224, 198, 24), song(.artist, 16, 248, 198, 18),
                song(.progress, 16, 270, 198, 14) { $0.showsValue = false },
                song(.buttons, 16, 292, 198, 40) { $0.buttonLook = .disc; $0.endIcons = true; $0.color = Tint(.accent); $0.rowSpace = 1.4 }
            ]) { $0.coverColours = .dark }) { $0.opacity = 1; $0.glass = false },
            preset("Dreamy player", .music, words + "glass blur volume dream glas wazig dromerig", tall, 392, all([
                song(.cover, 26, 24, 178, 178) { $0.cornerRadius = 16; $0.borderWidth = 1; $0.border = Tint(hex: "#FFFFFF55") },
                song(.title, 16, 214, 198, 24) { $0.align = .center }, song(.artist, 16, 238, 198, 18) { $0.align = .center },
                song(.progress, 20, 264, 190, 24) { $0.color2 = Tint(.text) },
                song(.buttons, 16, 296, 198, 42) { $0.buttonSet = .five; $0.buttonLook = .ring; $0.endIcons = true; $0.color2 = Tint(.text) },
                song(.volume, 30, 352, 170, 20) { $0.color = Tint(.muted); $0.color2 = Tint(.text) }
            ]) { $0.coverFills = true; $0.blur = 24; $0.coverShade = 0.3 }),
            preset("Turning record", .music, words + "vinyl record lp turntable plaat draaien platenspeler", wide, small, [
                song(.cover, 16, 16, 138, 138) { $0.coverLook = .record },
                song(.title, 170, 26, 170, 24), song(.artist, 170, 50, 170, 18),
                song(.progress, 170, 76, 170, 14) { $0.showsValue = false },
                song(.buttons, 170, 104, 170, 40) { $0.buttonLook = .disc; $0.endIcons = true }
            ]),
            preset("Sound waves", .music, words + "equalizer waves bars golven geluidsgolven balkjes", small, small, [
                song(.waves, 16, 18, 138, 50) { $0.color = Tint(.accent); $0.color2 = Tint(.accent2); $0.gradient = true; $0.angle = 90 },
                song(.title, 14, 76, 142, 20) { $0.fontSize = 15; $0.align = .center }, song(.artist, 14, 96, 142, 16) { $0.fontSize = 12; $0.align = .center },
                song(.buttons, 20, 120, 130, 34) { $0.buttonLook = .disc; $0.endIcons = true }
            ]),
            preset("Song in a line", .music, words + "small flat bar smal balk klein", wide, flat, [
                song(.cover, 12, 12, 53, 53) { $0.cornerRadius = 10 },
                song(.title, 78, 17, 146, 22) { $0.fontSize = 16 }, song(.artist, 78, 40, 146, 18),
                song(.buttons, 232, 20, 110, 37) { $0.endIcons = true }
            ])
        ]
    }

    // MARK: New elements

    /// A new element for the middle of a widget, never larger than the widget.
    static func fresh(_ kind: ElementKind, in widget: Widget) -> Element {
        let sizes: [ElementKind: (Double, Double)] = [
            .time: (150, 50), .date: (170, 30), .analogClock: (110, 110), .calendar: (180, 170), .stat: (80, 80), .weather: (110, 50), .agenda: (200, 120),
            .countdown: (140, 36), .moon: (80, 80), .phrase: (200, 60), .text: (140, 36), .image: (120, 90), .symbol: (44, 44), .shape: (90, 60),
            .gradient: (120, 80), .button: (72, 76), .note: (160, 110), .timer: (130, 130), .habit: (260, 32), .todo: (240, 130), .wheel: (170, 170), .palette: (190, 110),
            .music: (300, 110), .files: (200, 130), .clipboard: (220, 130), .plant: (100, 120), .pet: (110, 110), .game: (140, 160), .folder: (130, 130)
        ]
        let wish = sizes[kind] ?? (100, 40)
        let width = min(wish.0, widget.width), height = min(wish.1, widget.height)
        return element(kind, (widget.width - width) / 2, (widget.height - height) / 2, width, height) {
            $0.origin = -1
            switch kind {
            case .time, .weather: $0.fontSize = 42; $0.natural = true
            case .date, .stat, .phrase: $0.fontSize = 20
            case .agenda: $0.fontSize = 14
            case .countdown:
                $0.moment = Calendar.current.startOfDay(for: Date()).addingTimeInterval(30 * 86400)
            case .moon: $0.color2 = Tint(.muted)
            case .text: $0.text = L("Text")
            case .shape, .symbol: $0.color = Tint(.accent)
            case .gradient: $0.color = Tint(.accent); $0.color2 = Tint(.accent2)
            case .button: ($0.action, $0.target, $0.fontSize) = (.app, "/System/Applications/Calendar.app", 12)
            case .note: $0.fontSize = 16; $0.align = .leading
            case .timer: $0.fontSize = 30; $0.weight = 6
            case .habit: $0.text = L("Drink water"); $0.fontSize = 15
            case .wheel: $0.text = [L("Yes"), L("No"), L("Maybe")].joined(separator: "\n"); $0.fontSize = 15
            case .todo: $0.fontSize = 15; $0.color2 = Tint(.accent)
            case .palette, .clipboard: $0.fontSize = 14
            case .music: $0.fontSize = 15
            case .files: $0.fontSize = 11
            case .plant: ($0.color, $0.color2) = (Tint(hex: "#FF8FA3FF"), Tint(hex: "#5FB36BFF"))
            case .pet: ($0.color, $0.color2) = (Tint(hex: "#F2A65AFF"), Tint(.accent))
            case .game: $0.fontSize = 14
            case .folder: $0.symbol = "folder.fill"; $0.color2 = Tint(.accent)
            default: break
            }
        }
    }
}
