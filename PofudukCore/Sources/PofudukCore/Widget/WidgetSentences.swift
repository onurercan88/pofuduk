import Foundation

/// Pofuduk's one sentence on the home screen widget. Only a fresh reading may say that something is falling ("var",
/// "yağıyor"); an hour of the forecast is always told as expected or possible.
enum WidgetSentences {
    /// `short`: at most 42 characters, small widget. `long`: at most 60, medium widget and the spoken label.
    static func make(_ a: WeatherAnalysis, hourly: [HourlyForecast], isReading: Bool) -> (short: String, long: String) {
        let tz = a.place.timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        let hour = calendar.component(.hour, from: a.analyzedAt)
        let condition = a.current.condition

        if isReading, let falling = fallingNow(condition, theme: a.theme) { return falling }
        let named = kind(of: condition)
        // A period that only comes later does not hide the rain this hour is named after (below).
        if let p = a.precipitation, p.start <= a.analyzedAt || named == nil {
            let clock = TurkishFormatting.clockTime(p.start, timeZone: tz)
            let isNow = p.start <= a.analyzedAt
            // `p.kind` names the whole period: a thunderstorm in the evening is not one in this hour.
            let firstHour = isNow ? hourly.first { $0.time == p.start } : nil
            let kind = isNow ? named ?? firstHour.flatMap { Self.kind(of: $0.condition) } ?? p.kind : p.kind
            if p.isLikely {
                return (isNow ? "Bu saatte \(shortNoun(kind)) bekliyorum." : "\(clock) gibi \(shortNoun(kind)) bekliyorum.",
                        (isNow ? "Bu saatte" : "Saat \(clock) gibi") + " \(longNoun(kind)) bekliyorum." + likelyAdvice(kind))
            }
            let chance = p.maxProbability.map { "ihtimali %\($0)." } ?? "olabilir."
            let unsure = p.maxProbability != nil && [.rain, .snow, .hail].contains(kind) ? " Kesin değil." : ""
            return ((isNow ? "Bu saatlerde" : "\(clock) sonrası") + " \(shortNoun(kind)) \(chance)",
                    (isNow ? "Bu saatlerde" : "Saat \(clock) sonrası") + " \(longNoun(kind)) \(chance)\(unsure)")
        }
        // The forecast names rain with a low probability: in step with his umbrella. A dry reading says the same about its
        // hour, otherwise a tap alone, with nothing new in the forecast, would turn "olabilir" into "beklemiyorum".
        let runningHour = hourly.last { $0.time <= a.analyzedAt && a.analyzedAt.timeIntervalSince($0.time) < 3600 }
        if let named = named ?? runningHour.flatMap({ kind(of: $0.condition) }) {
            return ("Bu saatte \(shortNoun(named)) olabilir.", "Bu saatte \(longNoun(named)) olabilir.")
        }
        // Not by the clock alone: in summer the sun is up before six.
        let isNight = (hour >= 22 || hour <= 5) && !a.current.isDay
        // The theme knows the strongest wind of the day: a calm night before it gets its good night.
        if a.theme == .windy, !isNight || isWindy(a.current) {
            return adding(" Sıkı giyin.", to: "Bugün rüzgârlı, uçurtmam havada!")
        }
        if a.current.isDay, a.current.feelsLike >= 32 { return same("Çok sıcak! Su iç, gölgede kal.") }
        // Not `isHighUV`: that holds the day's maximum and stays true after sunset.
        if a.current.isDay, (a.current.uvIndex ?? 0) >= WeatherThresholds.default.highUVIndex {
            return adding(" Güneş kremi de iyi olur.", to: "Güneş güçlü, şapkanı unutma!")
        }
        if (17...21).contains(hour), let tomorrow = a.tomorrow { return tomorrowSentence(tomorrow) }
        if isNight, let low = nightLow(a, hourly: hourly, calendar: calendar) {
            return same("Bu gece en düşük \(TurkishFormatting.shortTemperature(low)). İyi geceler!")
        }
        // `precipitation` is nil from here on. An hour to come that is named rain with a low probability is not denied either:
        // the widget shows it with its symbol, and he says "olabilir" once it runs.
        let isDry = a.hasHourlyCoverage && !hourly.contains {
            $0.time > a.analyzedAt && calendar.isDate($0.time, inSameDayAs: a.analyzedAt) && kind(of: $0.condition) != nil
        }
        if a.current.feelsLike < ClothingRules.default.cool {
            return ("Hava soğuk, sıkı giyin.",
                    isDry ? "Yağış beklemiyorum ama hava soğuk, sıkı giyin." : "Hava soğuk, sıkı giyin.")
        }
        if isDry {
            // Only what is still to come is known to be dry: it may have rained until just now.
            let dry = hour < 13 ? "Bugün yağış beklemiyorum." : "Günün kalanında yağış beklemiyorum."
            return a.theme == .sunny ? adding(" Hadi dışarı çıkalım!", to: dry) : same(dry)
        }
        return same("Hava \(TurkishFormatting.conditionName(condition, isDay: a.current.isDay)).")
    }

    // MARK: - Pieces

    private static func same(_ text: String) -> (short: String, long: String) { (text, text) }
    private static func adding(_ more: String, to text: String) -> (short: String, long: String) { (text, text + more) }

    private static func fallingNow(_ condition: WeatherCondition, theme: WeatherTheme) -> (short: String, long: String)? {
        switch condition {
        case .hail: return same("Dolu yağıyor, kapalı bir yerde kal.")
        case .thunderstorm: return adding(" Açık alanda kalma.", to: "Gök gürültülü sağanak var, dikkatli ol.")
        case .heavyRain: return same("Kuvvetli yağmur var, ıslanma sakın!")
        // He only speaks of his umbrella or scarf when the picture shows it.
        case .rain where theme == .rainy: return adding(" Sen de şemsiyesiz çıkma.", to: "Yağmur var, şemsiyemi açtım!")
        case .drizzle where theme == .rainy: return adding(" Sen de şemsiyeni al.", to: "Çiseliyor, şemsiyemi açtım!")
        case .rain, .drizzle: return same("Yağmur var, şemsiyesiz çıkma.")
        case .snow: return theme == .snowy ? adding(" Sen de sıkı giyin.", to: "Kar yağıyor, atkımı taktım!")
                                           : same("Kar yağıyor, sıkı giyin.")
        case .sleet: return same("Karla karışık yağmur var, sıkı giyin.")
        case .clear, .partlyCloudy, .cloudy, .fog, .windy: return nil
        }
    }

    private static func isWindy(_ current: CurrentWeather) -> Bool {
        let thresholds = WeatherThresholds.default
        return current.condition == .windy || current.windSpeedKmh >= thresholds.strongWindKmh
            || (current.windGustKmh ?? 0) >= thresholds.strongGustKmh
    }

    private static func tomorrowSentence(_ t: TomorrowOutlook) -> (short: String, long: String) {
        let low = TurkishFormatting.shortTemperature(t.low), high = TurkishFormatting.shortTemperature(t.high)
        let rain: String
        if t.precipitationLikely {
            rain = "Yarın yağış bekliyorum"
        } else if t.precipitationPossible {
            rain = "Yarın yağış olabilir"
        } else if t.precipitationProbability != nil {
            rain = "Yarın yağış beklemiyorum"
        } else {
            return ("Yarın \(low) / \(high) bekliyorum.", "Yarın en düşük \(low), en yüksek \(high) bekliyorum.")
        }
        return ("\(rain): \(low) / \(high).", "\(rain). En düşük \(low), en yüksek \(high).")
    }

    /// Lowest temperature from now until 07.00; nil when the hours do not reach that far. Not `tonightLow`: after
    /// midnight that one goes on to 07.00 of the next day.
    private static func nightLow(_ a: WeatherAnalysis, hourly: [HourlyForecast], calendar: Calendar) -> Double? {
        let now = a.analyzedAt
        let isMorningAhead = calendar.component(.hour, from: now) < 6
        guard let start = calendar.dateInterval(of: .hour, for: now)?.start,
              let day = isMorningAhead ? now : calendar.date(byAdding: .day, value: 1, to: now),
              let end = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: day) else { return nil }
        let night = hourly.filter { $0.time >= start && $0.time < end }
        guard let last = night.last, last.time >= end.addingTimeInterval(-3600) else { return nil }
        return night.map(\.temperature).reduce(a.current.temperature, min)
    }

    private static func kind(of condition: WeatherCondition) -> PrecipitationKind? {
        switch condition {
        case .drizzle, .rain, .heavyRain: return .rain
        case .snow: return .snow
        case .sleet: return .sleet
        case .thunderstorm: return .thunderstorm
        case .hail: return .hail
        case .clear, .partlyCloudy, .cloudy, .fog, .windy: return nil
        }
    }

    private static func shortNoun(_ kind: PrecipitationKind) -> String {
        switch kind {
        case .rain: return "yağmur"
        case .snow: return "kar"
        case .sleet: return "sulu kar"
        case .thunderstorm: return "gök gürültüsü"
        case .hail: return "dolu"
        }
    }

    private static func longNoun(_ kind: PrecipitationKind) -> String {
        switch kind {
        case .rain, .snow, .hail: return shortNoun(kind)
        case .sleet: return "karla karışık yağmur"
        case .thunderstorm: return "gök gürültülü sağanak"
        }
    }

    private static func likelyAdvice(_ kind: PrecipitationKind) -> String {
        switch kind {
        case .rain: return " Şemsiyeni yanına al."
        case .snow: return " Sıkı giyin."
        case .sleet, .thunderstorm, .hail: return ""
        }
    }
}
