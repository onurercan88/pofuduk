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

    /// The wet period the forecast has just told.
    struct Told {
        var start: Date
        /// Exclusive.
        var end: Date
        var kind: PrecipitationKind
        /// How it was tied to the rain falling now; nil when nothing was said about a break or about going on.
        var relation: LaterPrecipitationRelation?
    }

    /// Hours asked about may go on into the day after: from its `morning` on it is named with its times.
    struct NextDay {
        var morning: Date
        var name: String
    }

    /// Rain or sleet is falling right now. Snow never asks for an umbrella here.
    public var fallingNow: Bool
    /// While it is falling: when the wet run under way ends; nil when the forecast shows this hour dry.
    public var runningUntil: Date?
    /// The current hour, as the start of that run.
    var runningFrom: Date?
    /// The run under way is still wet in the last hour asked about.
    public var runningToEnd: Bool
    /// Wet periods still to come, in time order (the run under way is not repeated here).
    public var later: [Window]
    public var periodEnd: Date
    /// Hourly data reaches the end of the period, so "dry the rest of the time" can be said.
    public var isComplete: Bool
    /// What is falling right now, snow included.
    var current: WeatherCondition?
    /// The wet hours with a thunderstorm in the forecast.
    var thunderHours: [Date] = []
    /// The wet hours with hail in the forecast: an umbrella is not enough against it.
    var hailHours: [Date] = []
    /// Some hour is heavy by its amount, or by the provider's condition when there is none.
    public var hasHeavyRain: Bool
    /// Snow asks for no umbrella, but with it now or in one of the hours "dry the rest of the time" is not true.
    var hasSnow: Bool = false
    /// While it is falling: at least two dry hours come before the next wet one, which is a real break
    /// (`LaterPrecipitationRelation` does not trust a single dry hour either).
    var breaksFirst: Bool = false
    var hourCount: Int
    /// The current hour counts as wet while it is falling, whatever the forecast says about it.
    var wetHourCount: Int
    var likelyHourCount: Int

    public var isNeeded: Bool { fallingNow || !later.isEmpty }
    public var isLikely: Bool { fallingNow || later.contains(where: \.isLikely) }
    /// Most of the hours asked about are likely wet: no point in listing times.
    var isMostlyWet: Bool { likelyHourCount >= 4 && likelyHourCount * 3 >= hourCount * 2 }
    var hasDryHours: Bool { wetHourCount < hourCount }

    // MARK: - Words

    /// Empty when no umbrella is needed. `day` ("Yarın", "Cumartesi") goes before the times of another day; `period`
    /// ("Bu gece") is what the hours are called when they are only a part of the day.
    public func sentences(timeZone: TimeZone, day: String? = nil, phrasing: Phrasing = .standalone,
                          period: String? = nil) -> [String] {
        sentences(timeZone: timeZone, day: day, phrasing: phrasing, told: nil, period: period)
    }

    func sentences(timeZone: TimeZone, day: String?, period: String?, nextDay: NextDay?) -> [String] {
        sentences(timeZone: timeZone, day: day, phrasing: .standalone, told: nil, period: period, nextDay: nextDay)
    }

    /// `told`: the period the forecast has just told; only with `.afterForecast`.
    func sentences(timeZone: TimeZone, day: String? = nil, phrasing: Phrasing, told: Told?, period: String? = nil,
                   nextDay: NextDay? = nil) -> [String] {
        guard isNeeded else { return [] }
        var result: [String] = []
        /// What is said about dry hours: always last, after the warnings about the wet ones.
        var dry: String?
        let canCallDry = isComplete && !hasSnow
        func clock(_ date: Date) -> String { TurkishFormatting.clockTime(date, timeZone: timeZone) }
        func isNextDay(_ date: Date) -> Bool { nextDay.map { date >= $0.morning } ?? false }
        func lead(_ start: Date) -> String { isNextDay(start) ? nextDay!.name + " saat" : day.map { "\($0) saat" } ?? "Saat" }
        func isOpen(_ window: Window) -> Bool { window.end >= periodEnd }
        /// "Saat 08.00 ile 09.00 arasında", "Saat 14.00 sonrasında", and two of them.
        func times(_ windows: [Window]) -> String {
            let first = windows[0]
            let lead = lead(first.start)
            guard windows.count > 1 else { return span(first.start, first.end, lead: lead, timeZone: timeZone) }
            let second = windows[1]
            let then = isNextDay(second.start) && !isNextDay(first.start) ? nextDay!.name.lowercasedDay + " saat" : "saat"
            if isOpen(second) {
                return "\(lead) \(clock(first.start)) ile \(clock(first.end)) arasında ve \(then) \(clock(second.start)) sonrasında"
            }
            return "\(lead) \(clock(first.start)) ile \(clock(first.end)) ve \(then) \(clock(second.start)) ile \(clock(second.end)) arasında"
        }

        let warning = self.warning(phrasing, told, timeZone: timeZone, nextDay: nextDay)
        var strength: [String] = []
        if let warning {
            if !warning.isAboutNow { strength = [warning.text] }
        } else if phrasing == .standalone, hasHeavyRain {
            strength = ["Yer yer kuvvetli yağış olabilir."]
        }
        if fallingNow {
            result.append(phrasing == .standalone ? "Şu an yağış var, şimdi çıkacaksan şemsiye al."
                                                  : "Şimdi çıkacaksan şemsiye al.")
            if let warning, warning.isAboutNow { result.append(warning.text) }
            if runningToEnd {
                if phrasing == .standalone || told.map({ tellsLaterEnd(than: $0.end) }) ?? false {
                    result.append(isComplete ? "Yağış gün sonuna kadar sürebilir." : "Yağış bir süre daha sürebilir.")
                }
            } else if let end = runningUntil {
                if later.isEmpty, canCallDry {
                    dry = "Saat \(clock(end)) sonrasında yağış beklenmiyor."
                } else if later.isEmpty, !hasSnow, phrasing == .standalone {
                    dry = "Yağışın saat \(clock(end)) civarında dinmesi bekleniyor."
                }
            } else if later.isEmpty, canCallDry, phrasing == .standalone {
                dry = "Sonraki saatlerde yağış beklenmiyor."
            }
        }

        // Falling now and again later: "take one now" and "you may need one at seven" are one thought, so the later
        // hours are tied to now, with the break between them unless the forecast has just told it, has just told that
        // there is none (`goesOn`: a period still ahead was told as the rain falling now), or it may be snow.
        let goesOn: Bool
        if fallingNow, !breaksFirst, let told, told.relation == .continues || told.relation == .intensifies {
            goesOn = runningUntil.map { told.start >= $0 } ?? true
        } else {
            goesOn = false
        }
        let pause = fallingNow && told?.relation != .resumes && !goesOn && !hasSnow ? runningUntil : nil
        func need(_ when: String, _ words: String) -> String {
            guard fallingNow else { return "\(when) şemsiye \(words)" }
            guard let pause else { return "\(when) da \(words)" }
            return "Yağış saat \(clock(pause)) sonrasında ara verebilir, ama \(when.lowercasedFirst) şemsiye yine \(words)"
        }

        let likely = later.filter(\.isLikely)
        let possible = later.filter { !$0.isLikely }
        // Not with a break first: "mostly wet in the coming hours" is not true then.
        if isMostlyWet, !likely.isEmpty, !(fallingNow && breaksFirst) {
            // "Take it with you" has been said already while it is falling.
            result.append(fallingNow ? "Önümüzdeki saatlerde de hava çoğunlukla yağışlı görünüyor."
                : "\(period ?? day ?? "Önümüzdeki saatlerde") hava çoğunlukla yağışlı görünüyor; şemsiyeni al.")
            return result + strength
        }

        if !likely.isEmpty {
            if likely.count > 2, fallingNow {
                result.append("Yağış aralıklı olarak sürecek gibi görünüyor, şemsiyen yanında kalsın.")
                // The snow may come first.
                if likely[0].start != told?.start, !hasSnow {
                    result.append("Sonraki yağış \(times([likely[0]]).lowercasedFirst) bekleniyor.")
                }
            } else if likely.count > 2 {
                result.append("Şemsiyen yanında olsun: aralıklı yağış var, ilki \(times([likely[0]]).lowercasedFirst).")
            } else {
                result.append(need(times(likely), "lazım olacak gibi görünüyor") + ".")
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
                result.append(fallingNow && pause == nil ? "Sonra da zaman zaman gerekebilir\(doubt)."
                    : need("Zaman zaman", "gerekebilir") + "\(doubt).")
            } else {
                result.append(need(times(possible), "lazım olabilir") + "\(doubt).")
            }
        }
        // Only when every wet window has been named: after "the first one is at …" the other hours are not all dry.
        if let last = later.last, canCallDry, hasDryHours, likely.isEmpty || possible.isEmpty,
           likely.count <= 2, possible.count <= 2 {
            if goesOn {
                // Told as going on until then: only what comes after is dry.
                dry = isOpen(last) ? nil : "Sonrasında yağış beklenmiyor."
            } else if isOpen(last), later.count == 1, pause != nil || told?.relation == .resumes {
                // The break and the rest of the day have both been told: no other hours are left.
            } else if told?.relation == .resumes, let runningFrom, let runningUntil,
                      runningUntil.timeIntervalSince(runningFrom) > 3600 {
                // "It may stop" without a time: the hours until then are not dry.
            } else {
                dry = "Diğer saatlerde yağış beklenmiyor."
            }
        }
        return result + strength + (dry.map { [$0] } ?? [])
    }

    /// The run under way goes on past `end`, and `sentences` tells until when: no other length of it fits then.
    func tellsLaterEnd(than end: Date) -> Bool {
        guard let runningUntil, !hasSnow, isComplete || !later.isEmpty else { return false }
        return runningUntil > end
    }

    /// A thunderstorm or hail, with its hours unless it is there in all the wet ones: "o sırada" must not point to
    /// another shower. After the forecast only what that has not told: it names one wet period of the day.
    private func warning(_ phrasing: Phrasing, _ told: Told?, timeZone: TimeZone, nextDay: NextDay?) -> (text: String, isAboutNow: Bool)? {
        func untold(_ hours: [Date], _ kind: PrecipitationKind, now: WeatherCondition) -> [Date] {
            guard phrasing == .afterForecast else { return hours }
            guard let told, told.kind != kind else { return [] }
            return hours.filter { hour in
                let isTold = hour >= told.start && hour < told.end
                let isTheOneNow = current == now && runningUntil.map { hour < $0 } ?? false
                return !isTold && !isTheOneNow
            }
        }
        func words(_ hours: [Date], _ name: String, now: WeatherCondition, _ umbrella: String, _ advice: String)
            -> (text: String, isAboutNow: Bool)? {
            guard let first = hours.first, let last = hours.last else { return nil }
            if first == last, first == runningFrom {
                return ("Şu sıralar \(name) \(current == now ? "var" : "da olabilir"); \(umbrella)\(advice).", true)
            }
            let end = last.addingTimeInterval(3600)
            let text = "\(name) olabilir; \(umbrella)o sırada \(advice)."
            let isSolid = end.timeIntervalSince(first) == Double(hours.count) * 3600
            if isSolid, first == runningFrom ?? later.first?.start, end == later.last?.end ?? runningUntil {
                return (text.prefix(1).uppercased() + text.dropFirst(), false)
            }
            let lead = nextDay.flatMap { first >= $0.morning ? $0.name + " saat" : nil } ?? "Saat"
            return ("\(span(first, end, lead: lead, timeZone: timeZone)) \(isSolid ? "" : "zaman zaman ")\(text)", false)
        }
        return words(untold(thunderHours, .thunderstorm, now: .thunderstorm), "gök gürültülü sağanak", now: .thunderstorm,
                     "", "açık alanda kalma")
            ?? words(untold(hailHours, .hail, now: .hail), "dolu", now: .hail, "şemsiye yetmez, ", "kapalı bir yerde kal")
    }

    /// "Saat 08.00 ile 09.00 arasında", "Saat 14.00 sonrasında"
    private func span(_ start: Date, _ end: Date, lead: String, timeZone: TimeZone) -> String {
        let from = "\(lead) \(TurkishFormatting.clockTime(start, timeZone: timeZone))"
        return end >= periodEnd ? "\(from) sonrasında"
            : "\(from) ile \(TurkishFormatting.clockTime(end, timeZone: timeZone)) arasında"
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

        // The current hour is wet while it is falling, whatever the forecast says about it.
        let dryAhead = fallingNow ? hours.dropFirst(max(running.count, 1)).prefix { !summary.isWetCandidate($0) }.count : 0
        let toEnd = !running.isEmpty && running.count == hours.count
        let isComplete = hours.last.map { $0.time >= periodEnd.addingTimeInterval(-3600) } ?? false
        return UmbrellaAdvice(
            fallingNow: fallingNow,
            runningUntil: running.last.map { $0.time.addingTimeInterval(3600) },
            runningFrom: running.first?.time,
            runningToEnd: toEnd,
            later: windows,
            periodEnd: periodEnd,
            isComplete: isComplete,
            current: current,
            thunderHours: hours.filter { isWet($0) && $0.condition == .thunderstorm }.map(\.time),
            hailHours: hours.filter { isWet($0) && $0.condition == .hail }.map(\.time),
            hasHeavyRain: hours.contains { hour in
                guard isWet(hour) else { return false }
                return hour.precipitationMm.map { $0 >= thresholds.heavyRainMmPerHour } ?? (hour.condition == .heavyRain)
            },
            hasSnow: current == .snow || hours.contains { $0.condition == .snow && summary.isWetCandidate($0) },
            breaksFirst: !windows.isEmpty && dryAhead >= 2,
            hourCount: hours.count,
            wetHourCount: hours.filter(isWet).count + (fallingNow && running.isEmpty && !hours.isEmpty ? 1 : 0),
            likelyHourCount: hours.filter(isLikely).count
        )
    }
}

private extension String {
    /// "Saat 08.00 …" in the middle of a sentence.
    var lowercasedFirst: String {
        // "ilki Pazar saat 02.00 civarında": the name of a day keeps its capital.
        if TurkishFormatting.weekdayNames.contains(where: hasPrefix) { return self }
        return prefix(1).lowercased(with: Locale(identifier: "tr_TR")) + dropFirst()
    }
}
