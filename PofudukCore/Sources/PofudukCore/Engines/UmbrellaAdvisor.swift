import Foundation

/// What to say about an umbrella. The one source for it: the briefing, the clothing screen, "do I need an umbrella?"
/// and the morning greeting all read it, so they cannot contradict each other.
///
/// Built from the hours still ahead and what is falling right now. Never from the daily probability (it also covers
/// hours already gone) and never from what the character looks like.
public struct UmbrellaAdvice: Equatable, Sendable {
    /// Consecutive wet hours of the same chance level.
    public struct Window: Equatable, Sendable {
        public var start: Date
        /// Exclusive.
        public var end: Date
        public var maxProbability: Int?
        /// At or above the "likely" threshold.
        public var isLikely: Bool
    }

    public enum Phrasing: Sendable {
        /// Nothing about the weather has been said yet.
        case standalone
        /// The forecast has just been told: only what it means for the umbrella.
        case afterForecast
    }

    /// Rain or sleet is falling right now. Snow never asks for an umbrella here.
    public var fallingNow: Bool
    /// While it is falling: when the wet run under way ends; nil when the forecast shows this hour dry.
    public var runningUntil: Date?
    /// The run under way is still wet in the last hour asked about.
    public var runningToEnd: Bool
    /// Wet periods still to come, in time order (the run under way is not repeated here).
    public var later: [Window]
    public var periodEnd: Date
    /// Hourly data reaches the end of the period, so "dry the rest of the time" can be said.
    public var isComplete: Bool
    public var hasThunder: Bool
    /// Some wet hour has hail in the forecast: an umbrella is not enough against it.
    public var hasHail: Bool = false
    /// Some hour is heavy by its amount, or by the provider's condition when there is none.
    public var hasHeavyRain: Bool
    var hourCount: Int
    var wetHourCount: Int
    var likelyHourCount: Int

    public var isNeeded: Bool { fallingNow || !later.isEmpty }
    public var isLikely: Bool { fallingNow || later.contains(where: \.isLikely) }
    /// Most of the hours asked about are likely wet: no point in listing times.
    var isMostlyWet: Bool { likelyHourCount >= 4 && likelyHourCount * 3 >= hourCount * 2 }
    var hasDryHours: Bool { wetHourCount < hourCount }

    // MARK: - Words

    /// Empty when no umbrella is needed. `day` ("Yarın", "Cumartesi") goes before the times of another day.
    public func sentences(timeZone: TimeZone, day: String? = nil, phrasing: Phrasing = .standalone) -> [String] {
        guard isNeeded else { return [] }
        var result: [String] = []
        func clock(_ date: Date) -> String { TurkishFormatting.clockTime(date, timeZone: timeZone) }
        let lead = day.map { "\($0) saat" } ?? "Saat"
        func isOpen(_ window: Window) -> Bool { window.end >= periodEnd }
        /// "Saat 08.00 ile 09.00 arasında", "Saat 14.00 sonrasında", and two of them.
        func times(_ windows: [Window]) -> String {
            let first = windows[0]
            guard windows.count > 1 else {
                return isOpen(first) ? "\(lead) \(clock(first.start)) sonrasında"
                    : "\(lead) \(clock(first.start)) ile \(clock(first.end)) arasında"
            }
            let second = windows[1]
            if isOpen(second) {
                return "\(lead) \(clock(first.start)) ile \(clock(first.end)) arasında ve saat \(clock(second.start)) sonrasında"
            }
            return "\(lead) \(clock(first.start)) ile \(clock(first.end)) ve saat \(clock(second.start)) ile \(clock(second.end)) arasında"
        }

        if fallingNow {
            result.append(phrasing == .standalone ? "Şu an yağış var, şimdi çıkacaksan şemsiye al."
                                                  : "Şimdi çıkacaksan şemsiye al.")
            if runningToEnd {
                if phrasing == .standalone {
                    result.append(isComplete ? "Yağış gün sonuna kadar sürebilir." : "Yağış bir süre daha sürebilir.")
                }
            } else if let end = runningUntil {
                if later.isEmpty, isComplete {
                    result.append("Saat \(clock(end)) sonrasında yağış beklenmiyor.")
                } else if phrasing == .standalone {
                    result.append("Yağışın saat \(clock(end)) civarında dinmesi bekleniyor.")
                }
            } else if later.isEmpty, isComplete, phrasing == .standalone {
                result.append("Sonraki saatlerde yağış beklenmiyor.")
            }
        }

        let likely = later.filter(\.isLikely)
        let possible = later.filter { !$0.isLikely }
        if isMostlyWet, !likely.isEmpty {
            let when = day ?? "Önümüzdeki saatlerde"
            // "Take it with you" has been said already while it is falling.
            let take = fallingNow ? "." : "; şemsiyeni al."
            result.append("\(when) hava çoğunlukla yağışlı görünüyor\(take)")
            return result + strength(phrasing)
        }

        if !likely.isEmpty {
            if likely.count > 2 {
                result.append("Şemsiyen yanında olsun: aralıklı yağış var, ilki \(times([likely[0]]).lowercasedFirst).")
            } else {
                result.append("\(times(likely)) şemsiye lazım olacak gibi görünüyor.")
            }
            if possible.count == 1 {
                result.append("\(times(possible)) da düşük bir ihtimal var.")
            } else if possible.count > 1 {
                result.append("Başka saatlerde de düşük bir yağış ihtimali var.")
            }
        } else if !possible.isEmpty {
            let probability = possible.compactMap(\.maxProbability).max()
            let oneHour = possible.count == 1 && possible[0].end.timeIntervalSince(possible[0].start) <= 3600
            let chance = probability.map { oneHour ? "yüzde \($0)" : "en fazla yüzde \($0)" }
            let doubt = phrasing == .standalone ? chance.map { "; ihtimal \($0), kesin değil" } ?? "; kesin değil" : ""
            if possible.count > 2 {
                result.append("Zaman zaman şemsiye gerekebilir\(doubt).")
            } else {
                result.append("\(times(possible)) şemsiye lazım olabilir\(doubt).")
            }
        }
        // Only when every wet window has been named: after "the first one is at …" the other hours are not all dry.
        if !later.isEmpty, isComplete, hasDryHours, likely.isEmpty || possible.isEmpty,
           likely.count <= 2, possible.count <= 2 {
            result.append("Diğer saatlerde yağış beklenmiyor.")
        }
        return result + strength(phrasing)
    }

    /// The forecast has already warned about these when it was told first.
    private func strength(_ phrasing: Phrasing) -> [String] {
        guard phrasing == .standalone else { return [] }
        if hasThunder { return ["Gök gürültülü sağanak olabilir; o sırada açık alanda kalma."] }
        if hasHail { return ["Dolu olabilir; şemsiye yetmez, o sırada kapalı bir yerde kal."] }
        return hasHeavyRain ? ["Yer yer kuvvetli yağış olabilir."] : []
    }

    /// A short line for the advice list on the home screen; nil when no umbrella is needed.
    public func note(timeZone: TimeZone) -> String? {
        if fallingNow { return "Şimdi çıkacaksan şemsiye al" }
        guard !later.isEmpty else { return nil }
        let shown = later.contains(where: \.isLikely) ? later.filter(\.isLikely) : later
        func clock(_ date: Date) -> String { TurkishFormatting.clockTime(date, timeZone: timeZone) }
        let times = shown.count > 2 ? "aralıklı yağış" : shown.map {
            $0.end >= periodEnd ? "\(clock($0.start)) sonrası" : "\(clock($0.start))–\(clock($0.end))"
        }.joined(separator: ", ")
        return shown[0].isLikely ? "Şemsiye al: \(times)" : "Şemsiye yanında olsun: \(times) (ihtimal)"
    }
}

public struct UmbrellaAdvisor: Sendable {
    public var thresholds: WeatherThresholds

    public init(thresholds: WeatherThresholds = .default) {
        self.thresholds = thresholds
    }

    /// `hours`: the hours asked about, in order; for today from the current one on. `current`: the condition now,
    /// only when `hours` starts with the current hour. `periodEnd`: the end of the asked day; `.distantFuture` for a
    /// part of a day, so nothing is claimed about what comes after it.
    public func advice(hours: [HourlyForecast], current: WeatherCondition? = nil, periodEnd: Date) -> UmbrellaAdvice {
        let summary = WeatherSummaryEngine(thresholds: thresholds)
        func isWet(_ hour: HourlyForecast) -> Bool { hour.condition != .snow && summary.isWetCandidate(hour) }
        func isLikely(_ hour: HourlyForecast) -> Bool { hour.condition != .snow && summary.isLikelyWet(hour) }

        let fallingNow = current.map { $0.isPrecipitation && $0 != .snow } ?? false
        let running = fallingNow ? Array(hours.prefix(while: isWet)) : []
        var windows: [UmbrellaAdvice.Window] = []
        for hour in hours.dropFirst(running.count) where isWet(hour) {
            let end = hour.time.addingTimeInterval(3600)
            if var last = windows.last, last.end == hour.time, last.isLikely == isLikely(hour) {
                last.end = end
                last.maxProbability = [last.maxProbability, hour.precipitationProbability].compactMap { $0 }.max()
                windows[windows.count - 1] = last
            } else {
                windows.append(.init(start: hour.time, end: end, maxProbability: hour.precipitationProbability,
                                     isLikely: isLikely(hour)))
            }
        }

        let toEnd = !running.isEmpty && running.count == hours.count
        let isComplete = hours.last.map { $0.time >= periodEnd.addingTimeInterval(-3600) } ?? false
        return UmbrellaAdvice(
            fallingNow: fallingNow,
            runningUntil: running.last.map { $0.time.addingTimeInterval(3600) },
            runningToEnd: toEnd,
            later: windows,
            periodEnd: periodEnd,
            isComplete: isComplete,
            hasThunder: hours.contains { isWet($0) && $0.condition == .thunderstorm },
            hasHail: hours.contains { isWet($0) && $0.condition == .hail },
            hasHeavyRain: hours.contains { hour in
                guard isWet(hour) else { return false }
                return hour.precipitationMm.map { $0 >= thresholds.heavyRainMmPerHour } ?? (hour.condition == .heavyRain)
            },
            hourCount: hours.count,
            wetHourCount: hours.filter(isWet).count,
            likelyHourCount: hours.filter(isLikely).count
        )
    }
}

private extension String {
    /// "Saat 08.00 …" in the middle of a sentence.
    var lowercasedFirst: String {
        prefix(1).lowercased(with: Locale(identifier: "tr_TR")) + dropFirst()
    }
}
