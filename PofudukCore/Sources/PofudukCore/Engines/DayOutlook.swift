import Foundation

/// How strong a day's strongest wind is. Bands follow the Beaufort scale (see `WeatherThresholds`).
public enum WindLevel: Int, Comparable, Sendable {
    case light, moderate, strong, veryStrong

    public static func < (a: WindLevel, b: WindLevel) -> Bool { a.rawValue < b.rawValue }

    public var turkishName: String {
        switch self {
        case .light: return "hafif"
        case .moderate: return "orta"
        case .strong: return "kuvvetli"
        case .veryStrong: return "çok kuvvetli"
        }
    }
}

public enum RainExpectation: Sendable {
    case none, possible, likely
}

/// One day of the regular forecast, ready to draw: tomorrow's card and the "yarından sonraki günler" columns.
public struct DayOutlook: Equatable, Sendable, Identifiable {
    public var id: Date { date }
    public var date: Date
    public var timeZone: TimeZone
    public var condition: WeatherCondition
    public var low: Double
    public var high: Double
    /// The provider's chance (0...100), shown as is.
    public var rainChance: Int?
    public var rain: RainExpectation
    /// Strongest sustained wind of the day; nil when the source gives none.
    public var windKmh: Double?
    public var wind: WindLevel?

    /// "8 Aralık"
    public var dayMonth: String { TurkishFormatting.dayMonth(date, timeZone: timeZone) }
    /// "Salı"
    public var weekday: String { TurkishFormatting.weekday(date, timeZone: timeZone) }

    /// "28 km/sa", rounded; nil without wind data.
    public var windValueText: String? { windKmh.map { "\(Int($0.rounded())) km/sa" } }
    /// "orta" etc. next to the number, so the strength never depends on the number alone.
    public var windLevelText: String? { wind?.turkishName }

    /// One combined sentence-ish label for VoiceOver, e.g. "8 Aralık Salı, bulutlu, en yüksek 12 derece, …".
    public func accessibilityLabel(title: String) -> String {
        var parts = [title, TurkishFormatting.conditionName(condition),
                     "en yüksek \(TurkishFormatting.temperature(high))", "en düşük \(TurkishFormatting.temperature(low))"]
        if let rainChance { parts.append("yağış ihtimali yüzde \(rainChance)") }
        if let windKmh, let wind {
            parts.append("rüzgâr \(wind.turkishName), saatte \(Int(windKmh.rounded())) kilometreye kadar")
        }
        return parts.joined(separator: ", ")
    }
}

/// Several days drawn together: shared title and one temperature scale, so the bars compare.
public struct DayOutlookSeries: Equatable, Sendable {
    public var days: [DayOutlook]
    /// "8 – 9 – 10 Aralık"
    public var title: String
    /// "8, 9 ve 10 Aralık" for VoiceOver.
    public var spokenTitle: String
    /// Whole degrees; at least `DayOutlookEngine.minimumScaleSpan` wide, so a mild stretch is not drawn as a drama.
    public var scale: ClosedRange<Double>

    /// The day's low…high as fractions of the scale (0 = scale bottom), never thinner than a visible sliver.
    public func bar(for day: DayOutlook) -> ClosedRange<Double> {
        let span = scale.upperBound - scale.lowerBound
        let low = min(1, max(0, (day.low - scale.lowerBound) / span))
        let high = min(1, max(0, (day.high - scale.lowerBound) / span))
        let sliver = DayOutlookEngine.minimumBarFraction
        if high - low >= sliver { return low...high }
        let start = min(low, 1 - sliver)
        return start...(start + sliver)
    }
}

/// Turns the regular daily forecast into `DayOutlook`s. Facts only; the views decide how to draw them.
public struct DayOutlookEngine: Sendable {
    public static let minimumScaleSpan = 6.0
    public static let minimumBarFraction = 0.08

    public var thresholds: WeatherThresholds

    public init(thresholds: WeatherThresholds = .default) {
        self.thresholds = thresholds
    }

    public func outlook(for day: DailyForecast, timeZone: TimeZone) -> DayOutlook {
        let rainFacts = WeatherSummaryEngine(thresholds: thresholds).tomorrowOutlook(day)
        let rain: RainExpectation = rainFacts?.precipitationLikely == true ? .likely
            : (rainFacts?.precipitationPossible == true ? .possible : .none)
        return DayOutlook(date: day.date, timeZone: timeZone, condition: day.condition,
                          low: day.minTemperature, high: day.maxTemperature,
                          rainChance: day.precipitationProbability, rain: rain,
                          windKmh: day.maxWindKmh, wind: day.maxWindKmh.map(windLevel))
    }

    public func windLevel(_ kmh: Double) -> WindLevel {
        if kmh >= thresholds.veryStrongWindKmh { return .veryStrong }
        if kmh >= thresholds.strongWindKmh { return .strong }
        return kmh >= thresholds.moderateWindKmh ? .moderate : .light
    }

    /// Tomorrow in the place's time zone; nil when the forecast doesn't reach it.
    public func tomorrow(in snapshot: WeatherSnapshot, now: Date) -> DayOutlook? {
        days(in: snapshot, now: now, offsets: 1...1)?.days.first
    }

    /// The `count` days after tomorrow (today 6 Aralık: 8, 9, 10 Aralık). Only days the forecast really has:
    /// a source with a shorter forecast gives fewer, none gives nil.
    public func daysAfterTomorrow(in snapshot: WeatherSnapshot, now: Date, count: Int = 3) -> DayOutlookSeries? {
        guard count > 0 else { return nil }
        return days(in: snapshot, now: now, offsets: 2...(1 + count))
    }

    private func days(in snapshot: WeatherSnapshot, now: Date, offsets: ClosedRange<Int>) -> DayOutlookSeries? {
        let timeZone = snapshot.place.timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)
        let found: [DayOutlook] = offsets.compactMap { offset in
            guard let target = calendar.date(byAdding: .day, value: offset, to: today),
                  let day = snapshot.daily.first(where: { calendar.isDate($0.date, inSameDayAs: target) }) else { return nil }
            return outlook(for: day, timeZone: timeZone)
        }
        guard !found.isEmpty else { return nil }
        return DayOutlookSeries(days: found, title: Self.title(found), spokenTitle: Self.spokenTitle(found),
                                scale: Self.scale(found))
    }

    // MARK: - Labels and scale

    /// "8 – 9 – 10 Aralık"; across a month change "30 Kasım – 1 – 2 Aralık" (a month name closes each run).
    static func title(_ days: [DayOutlook]) -> String { dayNames(days).joined(separator: " – ") }

    /// "8, 9 ve 10 Aralık"; "30 Kasım, 1 ve 2 Aralık".
    static func spokenTitle(_ days: [DayOutlook]) -> String {
        let names = dayNames(days)
        guard let last = names.last else { return "" }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " ve " + last
    }

    /// The day number, with the month name only on the last day of each same-month run.
    private static func dayNames(_ days: [DayOutlook]) -> [String] {
        days.enumerated().map { index, day in
            let nextMonth = index + 1 < days.count ? days[index + 1].dayMonth.split(separator: " ").last : nil
            return nextMonth == day.dayMonth.split(separator: " ").last
                ? String(day.dayMonth.prefix { $0 != " " }) : day.dayMonth
        }
    }

    static func scale(_ days: [DayOutlook]) -> ClosedRange<Double> {
        var low = (days.map(\.low).min() ?? 0).rounded(.down)
        var high = (days.map(\.high).max() ?? 0).rounded(.up)
        let missing = minimumScaleSpan - (high - low)
        if missing > 0 {
            low -= (missing / 2).rounded(.down)
            high += (missing / 2).rounded(.up)
        }
        return low...high
    }
}
