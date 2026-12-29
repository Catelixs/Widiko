import AppKit
import Combine
import Foundation
import SwiftUI

extension Double {
    /// Rounded. A number that is too large for a whole number would stop Widiko, and what comes from outside can be anything.
    var whole: Int { isFinite ? Int(Swift.min(Swift.max(self, -1e9), 1e9).rounded()) : 0 }
}

struct Place: Codable, Equatable, Hashable {
    var name: String
    var latitude: Double, longitude: Double
    /// Region and country, only to tell places with the same name apart.
    var detail: String?
}

struct Forecast: Codable, Equatable {
    struct Day: Codable, Equatable {
        var date: Date
        var code: Int
        var high: Double, low: Double
        var rain: Int?
        var sunrise: Date?, sunset: Date?
    }

    var place: Place
    var fetched: Date
    var temperature: Double, feels: Double, wind: Double
    var humidity: Int
    var code: Int
    var isDay: Bool
    var isMetric: Bool
    /// Seconds from GMT, for sunrise and sunset in the time of the place itself.
    var offset: Int
    var days: [Day]
    /// Only what was expected for today, nothing measured. Never in the file.
    var isExpected: Bool?

    /// Shown in the list of ready-made widgets, so choosing one needs no internet.
    static var sample: Forecast {
        let start = Calendar.current.startOfDay(for: Date())
        let days = [(2, 18, 11, 10), (0, 21, 12, 0), (61, 16, 10, 80), (3, 17, 9, 20), (80, 15, 8, 60), (1, 19, 10, 5), (0, 22, 13, 0), (3, 18, 11, 25)].enumerated().map { index, day in
            let date = start.addingTimeInterval(Double(index) * 86400)
            return Day(date: date, code: day.0, high: Double(day.1), low: Double(day.2), rain: day.3, sunrise: date.addingTimeInterval(6.6 * 3600), sunset: date.addingTimeInterval(20.2 * 3600))
        }
        return Forecast(place: Place(name: "Amsterdam", latitude: 52.37, longitude: 4.89), fetched: Date(), temperature: 17, feels: 16, wind: 14, humidity: 62,
                        code: 2, isDay: true, isMetric: true, offset: TimeZone.current.secondsFromGMT(), days: days)
    }

    static func symbol(_ code: Int, day: Bool = true) -> String {
        switch code {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 80...82: return "cloud.heavyrain.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func words(_ code: Int) -> String {
        switch code {
        case 0: return L("Clear")
        case 1: return L("Mostly clear")
        case 2: return L("Partly cloudy")
        case 3: return L("Cloudy")
        case 45, 48: return L("Fog")
        case 51...57: return L("Drizzle")
        case 61...67: return L("Rain")
        case 71...77: return L("Snow")
        case 80...82: return L("Showers")
        case 85, 86: return L("Snow showers")
        case 95...99: return L("Thunderstorm")
        default: return "–"
        }
    }

    /// Known for so long that it says so with a small sign.
    static func isOld(_ fetched: Date, now: Date = Date()) -> Bool { now.timeIntervalSince(fetched) > 3 * 3600 }

    /// The last known weather, as good as it can be now: something real to see is better than an empty widget. After a day
    /// the measured numbers say nothing any more, so then it is what was expected for today. Nil when today is not in it.
    func shown(_ now: Date = Date()) -> Forecast? {
        guard let today = days.last(where: { $0.date <= now }), now.timeIntervalSince(today.date) < 25 * 3600 else { return nil }
        var new = self
        if now.timeIntervalSince(fetched) > 3600, let sunrise = today.sunrise, let sunset = today.sunset { new.isDay = now >= sunrise && now < sunset }
        if now.timeIntervalSince(fetched) >= 24 * 3600 {
            (new.temperature, new.feels, new.code, new.isExpected) = (today.high, today.high, today.code, true)
        }
        return new
    }

    static func degrees(_ value: Double) -> String { "\(value.whole)°" }

    func text(_ part: WeatherPart, now: Date = Date()) -> String {
        // After midnight the first day is yesterday.
        let today = days.last { $0.date <= now } ?? days.first
        func clock(_ date: Date?) -> String {
            guard let date else { return "–" }
            return Formats.formatter("jmm", template: true, zone: TimeZone(secondsFromGMT: offset) ?? .current).string(from: date)
        }
        switch part {
        case .temperature: return Self.degrees(temperature)
        case .feels: return Self.degrees(feels)
        case .condition: return Self.words(code)
        case .highLow: return today.map { "↑\(Self.degrees($0.high)) ↓\(Self.degrees($0.low))" } ?? "–"
        case .rain: return today?.rain.map { "\($0)%" } ?? "–"
        case .wind where isExpected == true, .humidity where isExpected == true: return "–"
        case .wind: return "\(wind.whole) \(isMetric ? L("km/h") : "mph")"
        case .humidity: return "\(humidity)%"
        case .place: return place.name
        case .sunrise: return clock(today?.sunrise)
        case .sunset: return clock(today?.sunset)
        case .light: return SunPath(days, now: now)?.words ?? "–"
        case .pathStart: return clock(SunPath(days, now: now)?.from)
        case .pathEnd: return clock(SunPath(days, now: now)?.to)
        case .symbol, .forecast, .sunPath: return ""
        }
    }
}

/// The weather from Open-Meteo (CC BY 4.0). No account and no key; only a rounded
/// place is sent. Free for apps without subscriptions or advertising, see docs/BRONNEN.md.
final class Weather: ObservableObject {
    static let shared = Weather()
    static let site = URL(string: "https://open-meteo.com/")!
    /// The source asks for a link where its data is shown, so a click on a weather widget opens it.
    static let link = Click(.website, "https://open-meteo.com")

    @Published private(set) var forecast: Forecast?
    @Published private(set) var problem: String?
    /// The last known weather stays, with a small sign.
    @Published private(set) var isOffline = false
    private var network: AnyCancellable?
    private var timer: Timer?
    private var isLoading = false
    private var failures = 0
    private var wakes: NSObjectProtocol?
    @Published private(set) var isOld = false
    private let file = AppInfo.support.appendingPathComponent("weather.json")

    private init() {
        forecast = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Forecast.self, from: $0) }
    }

    /// Stays until there is something newer.
    var current: Forecast? { forecast?.shown() }

    /// Seconds until the next try after so many failures; nil waits for the ordinary round of five minutes.
    static func pause(after failures: Int) -> Double? { [10, 30, 60, 120].dropFirst(failures - 1).first }

    private func watchNetwork() {
        guard network == nil else { return }
        network = NuvikoOnline.shared.$isOnline.sink { [weak self] online in
            guard let self, self.isOffline == online else { return }
            self.isOffline = !online
            // A network that is just there needs a moment.
            if online { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.refresh() } }
        }
    }

    /// The timer stands still while the Mac sleeps, so after waking up it asks by itself. The network needs a moment.
    private func watchWaking() {
        guard wakes == nil else { return }
        wakes = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.failures = 0
            self?.checkAge()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.refresh() }
        }
    }

    private func tryAgain() {
        guard let pause = Self.pause(after: failures) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + pause) { [weak self] in self?.refresh() }
    }

    private func checkAge() {
        let old = forecast.map { Forecast.isOld($0.fetched) } ?? false
        if isOld != old { isOld = old }
    }

    func setActive(_ active: Bool) {
        if !active {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            let timer = Timer(timeInterval: 300, repeats: true) { [weak self] _ in self?.refresh() }
            timer.tolerance = 60
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            watchNetwork()
            watchWaking()
            refresh()
        }
    }

    private static var isMetric: Bool { Locale.current.measurementSystem != .us }

    /// Asks for new weather when what we have is older than half an hour or for another place.
    func refresh() {
        checkAge()
        guard timer != nil, !isLoading, !isOffline else { return }
        let place = AppSettings.shared.values.place
        if let forecast, forecast.place == place, forecast.isMetric == Self.isMetric, Date().timeIntervalSince(forecast.fetched) < 1800 { return }
        isLoading = true
        Task { @MainActor in
            var again = false
            defer {
                isLoading = false
                if again { refresh() }
            }
            do {
                let place: Place = if let place { place } else { try await guess() }
                let new = try await Self.load(place, metric: Self.isMetric)
                problem = nil
                forecast = new
                failures = 0
                checkAge()
                try? JSONEncoder().encode(new).write(to: file, options: .atomic)
                // Another place was chosen meanwhile.
                if let wanted = AppSettings.shared.values.place, wanted != place { again = true }
            } catch {
                problem = L("The weather is not available right now.")
                failures += 1
                tryAgain()
            }
        }
    }

    /// The city of the time zone, so it works without asking where you are.
    @MainActor private func guess() async throws -> Place {
        let city = (TimeZone.current.identifier.split(separator: "/").last.map(String.init) ?? "London").replacingOccurrences(of: "_", with: " ")
        guard let place = try await Self.search(city).first else { throw URLError(.cannotFindHost) }
        if AppSettings.shared.values.place == nil { AppSettings.shared.values.place = place }
        return AppSettings.shared.values.place ?? place
    }

    private static func get<T: Decodable>(_ host: String, _ path: String, _ query: [String: String]) async throws -> T {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = path
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: parts.url!)
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func search(_ name: String) async throws -> [Place] {
        struct Answer: Decodable {
            struct Result: Decodable { let name: String, latitude: Double, longitude: Double, country: String?, admin1: String? }
            let results: [Result]?
        }
        let language = L("language code")
        let answer: Answer = try await get("geocoding-api.open-meteo.com", "/v1/search", ["name": name, "count": "6", "language": language])
        return (answer.results ?? []).map {
            // About a kilometre is precise enough for the weather.
            Place(name: $0.name, latitude: ($0.latitude * 100).rounded() / 100, longitude: ($0.longitude * 100).rounded() / 100,
                  detail: [$0.admin1, $0.country].compactMap { $0 }.joined(separator: ", "))
        }
    }

    struct Answer: Decodable {
        struct Current: Decodable {
            let temperature_2m, apparent_temperature, wind_speed_10m, relative_humidity_2m: Double
            let weather_code, is_day: Int
        }
        struct Daily: Decodable {
            let time: [Double]
            let weather_code: [Int?]
            let temperature_2m_max, temperature_2m_min, precipitation_probability_max, sunrise, sunset: [Double?]
        }
        let utc_offset_seconds: Int
        let current: Current
        let daily: Daily

        func forecast(_ place: Place, metric: Bool) -> Forecast {
            let days = daily.time.indices.compactMap { i -> Forecast.Day? in
                func at<T>(_ list: [T?]) -> T? { list.indices.contains(i) ? list[i] : nil }
                guard let code = at(daily.weather_code), let high = at(daily.temperature_2m_max), let low = at(daily.temperature_2m_min) else { return nil }
                // 0 means the sun does not rise or set that day.
                func time(_ list: [Double?]) -> Date? { at(list).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil } }
                return Forecast.Day(date: Date(timeIntervalSince1970: daily.time[i]), code: code, high: high, low: low,
                                    rain: at(daily.precipitation_probability_max).map { $0.whole }, sunrise: time(daily.sunrise), sunset: time(daily.sunset))
            }
            return Forecast(place: place, fetched: Date(), temperature: current.temperature_2m, feels: current.apparent_temperature, wind: current.wind_speed_10m,
                            humidity: current.relative_humidity_2m.whole, code: current.weather_code, isDay: current.is_day == 1, isMetric: metric, offset: utc_offset_seconds, days: days)
        }
    }

    private static func load(_ place: Place, metric: Bool) async throws -> Forecast {
        var query = [
            "latitude": "\(place.latitude)", "longitude": "\(place.longitude)", "timezone": "auto", "timeformat": "unixtime", "forecast_days": "8",
            "current": "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day,wind_speed_10m",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"
        ]
        if !metric { query["temperature_unit"] = "fahrenheit"; query["wind_speed_unit"] = "mph" }
        let answer: Answer = try await get("api.open-meteo.com", "/v1/forecast", query)
        return answer.forecast(place, metric: metric)
    }
}

/// The phase of the moon, worked out here (after Meeus, Astronomical Algorithms, chapter 49), a few minutes precise.
struct Moon {
    /// 0 new, 0.25 first quarter, 0.5 full, 0.75 last quarter.
    let phase: Double
    /// The next of those four, and when.
    let next: (phase: Double, date: Date)
    private let date: Date, quarter: Double

    init(_ date: Date) {
        self.date = date
        // Counted in quarters. The average length of a month is at most a day off, so begin a little earlier.
        var quarter = (date.timeIntervalSince(Date(timeIntervalSince1970: 947_182_440)) / (29.530588861 * 86400) * 4).rounded(.down) - 1
        while Self.moment(quarter + 1) <= date { quarter += 1 }
        let from = Self.moment(quarter), to = Self.moment(quarter + 1)
        self.quarter = quarter
        phase = min(Self.part(quarter) + date.timeIntervalSince(from) / to.timeIntervalSince(from) / 4, 0.999999)
        next = (Self.part(quarter + 1), to)
    }

    private static func part(_ quarter: Double) -> Double { quarter / 4 - (quarter / 4).rounded(.down) }

    /// When the moon reaches a phase: quarters since the new moon of 6 January 2000.
    static func moment(_ quarter: Double) -> Date {
        let k = quarter / 4, t = k / 1236.85, e = 1 - 0.002516 * t, part = Int((quarter - (quarter / 4).rounded(.down) * 4).rounded())
        func angle(_ degrees: Double) -> Double { degrees.truncatingRemainder(dividingBy: 360) * .pi / 180 }
        let sun = angle(2.5534 + 29.1053567 * k), moon = angle(201.5643 + 385.81693528 * k), node = angle(160.7108 + 390.67050284 * k)
        var day = 2451550.09766 + 29.530588861 * k + 0.00015437 * t * t
        if part % 2 == 0 {
            day += (part == 0 ? -0.4072 : -0.40614) * sin(moon) + (part == 0 ? 0.17241 : 0.17302) * e * sin(sun) + 0.0161 * sin(2 * moon) + 0.0104 * sin(2 * node)
            day += 0.00737 * e * sin(moon - sun) - 0.00515 * e * sin(moon + sun) + 0.00208 * e * e * sin(2 * sun)
        } else {
            day += -0.62801 * sin(moon) + 0.17172 * e * sin(sun) - 0.01183 * e * sin(moon + sun) + 0.00862 * sin(2 * moon) + 0.00804 * sin(2 * node)
            day += 0.00454 * e * sin(moon - sun) + 0.00204 * e * e * sin(2 * sun) - 0.0018 * sin(moon - 2 * node)
            day += (part == 1 ? 1 : -1) * (0.00306 - 0.00038 * e * cos(sun) + 0.00026 * cos(moon))
        }
        // The clocks of astronomers are about 69 seconds ahead.
        return Date(timeIntervalSince1970: (day - 2440587.5) * 86400 - 69)
    }

    /// What it is tonight, and "Full moon in 5 days". Next to a day a phase only has its name on that day itself.
    func withNext(_ calendar: Calendar = .current) -> String {
        let isPast = calendar.isDate(Self.moment(quarter), inSameDayAs: date), isToday = !isPast && calendar.isDate(next.date, inSameDayAs: date)
        let now = isPast ? Self.part(quarter) : isToday ? next.phase : Self.part(quarter) + 0.125, coming = quarter + (isToday ? 2 : 1)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Self.moment(coming))).day ?? 0, name = Self.name(Self.part(coming))
        return Self.name(now) + "\n" + (days == 1 ? L("%@ tomorrow", name) : L("%@ in %lld days", name, days))
    }

    func text(_ element: Element) -> String { element.showsNext ? withNext() : name }

    var light: Double { (1 - cos(phase * 2 * .pi)) / 2 }

    var name: String { Self.name(phase) }

    static func name(_ phase: Double) -> String {
        switch Int((phase * 8).rounded()) % 8 {
        case 0: return L("New moon")
        case 1: return L("Waxing crescent")
        case 2: return L("First quarter")
        case 3: return L("Waxing moon")
        case 4: return L("Full moon")
        case 5: return L("Waning moon")
        case 6: return L("Last quarter")
        default: return L("Waning crescent")
        }
    }
}
