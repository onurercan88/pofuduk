import Foundation

/// A day the regular forecast doesn't reach, read from the scenarios of the long-range report: a tendency, never a
/// daily forecast, and always named so. A type of its own, so that it cannot be taken for a `DayOutlook`: what most
/// scenarios have is no condition the day will have.
public struct DayTendency: DayColumnFacts, Equatable, Identifiable {
    /// What is likely to fall, by the rule the report's sentences use: at least 60 % of the scenarios have it
    /// (`InterpretationSettings.likelyProbability`; rain from 1 mm, snow from about 2 mm of snow). Below that it is the
    /// sky of the daytime, by the median of the scenarios (`InterpretationSettings.clearCloudCover`): at this distance
    /// most days have some scenario with rain.
    public enum Symbol: Sendable {
        case rain, snow
        /// Precipitation is likely, its kind is not clear: the scenarios have both, or the model gave no snow for a
        /// day cold enough for it.
        case rainOrSnow
        case clear, partlyCloudy, cloudy
        /// Nothing is likely to fall and the source gave no cloud cover: only the temperature is known.
        case neutral
    }

    /// The word every such day carries, on the screen and spoken.
    public static let word = "eğilim"

    /// A share (%) of the scenarios as it is spoken, here and in the rain and snow charts: "senaryoların yüzde 29 kadarı
    /// yağışlı". None at all has its own words: "yüzde 0 kadarı" is no way to say it.
    public static func spokenShare(_ percent: Int, _ state: String) -> String {
        percent == 0 ? "senaryoların hiçbiri \(state) değil" : "senaryoların yüzde \(percent) kadarı \(state)"
    }

    public var id: Date { date }
    public var date: Date
    public var timeZone: TimeZone
    /// Median of the scenarios' daily lowest and highest temperature.
    public var low: Double
    public var high: Double
    public var symbol: Symbol
    /// Share (%) of the scenarios that have what the symbol shows: snow under a snow symbol, otherwise at least 1 mm of
    /// precipitation. The figures of the snow and the rain chart. nil when the report has none for the day.
    public var chance: Int?
    /// Median of the scenarios' strongest wind of the day; nil when the report has none.
    public var windKmh: Double?
    public var wind: WindLevel?

    public var shortName: String {
        switch symbol {
        case .rain: return "Yağmurlu"
        case .snow: return "Karlı"
        case .rainOrSnow: return "Yağmur/kar"
        case .clear: return "Güneşli"
        case .partlyCloudy: return "Parçalı"
        case .cloudy: return "Bulutlu"
        case .neutral: return "Sıcaklık"
        }
    }

    /// One combined label for VoiceOver, e.g. "16 Aralık Çarşamba, eğilim, en yüksek yaklaşık 9 derece, …".
    public func accessibilityLabel(title: String) -> String {
        var said = [title, Self.word, "en yüksek yaklaşık \(TurkishFormatting.temperature(high))",
                    "en düşük yaklaşık \(TurkishFormatting.temperature(low))"]
        switch symbol {
        case .rain: said.append("yağmur ihtimali yüksek")
        case .snow: said.append("kar ihtimali yüksek")
        case .rainOrSnow: said.append("yağmur ya da kar ihtimali yüksek")
        case .clear: said.append("çoğunlukla güneşli")
        case .partlyCloudy: said.append("parçalı bulutlu")
        case .cloudy: said.append("çoğunlukla bulutlu")
        case .neutral: break
        }
        if let chance { said.append(Self.spokenShare(chance, symbol == .snow ? "karlı" : "yağışlı")) }
        if let windKmh, let wind {
            said.append("rüzgâr \(wind.turkishName), saatte yaklaşık \(Int(windKmh.rounded())) kilometre")
        }
        return said.joined(separator: ", ")
    }
}

extension DayOutlookEngine {
    /// Farther apart than this, forecast and report are about two places and never share a row: half a cell of the model.
    private static let samePlaceKm = 25.0

    static func isSamePlace(_ snapshot: WeatherSnapshot?, _ report: EnsembleReport) -> Bool {
        guard let snapshot else { return true }
        return NearbyDestinations.distanceKm(snapshot.place.coordinate, report.requested) <= samePlaceKm
    }

    /// The report's days on `targets` (consecutive days) up to the first one it doesn't have whole: a day with hours
    /// missing or without temperatures ends the row, so nothing stands behind a hole.
    func tendencies(of report: EnsembleReport, on targets: [Date], calendar: Calendar) -> [DayTendency] {
        var found: [DayTendency] = []
        for target in targets {
            guard let day = report.days.first(where: { calendar.isDate($0.date, inSameDayAs: target) }),
                  let tendency = tendency(day, calendar) else { break }
            found.append(tendency)
        }
        return found
    }

    /// Read by the engine behind the report's sentences, so that symbol and sentence never disagree.
    private func tendency(_ day: EnsembleDay, _ calendar: Calendar) -> DayTendency? {
        let meaning = MeteorologicalInterpretationEngine().day(day, calendar)
        guard !day.isPartial, let low = meaning.low, let high = meaning.high else { return nil }
        let symbol = Self.symbol(meaning)
        return DayTendency(date: day.date, timeZone: calendar.timeZone, low: low, high: high, symbol: symbol,
                           chance: symbol == .snow ? day.snow?.probability : day.precipitation?.significantProbability,
                           // As on the regular days: the word follows the number the column shows.
                           windKmh: meaning.windKmh, wind: meaning.windKmh.map { windLevel($0.rounded()) })
    }

    private static func symbol(_ day: DayInterpretation) -> DayTendency.Symbol {
        // Light snow stays below the 1 mm of the rain figure, so snow can be likely on its own.
        if day.snow == .likely, day.snowMostly || day.rain != .likely { return .snow }
        guard day.rain == .likely else {
            switch day.sky {
            case .clear: return .clear
            case .partlyCloudy: return .partlyCloudy
            case .cloudy: return .cloudy
            case .unknown: return .neutral
            }
        }
        switch day.snow {
        case .likely, .possible: return .rainOrSnow
        case .unlikely: return .rain
        case .unknown: return day.isFreezing ? .rainOrSnow : .rain
        }
    }
}
