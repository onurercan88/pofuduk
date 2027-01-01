import Foundation

/// Where the weather on the widget comes from.
public enum WidgetSource: String, Equatable, Sendable {
    case appleWeather, openMeteo, weatherAPI, demo

    init(_ source: WeatherDataSource) {
        switch source {
        case .appleWeather: self = .appleWeather
        case .openMeteo: self = .openMeteo
        case .weatherAPI: self = .weatherAPI
        case .demo: self = .demo
        }
    }

    /// `appleName`: how this platform writes Apple's text mark.
    func text(appleName: String) -> String {
        switch self {
        case .appleWeather: return appleName
        case .openMeteo: return WeatherDataSource.openMeteo.attribution
        case .weatherAPI: return WeatherDataSource.weatherAPI.attribution
        case .demo: return WeatherDataSource.demo.attribution
        }
    }
}

/// One of the next hours on the medium widget.
public struct WidgetHour: Equatable, Sendable, Identifiable {
    public var id: Date { time }
    public let time: Date
    /// "15.00"
    public let label: String
    public let condition: WeatherCondition
    public let isDay: Bool
    /// "22°"
    public let temperature: String
    /// "%70"; nil below 20 %.
    public let chance: String?
}

/// Everything the home screen widget shows at one moment: a stored forecast and the clock, nothing else.
public struct WidgetContent: Equatable, Sendable {
    public enum State: String, Sendable {
        /// The reading of the last fetch, still fresh.
        case reading
        /// The stored forecast for this hour.
        case forecast
        /// Nothing to show for this moment (too old, no hour, clock set back): Pofuduk sleeps.
        case asleep
        /// The app has not stored a forecast yet.
        case noData
    }

    public private(set) var state: State
    /// "Kadıköy"
    public private(set) var placeName: String
    /// "Kadıköy, İstanbul"
    public private(set) var placeFull: String
    /// "Yaklaşık konum" / "Son bilinen konum"
    public private(set) var placeNote: String?
    /// "17°"
    public private(set) var temperature: String?
    /// "Parçalı bulutlu"; empty without weather.
    public private(set) var conditionTitle = ""
    public private(set) var condition: WeatherCondition?
    public private(set) var isDay = true
    public private(set) var theme = WeatherTheme.cloudy
    public private(set) var mood: CharacterMood
    /// "9° / 18°"
    public private(set) var range: String?
    /// Small widget, at most 42 characters.
    public private(set) var sentence: String
    /// Medium widget, at most 60 characters.
    public private(set) var longSentence: String
    /// The next 5.
    public private(set) var hours: [WidgetHour] = []
    /// When the forecast was fetched, always with the day: "Cum 14.30".
    public private(set) var dataTime: String?
    /// The same in the small widget: "Veri 14.30". Without the first word it was taken for a clock that stands still. The day
    /// has no room, and nothing is shown for longer than `WidgetForecast.maxAge`, so the hour alone is clear.
    public private(set) var smallDataLine: String?
    /// "16.00 tahmini", only in the forecast state.
    public private(set) var forecastNote: String?
    public private(set) var sources: [WidgetSource] = []
    /// One spoken label for the whole widget.
    public private(set) var accessibilityLabel: String

    public init(_ forecast: WidgetForecast?, at moment: Date) {
        guard let forecast else {
            self.init(state: .noData, placeName: "Pofuduk", placeFull: "Pofuduk", mood: .happy,
                      sentence: "Merhaba! Dokun, havayı anlatayım.",
                      accessibilityLabel: "Pofuduk. Havayı göstermem için dokun.")
            return
        }
        let place = forecast.snapshot.place
        guard let shown = Self.shown(forecast, at: moment) else {
            self.init(state: .asleep, placeName: place.district ?? place.name, placeFull: place.displayName, mood: .sleeping,
                      sentence: "Uyuyakalmışım! Dokun, bakayım.",
                      accessibilityLabel: "Pofuduk. \(place.displayName). \(Self.noCurrentData). Yenilemek için dokun.")
            return
        }
        self.init(shown.snapshot, hour: shown.hour, at: moment)
    }

    private init(state: State, placeName: String, placeFull: String, mood: CharacterMood, sentence: String,
                 accessibilityLabel: String) {
        self.state = state
        self.placeName = placeName
        self.placeFull = placeFull
        self.mood = mood
        self.sentence = sentence
        longSentence = sentence
        self.accessibilityLabel = accessibilityLabel
    }

    /// `hour`: start of the forecast hour that is shown; nil for a reading.
    private init(_ snapshot: WeatherSnapshot, hour: Date?, at moment: Date) {
        let place = snapshot.place
        let tz = place.timeZone
        let a = WeatherSummaryEngine().analyze(snapshot, now: moment)
        let said = WidgetSentences.make(a, hourly: snapshot.hourly, isReading: hour == nil)
        let conditionName = TurkishFormatting.conditionName(a.current.condition, isDay: a.current.isDay)
        let clock = TurkishFormatting.clockTime(snapshot.retrievedAt, timeZone: tz)
        let weekday = TurkishFormatting.weekday(snapshot.retrievedAt, timeZone: tz)
        let note = Self.placeNote(place.source)
        let hourNote = hour.map { "\(TurkishFormatting.clockTime($0, timeZone: tz)) tahmini" }
        let cross = snapshot.crossCheckSource.flatMap { $0 == snapshot.source ? nil : $0 }
        let sources = ([snapshot.source] + [cross].compactMap { $0 }).map(WidgetSource.init)

        state = hour == nil ? .reading : .forecast
        placeName = place.district ?? place.name
        placeFull = place.displayName
        placeNote = note
        temperature = TurkishFormatting.shortTemperature(a.current.temperature)
        conditionTitle = conditionName.prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + conditionName.dropFirst()
        condition = a.current.condition
        isDay = a.current.isDay
        theme = a.theme
        // Same rule as `WatchGlanceBuilder`: a likely thunderstorm later today makes the look serious.
        mood = a.outlookTheme == .stormy ? .warning : CharacterPersonalityEngine().restingMood(for: a.theme)
        if let low = a.minTemperature, let high = a.maxTemperature {
            range = "\(TurkishFormatting.shortTemperature(low)) / \(TurkishFormatting.shortTemperature(high))"
        }
        sentence = said.short
        longSentence = said.long
        hours = snapshot.hourly.filter { $0.time > moment }.prefix(5).map { h in
            WidgetHour(time: h.time, label: TurkishFormatting.clockTime(h.time, timeZone: tz), condition: h.condition,
                       isDay: snapshot.daily.isDaylight(at: h.time, timeZone: tz),
                       temperature: TurkishFormatting.shortTemperature(h.temperature),
                       chance: h.precipitationProbability.flatMap { $0 >= 20 ? "%\($0)" : nil })
        }
        dataTime = "\(Self.shortWeekday(snapshot.retrievedAt, timeZone: tz)) \(clock)"
        smallDataLine = "Veri \(clock)"
        forecastNote = hourNote
        self.sources = sources
        accessibilityLabel = (["Pofuduk", place.displayName, note].compactMap { $0 }).joined(separator: ". ") + ". "
            + (hourNote.map { "Saat \($0): " } ?? "")
            + "\(TurkishFormatting.temperature(a.current.temperature)), \(conditionName). \(said.long) "
            + "Verinin saati \(weekday) \(clock). Kaynak: "
            + Self.sourceText(sources, appleName: WeatherDataSource.appleWeather.attribution) + "."
    }

    // MARK: - Small lines

    static let noCurrentData = "Güncel veri yok"

    /// Medium header: "Kadıköy, İstanbul" or "Kadıköy · Yaklaşık konum".
    public var headerLine: String { placeNote.map { "\(placeName) · \($0)" } ?? placeFull }

    /// Medium footer, left: "Veri: Cum 14.30", "16.00 tahmini · Veri: Cum 14.30". Asleep, in both sizes: "Güncel veri yok".
    public var dataLine: String? {
        if state == .asleep { return Self.noCurrentData }
        return dataTime.map { (forecastNote.map { "\($0) · " } ?? "") + "Veri: \($0)" }
    }

    /// "Apple Weather, Open-Meteo.com"; empty without weather. `appleName`: this platform's text mark.
    public func sourceText(appleName: String) -> String { Self.sourceText(sources, appleName: appleName) }

    private static func sourceText(_ sources: [WidgetSource], appleName: String) -> String {
        sources.map { $0.text(appleName: appleName) }.joined(separator: ", ")
    }

    // MARK: - Pieces

    private static let shortWeekdays = ["Paz", "Pzt", "Sal", "Çar", "Per", "Cum", "Cmt"]

    /// "Cum"
    private static func shortWeekday(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return shortWeekdays[calendar.component(.weekday, from: date) - 1]
    }

    private static func placeNote(_ source: LocationSource) -> String? {
        switch source {
        case .ipApproximate: return "Yaklaşık konum"
        case .lastKnown: return "Son bilinen konum"
        case .gps, .manual, .demo: return nil
        }
    }

    /// The snapshot to tell about, and the forecast hour it was made for; nil = asleep.
    private static func shown(_ forecast: WidgetForecast, at moment: Date) -> (snapshot: WeatherSnapshot, hour: Date?)? {
        var snapshot = forecast.snapshot
        if forecast.isFromFuture(at: moment) || moment >= forecast.expiredFrom { return nil }
        if moment < snapshot.expiresAt { return (snapshot, nil) }
        guard let h = snapshot.hourly.last(where: { $0.time <= moment }),
              moment.timeIntervalSince(h.time) < 3600 else { return nil }
        // `WeatherSummaryEngine` always reads `current`: it gets the hour of the forecast instead of the old reading.
        snapshot.current = CurrentWeather(
            time: h.time, temperature: h.temperature, feelsLike: h.feelsLike ?? h.temperature, condition: h.condition,
            humidity: snapshot.current.humidity, windSpeedKmh: h.windSpeedKmh ?? 0, windGustKmh: h.windGustKmh,
            windDirectionDegrees: nil, uvIndex: h.uvIndex,
            isDay: snapshot.daily.isDaylight(at: moment, timeZone: snapshot.place.timeZone))
        return (snapshot, h.time)
    }
}
