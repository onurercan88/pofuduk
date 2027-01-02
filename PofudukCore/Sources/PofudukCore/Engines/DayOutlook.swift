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

/// A quarter of a day, as the "Yarın" card draws it, in the order a day is lived.
public struct DayQuarter: Equatable, Sendable, Identifiable {
    /// 06–12, 12–18, 18–24 and then 00–06 of the next day, in the place's time zone: the night follows the evening.
    public enum Slot: Int, CaseIterable, Sendable {
        case morning, afternoon, evening, night

        /// Hours after the day's midnight.
        var startHour: Int { (rawValue + 1) * 6 }

        public var turkishName: String {
            switch self {
            case .morning: return "Sabah"
            case .afternoon: return "Öğle"
            case .evening: return "Akşam"
            case .night: return "Gece"
            }
        }

        /// "Öğlen kar" reads as speech; "Öğle" is the column's name.
        var adverb: String { self == .afternoon ? "öğlen" : turkishName.lowercased(with: Locale(identifier: "tr_TR")) }
    }

    public var id: Slot { slot }
    public var slot: Slot
    /// What falls in this part if anything does in any of its hours; otherwise the sky of most of them.
    public var condition: WeatherCondition
    /// Average of the part's hours.
    public var temperature: Double
    /// The highest hourly chance (0...100) in the part; nil when the source gives none.
    public var rainChance: Int?
    /// Daylight in the middle of the part (sun or moon).
    public var isDay: Bool
    /// What falls in the hours in which it is likely, not only possible: the rain when a storm beside it is only
    /// possible. nil when no hour is like that.
    public var likelyCondition: WeatherCondition?
    /// What falls here is likely, not only possible; false in a dry part.
    public var isLikely: Bool { likelyCondition != nil }

    /// One or two words under the icon.
    public var shortName: String { Self.shortName(condition, isDay: isDay) }

    static func shortName(_ condition: WeatherCondition, isDay: Bool) -> String {
        switch condition {
        case .clear: return isDay ? "Güneşli" : "Açık"
        case .partlyCloudy: return "Parçalı"
        case .cloudy: return "Bulutlu"
        case .fog: return "Sisli"
        case .drizzle: return "Çisenti"
        case .rain: return "Yağmurlu"
        case .heavyRain: return "Sağanak"
        case .thunderstorm: return "Gök gürültülü"
        case .snow: return "Karlı"
        case .sleet: return "Karla karışık"
        case .hail: return "Dolu"
        case .windy: return "Rüzgârlı"
        }
    }
}

/// What every column of "Yarından Sonraki Günler" has, whether the day comes from the regular forecast (`DayOutlook`)
/// or from the scenarios of the long-range report (`DayTendency`).
public protocol DayColumnFacts: Sendable {
    var date: Date { get }
    var timeZone: TimeZone { get }
    var low: Double { get }
    var high: Double { get }
    var windKmh: Double? { get }
    var wind: WindLevel? { get }
    /// One or two words under the icon, so that the icon alone never has to be understood.
    var shortName: String { get }
}

extension DayColumnFacts {
    /// "8 Aralık"
    public var dayMonth: String { TurkishFormatting.dayMonth(date, timeZone: timeZone) }
    /// "Salı"
    public var weekday: String { TurkishFormatting.weekday(date, timeZone: timeZone) }

    /// "28 km/sa", rounded; nil without wind data.
    public var windValueText: String? { windKmh.map { "\(Int($0.rounded())) km/sa" } }
    /// "orta" etc. next to the number, so the strength never depends on the number alone.
    public var windLevelText: String? { wind?.turkishName }
}

/// One day of the regular forecast, ready to draw: tomorrow's card and the "yarından sonraki günler" columns.
public struct DayOutlook: DayColumnFacts, Equatable, Identifiable {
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
    /// Morning, afternoon, evening and the night after; only for tomorrow, and empty unless the hours cover all four.
    public var parts: [DayQuarter] = []

    public var shortName: String { DayQuarter.shortName(condition, isDay: true) }

    /// The line under "Yarın": when something falls, not only that it does ("Sabah kar", "Gün boyu yağmur"),
    /// and "ihtimali" when it is only possible.
    public var headline: String {
        let wholeDay = TurkishFormatting.conditionName(condition)
        guard !parts.isEmpty else { return Self.sentenceCased(wholeDay) }

        // Neighbouring parts with the same thing falling are said together, as likely as the likeliest of them.
        var groups: [(noun: String, slots: [DayQuarter.Slot], isLikely: Bool)] = []
        for part in parts {
            guard let noun = CharacterPersonalityEngine.precipitationNoun(part.condition) else { continue }
            if let last = groups.last, last.noun == noun {
                groups[groups.count - 1].slots.append(part.slot)
                groups[groups.count - 1].isLikely = last.isLikely || part.isLikely
            } else {
                groups.append((noun, [part.slot], part.isLikely))
            }
        }
        guard let first = groups.first else {
            // The day as a whole is wet but no hour says when: only a chance, not a time.
            guard let noun = CharacterPersonalityEngine.precipitationNoun(condition) else { return Self.sentenceCased(wholeDay) }
            return Self.sentenceCased("\(noun) ihtimali var")
        }
        func what(_ noun: String, _ isLikely: Bool) -> String { isLikely ? noun : "\(noun) ihtimali" }
        if groups.count == 1, first.slots.count == parts.count { return "Gün boyu \(what(first.noun, first.isLikely))" }

        let said = groups.map { group in
            let names = group.slots.map(\.adverb)
            let when = names.count == 1 ? names[0]
                : names.dropLast().joined(separator: ", ") + " ve " + names[names.count - 1]
            return "\(when) \(what(group.noun, group.isLikely))"
        }
        return Self.sentenceCased(said.joined(separator: ", "))
    }

    private static func sentenceCased(_ text: String) -> String {
        text.prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + text.dropFirst()
    }

    /// One combined sentence-ish label for VoiceOver, e.g. "8 Aralık Salı, bulutlu, en yüksek 12 derece, …".
    public func accessibilityLabel(title: String) -> String {
        var said = [title, parts.isEmpty ? TurkishFormatting.conditionName(condition) : headline,
                    "en yüksek \(TurkishFormatting.temperature(high))", "en düşük \(TurkishFormatting.temperature(low))"]
        if parts.isEmpty, let rainChance { said.append("yağış ihtimali yüzde \(rainChance)") }
        for part in parts {
            said.append("\(part.slot.turkishName) \(TurkishFormatting.conditionName(part.condition, isDay: part.isDay))")
            said.append(TurkishFormatting.temperature(part.temperature))
            if let chance = part.rainChance, chance >= 20 { said.append("yağış ihtimali yüzde \(chance)") }
        }
        if let windKmh, let wind {
            said.append("rüzgâr \(wind.turkishName), saatte \(Int(windKmh.rounded())) kilometreye kadar")
        }
        return said.joined(separator: ", ")
    }
}

/// Several days drawn together: shared title and one temperature scale, so the bars compare.
public struct DayOutlookSeries: Equatable, Sendable {
    /// Days of the regular forecast; empty when there is none for the place.
    public var days: [DayOutlook]
    /// The days right after them, from the scenarios of the long-range report; empty without a report.
    public var tendencies: [DayTendency] = []
    /// "8 – 9 – 10 Aralık"
    public var title: String
    /// "8, 9 ve 10 Aralık" for VoiceOver.
    public var spokenTitle: String
    /// Whole degrees; at least `DayOutlookEngine.minimumScaleSpan` wide, so a mild stretch is not drawn as a drama.
    public var scale: ClosedRange<Double>

    /// The line under the row: which kinds of days it holds, and that there is more to the side.
    public var note: String {
        let kinds: String
        if tendencies.isEmpty {
            kinds = "Günlük tahmin; ilerleyen günlerde değişebilir."
        } else if days.isEmpty {
            kinds = "Bu günler kesin tahmin değil, eğilim: senaryoların orta değeri. Tarih uzaklaştıkça belirsizlik artar."
        } else {
            kinds = "İlk günler günlük tahmin; “\(DayTendency.word)” yazan günler kesin tahmin değil, senaryoların orta değeri. "
                + "Tarih uzaklaştıkça belirsizlik artar."
        }
        return days.count + tendencies.count > 3 ? kinds + " Diğer günler için yana kaydır." : kinds
    }

    /// The day's low…high as fractions of the scale (0 = scale bottom), never thinner than a visible sliver.
    public func bar(for day: any DayColumnFacts) -> ClosedRange<Double> {
        let span = scale.upperBound - scale.lowerBound
        let low = min(1, max(0, (day.low - scale.lowerBound) / span))
        let high = min(1, max(0, (day.high - scale.lowerBound) / span))
        let sliver = DayOutlookEngine.minimumBarFraction
        if high - low >= sliver { return low...high }
        let start = min(low, 1 - sliver)
        return start...(start + sliver)
    }
}

extension Calendar {
    /// 06 to 18 of a day: the hours whose sky stands for the day in its column.
    func daytime(of day: Date) -> DateInterval? {
        guard let start = date(bySettingHour: 6, minute: 0, second: 0, of: day),
              let end = date(bySettingHour: 18, minute: 0, second: 0, of: day), start < end else { return nil }
        return DateInterval(start: start, end: end)
    }
}

/// Turns the regular daily forecast into `DayOutlook`s, and the long-range report's days after it into
/// `DayTendency`s. Facts only; the views decide how to draw them.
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
                          // The word is chosen from the number the card shows: 19.6 reads "20", which is "orta".
                          windKmh: day.maxWindKmh, wind: day.maxWindKmh.map { windLevel($0.rounded()) })
    }

    public func windLevel(_ kmh: Double) -> WindLevel {
        if kmh >= thresholds.veryStrongWindKmh { return .veryStrong }
        if kmh >= thresholds.strongWindKmh { return .strong }
        return kmh >= thresholds.moderateWindKmh ? .moderate : .light
    }

    /// Tomorrow in the place's time zone, with its four parts; nil when the forecast doesn't reach it.
    public func tomorrow(in snapshot: WeatherSnapshot, now: Date) -> DayOutlook? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = snapshot.place.timeZone
        guard let target = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
              let forecast = snapshot.daily.first(where: { calendar.isDate($0.date, inSameDayAs: target) })
        else { return nil }
        var day = outlook(for: forecast, timeZone: snapshot.place.timeZone)
        day.condition = columnCondition(of: forecast, hourly: snapshot.hourly, calendar: calendar)
        day.parts = parts(of: forecast, hourly: snapshot.hourly, calendar: calendar)
        // The hours before tomorrow's morning are tonight and not on the card: when only they are wet, the day's
        // own "rain" must not become the headline.
        let morning = target.addingTimeInterval(Double(DayQuarter.Slot.morning.startHour) * 3600)
        if !day.parts.isEmpty, !day.parts.contains(where: { $0.condition.isPrecipitation }),
           snapshot.hourly.contains(where: { $0.time >= target && $0.time < morning && $0.condition.isPrecipitation }) {
            day.condition = Self.condition(of: day.parts.map(\.condition))
        }
        return day
    }

    /// All four or none: a part without hours is never filled in from the others.
    private func parts(of day: DailyForecast, hourly: [HourlyForecast], calendar: Calendar) -> [DayQuarter] {
        let midnight = calendar.startOfDay(for: day.date)
        let rain = WeatherSummaryEngine(thresholds: thresholds)
        let found: [DayQuarter] = DayQuarter.Slot.allCases.compactMap { slot in
            let from = midnight.addingTimeInterval(Double(slot.startHour) * 3600)
            let hours = hourly.filter { $0.time >= from && $0.time < from.addingTimeInterval(6 * 3600) }
            guard !hours.isEmpty else { return nil }
            let middle = from.addingTimeInterval(3 * 3600)
            let likely = hours.filter {
                $0.condition.isPrecipitation && rain.effectiveProbability($0) >= thresholds.likelyPrecipitationProbability
            }
            return DayQuarter(slot: slot, condition: Self.condition(of: hours.map(\.condition)),
                              temperature: hours.map(\.temperature).reduce(0, +) / Double(hours.count),
                              rainChance: hours.compactMap(\.precipitationProbability).max(),
                              isDay: [day].isDaylight(at: middle, timeZone: calendar.timeZone),
                              likelyCondition: likely.isEmpty ? nil : Self.condition(of: likely.map(\.condition)))
        }
        return found.count == DayQuarter.Slot.allCases.count ? found : []
    }

    /// Anything falling beats the sky, and the most notable kind beats the others. Without it, the condition of
    /// most hours; a tie goes to the cloudier one.
    static func condition(of conditions: [WeatherCondition]) -> WeatherCondition {
        let notable: [WeatherCondition] = [.drizzle, .rain, .heavyRain, .sleet, .snow, .hail, .thunderstorm]
        if let falling = notable.last(where: conditions.contains) { return falling }
        let cloudier: [WeatherCondition] = [.clear, .windy, .partlyCloudy, .cloudy, .fog]
        var best = WeatherCondition.cloudy
        var bestCount = 0
        for sky in cloudier {
            let count = conditions.filter { $0 == sky }.count
            if count > 0, count >= bestCount { (best, bestCount) = (sky, count) }
        }
        return best
    }

    /// The condition a day's column shows. Some sources name a day after its worst hour, so an hour of fog at dawn makes it
    /// a foggy day: when less than half of the daytime is foggy, the column takes what its other hours have. Without all of
    /// these hours the source's word stays.
    private func columnCondition(of day: DailyForecast, hourly: [HourlyForecast], calendar: Calendar) -> WeatherCondition {
        guard day.condition == .fog, let daytime = calendar.daytime(of: day.date) else { return day.condition }
        let hours = hourly.filter { $0.time >= daytime.start && $0.time < daytime.end }.map(\.condition)
        let foggy = hours.filter { $0 == .fog }.count
        guard Double(hours.count) * 3600 >= daytime.duration, foggy * 2 < hours.count else { return day.condition }
        return Self.condition(of: hours.filter { $0 != .fog })
    }

    /// The days after tomorrow (today 6 Aralık: 8, 9, 10 Aralık …), as far as the forecast goes unless `count`
    /// says less. Only days the forecast really has: a source with a shorter forecast gives fewer.
    ///
    /// With a long-range report the row goes on with its days, up to day 16 (the default `count`): from the day after
    /// the last regular one, or from the day after tomorrow when no regular forecast reaches it. They are kept apart
    /// (`tendencies`), because they are no daily forecast. Neither kind of day: nil.
    /// - Parameter snapshot: nil when there is no regular forecast for the place of the report.
    public func daysAfterTomorrow(in snapshot: WeatherSnapshot?, goingOnWith report: EnsembleReport? = nil, now: Date,
                                  count: Int = 14) -> DayOutlookSeries? {
        guard count > 0, let timeZone = snapshot?.place.timeZone ?? report?.timeZone else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: now)
        let targets = (2...(1 + count)).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }

        var days: [DayOutlook] = []
        var later = targets
        for (index, target) in targets.enumerated() {
            guard let day = snapshot?.daily.first(where: { calendar.isDate($0.date, inSameDayAs: target) }) else { continue }
            var column = outlook(for: day, timeZone: timeZone)
            column.condition = columnCondition(of: day, hourly: snapshot?.hourly ?? [], calendar: calendar)
            days.append(column)
            later = Array(targets.dropFirst(index + 1))
        }
        var tendencies: [DayTendency] = []
        if let report, Self.isSamePlace(snapshot, report) {
            tendencies = self.tendencies(of: report, on: later, calendar: calendar)
        }

        var all: [any DayColumnFacts] = days
        all += tendencies as [any DayColumnFacts]
        guard !all.isEmpty else { return nil }
        return DayOutlookSeries(days: days, tendencies: tendencies, title: Self.title(all),
                                spokenTitle: Self.spokenTitle(all), scale: Self.scale(all))
    }

    // MARK: - Labels and scale

    /// "8 – 9 – 10 Aralık"; across a month change "30 Kasım – 1 – 2 Aralık" (a month name closes each run).
    /// More than three days are named by their ends: "8 – 15 Aralık".
    static func title(_ days: [any DayColumnFacts]) -> String { dayNames(ends(days)).joined(separator: " – ") }

    private static func ends(_ days: [any DayColumnFacts]) -> [any DayColumnFacts] {
        guard days.count > 3, let first = days.first, let last = days.last else { return days }
        return [first, last]
    }

    /// "8, 9 ve 10 Aralık"; "30 Kasım, 1 ve 2 Aralık"; "8 ile 15 Aralık arası".
    static func spokenTitle(_ days: [any DayColumnFacts]) -> String {
        let names = dayNames(ends(days))
        if days.count > 3 { return names.joined(separator: " ile ") + " arası" }
        guard let last = names.last else { return "" }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " ve " + last
    }

    /// The day number, with the month name only on the last day of each same-month run.
    private static func dayNames(_ days: [any DayColumnFacts]) -> [String] {
        days.enumerated().map { index, day in
            let nextMonth = index + 1 < days.count ? days[index + 1].dayMonth.split(separator: " ").last : nil
            return nextMonth == day.dayMonth.split(separator: " ").last
                ? String(day.dayMonth.prefix { $0 != " " }) : day.dayMonth
        }
    }

    static func scale(_ days: [any DayColumnFacts]) -> ClosedRange<Double> {
        var low = (days.map { $0.low }.min() ?? 0).rounded(.down)
        var high = (days.map { $0.high }.max() ?? 0).rounded(.up)
        let missing = minimumScaleSpan - (high - low)
        if missing > 0 {
            low -= (missing / 2).rounded(.down)
            high += (missing / 2).rounded(.up)
        }
        return low...high
    }
}
