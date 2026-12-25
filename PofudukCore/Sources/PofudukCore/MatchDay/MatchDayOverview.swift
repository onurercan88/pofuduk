import Foundation

/// What the "Maç günü" card and screen write about a match. The short texts come from the same facts, clocks and rain
/// rules as the briefing, so what is read and what is heard cannot disagree.
public struct MatchDayOverview: Equatable, Sendable {
    /// One of the forecast hours around the kick-off.
    public struct Hour: Equatable, Sendable, Identifiable {
        public var time: Date
        /// On the user's clock, like the kick-off.
        public var clock: String
        /// The match starts in this hour.
        public var isKickoff: Bool
        public var condition: WeatherCondition
        public var isDay: Bool
        public var temperature: String
        /// Percent; nil when it is unknown or too small to be told.
        public var chance: Int?
        public var accessibilityLabel: String
        public var id: Date { time }
    }

    /// One of the coming days at the ground.
    public struct Day: Equatable, Sendable, Identifiable {
        public var date: Date
        /// "Bugün", "27 Aralık Pazar · maç günü"
        public var name: String
        public var condition: WeatherCondition
        /// False for today once the sun has set.
        public var isDay: Bool
        /// "12° / 4°"
        public var temperatures: String
        /// "Yağmur ihtimali %60 · kuvvetli rüzgâr"
        public var words: String
        public var accessibilityLabel: String
        public var id: Date { date }
    }

    /// "Fenerbahçe – Galatasaray", or only the club's name when there is no match to show.
    public var title: String
    public var competition: String?
    /// "Yarın · 20.00", "27 Aralık Pazar · saati belli değil"
    public var when: String?
    /// "Stadın saatiyle 19.00", only when the clocks differ.
    public var groundClock: String?
    /// "Chobani Stadyumu · Evinde"
    public var place: String?
    /// The weather in a few words, or why there is none; nil once the match is about over.
    public var summary: String?
    /// The symbol beside `summary`; nil when it does not tell the weather.
    public var condition: WeatherCondition?
    public var isDay = true
    /// Empty when only the day is known, and once the match is about over.
    public var hours: [Hour] = []
    /// From today on; empty without a forecast, and once the match is about over.
    public var comingDays: [Day] = []
    /// Below the coming days.
    public var comingNote = MatchDayTexts.comingNote
    /// What the reader has to know about the data: sample, old, not refreshed.
    public var notices: [String] = []
}

extension MatchDayCommentary {
    func overview(for facts: MatchDayFacts, now: Date, userZone: TimeZone) -> MatchDayOverview {
        let isOld = now.timeIntervalSince(facts.fixturesUpdatedAt) > Self.staleFixturesAfter
        var notices = isOld ? ["Maç bilgisi birkaç gündür yenilenmedi"] : []
        guard let fixture = facts.fixture, facts.plan != .passed else {
            return MatchDayOverview(title: facts.club.name, summary: facts.fixture == nil ? "Önümüzdeki haftalarda kayıtlı maç yok."
                                        : "Sıradaki maçın bilgisi henüz gelmedi.", notices: notices)
        }
        // Before the match has a forecast, only the coming days can be out of date: that is said beside them.
        let isStale = facts.snapshot?.isStale(at: now) == true, showsDaysOnly = facts.plan == .outOfRange
        if facts.snapshot?.source == .demo { notices.insert("Örnek veri — gerçek maç değil", at: 0) }
        if isStale, !showsDaysOnly { notices.append("Hava tahmini güncel olmayabilir") }

        let timing = Timing(fixture, facts: facts, now: now, userZone: userZone)
        if timing.dayOffset > Self.unlistedMatchAfterDays { notices.append("Bundan önce listede olmayan bir maç olabilir") }
        var clock = timing.userClock ?? "saati belli değil"
        if timing.hasStarted { clock += " (programa göre başladı)" } else if facts.confidence == .provisional { clock += " (kesinleşmedi)" }
        let venue = facts.venue.flatMap { $0.name.isEmpty ? nil : $0.name + ($0.approximate ? " (büyük ihtimalle)" : "") }
        let side = facts.side.map { $0 == .home ? "Evinde" : "Deplasmanda" }
        let place = [venue, side].compactMap { $0 }.joined(separator: " · ")

        var overview = MatchDayOverview(title: "\(facts.homeName) – \(facts.awayName)", competition: fixture.competition,
                                        when: "\(Self.capitalized(timing.date)) · \(clock)",
                                        groundClock: timing.groundClock.map { "Stadın saatiyle \($0)" }, place: place.isEmpty ? nil : place,
                                        notices: notices)
        let weather = shortWeather(facts, now: now)
        overview.summary = weather.text
        overview.condition = weather.condition
        overview.isDay = weather.isDay
        if weather.text != nil {
            overview.hours = hours(facts, userZone: userZone)
            overview.comingDays = comingDays(facts, now: now, userZone: userZone)
            if isStale, showsDaysOnly { overview.comingNote = "Bu tahmin güncel olmayabilir. " + overview.comingNote }
        }
        return overview
    }

    private func shortWeather(_ facts: MatchDayFacts, now: Date) -> (text: String?, condition: WeatherCondition?, isDay: Bool) {
        guard let ground = facts.ground else {
            return (facts.venue?.name.isEmpty == false ? "Bu stadın havasını henüz söyleyemiyorum." : "Bu maçın stadını bulamadım.", nil, true)
        }
        if facts.plan == .outOfRange { return ("Hava tahmini maça yaklaşık \(MatchDayHorizon.forecastDays) gün kala geliyor.", nil, true) }
        guard let snapshot = facts.snapshot else { return ("Stadın hava tahminine şu an ulaşamadım.", nil, true) }

        if case .hourly(let kickoff) = facts.plan {
            if now >= kickoff.addingTimeInterval(KickoffHours.matchSeconds) { return (nil, nil, true) }
            let from = max(kickoff, now)
            let hours = KickoffHours.during(snapshot.hourly, kickoff: kickoff, now: now)
            if let first = hours.first, first.time <= from {
                let isDay = snapshot.daily.isDaylight(at: from, timeZone: ground.timeZone)
                let sky = sky(falling(in: hours).first, conditions: hours.map(\.condition), isDay: isDay,
                              wind: Wind(speed: hours.compactMap(\.windSpeedKmh).max(), gust: hours.compactMap(\.windGustKmh).max(), thresholds))
                let lead = kickoff <= now ? "Statta şu sıralar" : "Maç saatinde"
                return ("\(lead) \(TurkishFormatting.shortTemperature(first.temperature)) · \(sky.words)", sky.condition, isDay)
            }
        }
        guard let forecast = facts.day else { return ("Bu maç için hava tahmini henüz yok.", nil, true) }
        let isDay = !Self.isEvening(of: forecast, zone: ground.timeZone, now: now)
        let sky = sky(on: forecast, isDay: isDay, snapshot: snapshot, zone: ground.timeZone, now: now)
        return ("Maç günü \(Self.temperatures(forecast)) · \(sky.words)", sky.condition, isDay)
    }

    private func sky(on forecast: DailyForecast, isDay: Bool, snapshot: WeatherSnapshot, zone: TimeZone,
                     now: Date) -> (words: String, condition: WeatherCondition) {
        let day = ahead(forecast, snapshot: snapshot, zone: zone, now: now)
        return sky(falling(on: day), conditions: [day.condition], isDay: isDay, wind: Wind(speed: day.maxWindKmh, gust: nil, thresholds))
    }

    /// The most important thing in the air. `conditions`: of the hours the match takes, the first one first.
    private func sky(_ falling: Falling?, conditions: [WeatherCondition], isDay: Bool, wind: Wind) -> (words: String, condition: WeatherCondition) {
        let first = conditions.first ?? .cloudy
        var words: String
        // A chance too small to be told as rain is not drawn as rain either.
        var condition = first.isPrecipitation ? WeatherCondition.cloudy : first
        if let falling {
            condition = falling.condition
            words = falling.chance.map { "\(falling.noun) ihtimali %\($0)" } ?? "\(falling.noun) \(falling.isLikely ? "bekleniyor" : "ihtimali var")"
        } else if conditions.contains(.thunderstorm) {
            words = "düşük gök gürültülü sağanak ihtimali"
        } else if conditions.contains(where: \.isPrecipitation) {
            words = "düşük yağış ihtimali"
        } else {
            words = TurkishFormatting.conditionName(first, isDay: isDay)
        }
        if wind.isStrong { words += " · kuvvetli rüzgâr" }
        return (words, condition)
    }

    private func hours(_ facts: MatchDayFacts, userZone: TimeZone) -> [MatchDayOverview.Hour] {
        guard case .hourly(let kickoff) = facts.plan, let ground = facts.ground, let snapshot = facts.snapshot else { return [] }
        return facts.hours.map { hour in
            let isKickoff = hour.time <= kickoff && kickoff < hour.time.addingTimeInterval(3600)
            let isDay = snapshot.daily.isDaylight(at: hour.time.addingTimeInterval(1800), timeZone: ground.timeZone)
            let clock = TurkishFormatting.clockTime(hour.time, timeZone: userZone)
            let chance = hour.precipitationProbability.flatMap { $0 >= thresholds.possiblePrecipitationProbability ? $0 : nil }
            // A match at 20.30 starts within the hour of 20.00: a screen reader must not hear 20.00 as its time.
            let start = !isKickoff ? "" : hour.time == kickoff ? ", maçın başladığı saat"
                : ", maçın başlama saati \(TurkishFormatting.clockTime(kickoff, timeZone: userZone))"
            let label = "Saat \(clock)\(start), \(TurkishFormatting.temperature(hour.temperature)), "
                + TurkishFormatting.conditionName(hour.condition, isDay: isDay) + (chance.map { ", yağış ihtimali yüzde \($0)" } ?? "")
            return MatchDayOverview.Hour(time: hour.time, clock: clock, isKickoff: isKickoff, condition: hour.condition, isDay: isDay,
                                         temperature: TurkishFormatting.shortTemperature(hour.temperature), chance: chance, accessibilityLabel: label)
        }
    }

    private func comingDays(_ facts: MatchDayFacts, now: Date, userZone: TimeZone) -> [MatchDayOverview.Day] {
        guard let zone = facts.ground?.timeZone, let snapshot = facts.snapshot else { return [] }
        let matchDay = facts.plan == .outOfRange ? nil : facts.day?.date
        return facts.comingDays(from: now).map { day in
            let isDay = !Self.isEvening(of: day, zone: zone, now: now)
            let sky = sky(on: day, isDay: isDay, snapshot: snapshot, zone: zone, now: now)
            let name = Self.capitalized(Self.nearDay(day.date, zone: zone, now: now, userZone: userZone) ?? TurkishFormatting.longDate(day.date, timeZone: zone))
                + (day.date == matchDay ? " · maç günü" : "")
            let spoken = "\(name), \(sky.words)".replacingOccurrences(of: " · ", with: ", ").replacingOccurrences(of: "%", with: "yüzde ")
            return MatchDayOverview.Day(date: day.date, name: name, condition: sky.condition, isDay: isDay, temperatures: Self.temperatures(day),
                                        words: Self.capitalized(sky.words),
                                        accessibilityLabel: "\(spoken), en yüksek \(TurkishFormatting.temperature(day.maxTemperature)), "
                                            + "en düşük \(TurkishFormatting.temperature(day.minTemperature))")
        }
    }

    private static func temperatures(_ day: DailyForecast) -> String {
        "\(TurkishFormatting.shortTemperature(day.maxTemperature)) / \(TurkishFormatting.shortTemperature(day.minTemperature))"
    }
}
