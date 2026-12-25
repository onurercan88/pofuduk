import Foundation

/// Pofuduk's words about a match and its weather. Subtitles and voice read the same sentences, so they avoid what a
/// Turkish voice gets wrong: no case ending is hung on a club or stadium name (foreign ones have no safe ending), and
/// minus degrees are written "eksi". Every claim comes from `MatchDayFacts`; what is only possible is said as such.
public struct MatchDayCommentary: Sendable {
    /// Days ahead from which the forecast is called uncertain (as on the travel screen).
    public static let uncertainFromDayOffset = 3
    /// The Worker refreshes twice a day; after this long without it a kick-off time may have moved unseen.
    public static let staleFixturesAfter: TimeInterval = 72 * 3600
    /// Clubs play about once a week: with a longer gap there may well be a match before it that no source lists (cup, league).
    static let unlistedMatchAfterDays = 7
    /// Felt temperature from which a match is hot for those who sit in the stand.
    static let hotFeelsLike: Double = 30
    /// How much cooler than the day's highest temperature a match is taken to be while its hour is open.
    static let coolerThanTheDaysHigh: Double = 4

    public var thresholds: WeatherThresholds
    public var clothing: ClothingRules

    public init(thresholds: WeatherThresholds = .default, clothing: ClothingRules = .default) {
        self.thresholds = thresholds
        self.clothing = clothing
    }

    /// `userZone`: the phone's zone. Days and times are told as the user lives them, with the stadium's own time
    /// beside it when it differs.
    public func briefing(for facts: MatchDayFacts, now: Date, userZone: TimeZone) -> Briefing {
        let isOld = now.timeIntervalSince(facts.fixturesUpdatedAt) > Self.staleFixturesAfter
        guard let fixture = facts.fixture else {
            return Briefing(sentences: ["\(facts.club.name) için önümüzdeki haftalarda kayıtlı bir maç bulamadım.",
                                        isOld ? "Maç bilgisi birkaç gündür yenilenmedi, yeni maçlar eklenmiş olabilir."
                                            : "Fikstür belli olunca buradan söylerim."], restingMood: .idle, theme: .cloudy)
        }
        if facts.plan == .passed {
            return Briefing(sentences: ["\(facts.club.name) için sıradaki maçın bilgisi henüz gelmedi.",
                                        "Biraz sonra tekrar bakalım."], restingMood: .idle, theme: .cloudy)
        }

        let timing = Timing(fixture, facts: facts, now: now, userZone: userZone)
        var s: [String] = []
        if timing.hasStarted, let clock = timing.userClock {
            s.append("Programa göre \(facts.homeName) ile \(facts.awayName) maçının başlama saati \(timing.day) \(clock).")
        } else {
            // With its competition: the sources do not list every league and cup, so it is the next one of that competition.
            let next = fixture.competition.map { "\($0) maçı" } ?? "maç"
            s.append("Sıradaki \(next) \(facts.homeName) ile \(facts.awayName) arasında.")
            s.append(whenSentence(timing, confidence: facts.confidence))
            if timing.dayOffset > Self.unlistedMatchAfterDays { s.append("Bundan önce listemde olmayan bir maç daha olabilir.") }
        }
        if isOld { s.append("Maç bilgisi birkaç gündür yenilenmedi, gün ve saat değişmiş olabilir.") }
        if let sentence = groundSentence(facts) { s.append(sentence) }

        guard facts.ground != nil else {
            // A stadium that has just been named is not "not found": only its place on the map is missing.
            s.append(facts.venue?.name.isEmpty == false ? "Bu stadın hava durumunu henüz söyleyemiyorum."
                : "Bu maçın stadını bulamadım, o yüzden havasını söyleyemiyorum.")
            return Briefing(sentences: s, restingMood: .idle, theme: .cloudy)
        }
        var weather = weatherPart(facts, timing: timing, now: now, userZone: userZone)
        if let snapshot = facts.snapshot, !weather.sentences.isEmpty {
            if snapshot.isStale(at: now) { weather.sentences.append("Bu bilgiler güncel olmayabilir.") }
            if snapshot.source == .demo { weather.sentences.append("Bu cevap örnek verilere dayanıyor.") }
        }
        s += weather.sentences
        if Self.tellsPastDays(timing), let sentence = pastSentence(facts.past) { s.append(sentence) }
        return Briefing(sentences: s, restingMood: weather.mood, theme: weather.theme)
    }

    // MARK: - The match

    /// The kick-off as the user's clock and calendar have it.
    struct Timing {
        /// "bugün", "yarın", "27 Aralık Pazar günü".
        var day: String
        /// The same outside a sentence: "bugün", "yarın", "27 Aralık Pazar".
        var date: String { day.hasSuffix(" günü") ? String(day.dropLast(5)) : day }
        /// Days from the user's today to the match's day.
        var dayOffset: Int
        /// nil when only the day is known.
        var userClock: String?
        /// Only when the ground's clock shows another time; with its day when that is another one too.
        var groundClock: String?
        /// The match falls on another calendar day at the ground than for the user.
        var isOtherDayAtGround = false
        var hasStarted = false

        init(_ fixture: MatchFixture, facts: MatchDayFacts, now: Date, userZone: TimeZone) {
            var user = Calendar(identifier: .gregorian)
            user.timeZone = userZone
            var local = Calendar(identifier: .gregorian)
            local.timeZone = facts.ground?.timeZone ?? MatchDayDates.timeZone(nil)
            let today = Self.dayNumber(now, user)

            if facts.confidence != .unknown, let kickoff = fixture.kickoffUtc {
                hasStarted = kickoff <= now
                let number = Self.dayNumber(kickoff, user)
                dayOffset = number - today
                day = Self.name(kickoff, user, today: today, hasStarted: hasStarted)
                userClock = TurkishFormatting.clockTime(kickoff, timeZone: userZone)
                if facts.ground != nil, local.timeZone.secondsFromGMT(for: kickoff) != userZone.secondsFromGMT(for: kickoff) {
                    isOtherDayAtGround = Self.dayNumber(kickoff, local) != number
                    groundClock = (isOtherDayAtGround ? Self.name(kickoff, local, today: today, hasStarted: hasStarted) + " " : "")
                        + TurkishFormatting.clockTime(kickoff, timeZone: local.timeZone)
                }
            } else {
                // A calendar date belongs to the ground; it is told as written, not moved into the user's zone.
                let start = MatchDayHorizon.dayStart(of: fixture, calendar: local) ?? now
                dayOffset = Self.dayNumber(start, local) - today
                day = Self.name(start, local, today: today, hasStarted: false)
            }
        }

        /// The date of `instant` in `calendar`, relative to the user's `today` where that is shorter.
        private static func name(_ instant: Date, _ calendar: Calendar, today: Int, hasStarted: Bool) -> String {
            switch dayNumber(instant, calendar) - today {
            case 0: return "bugün"
            case 1: return "yarın"
            case -1 where hasStarted: return "dün"
            default: return TurkishFormatting.longDate(instant, timeZone: calendar.timeZone) + " günü"
            }
        }

        static func dayNumber(_ instant: Date, _ calendar: Calendar) -> Int {
            let c = calendar.dateComponents([.year, .month, .day], from: instant)
            return MatchDayDates.daysSinceEpoch(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
        }
    }

    /// "bugün" or "yarın" for a day at the ground; nil for later days, and while the ground has another date than the user.
    static func nearDay(_ day: Date, zone: TimeZone, now: Date, userZone: TimeZone) -> String? {
        var ground = Calendar(identifier: .gregorian), user = ground
        (ground.timeZone, user.timeZone) = (zone, userZone)
        let today = Timing.dayNumber(now, ground)
        guard today == Timing.dayNumber(now, user) else { return nil }
        switch Timing.dayNumber(day, ground) - today {
        case 0: return "bugün"
        case 1: return "yarın"
        default: return nil
        }
    }

    private func whenSentence(_ timing: Timing, confidence: KickoffConfidence) -> String {
        guard let clock = timing.userClock else { return "Maç \(timing.day), saati henüz kesinleşmedi." }
        let start = "Maç \(timing.day), başlama saati \(confidence == .provisional ? "şimdilik " : "")"
        guard let groundClock = timing.groundClock else { return "\(start)\(clock)." }
        return "\(start)senin saatinle \(clock), stadın saatiyle \(groundClock)."
    }

    private func groundSentence(_ facts: MatchDayFacts) -> String? {
        let stadium = facts.venue.flatMap { venue in
            venue.name.isEmpty ? nil : "\(venue.approximate ? "büyük ihtimalle " : "")\(venue.name)"
        }
        switch (facts.side, stadium) {
        case (.home, let stadium?): return "\(facts.club.name) kendi evinde, stat \(stadium)."
        case (.away, let stadium?): return "\(facts.club.name) deplasmanda, stat \(stadium)."
        case (.home, nil): return "\(facts.club.name) kendi evinde."
        case (.away, nil): return "\(facts.club.name) deplasmanda."
        case (nil, let stadium?): return "Maçın oynanacağı stat \(stadium)."
        case (nil, nil): return nil
        }
    }

    // MARK: - The weather

    private struct Weather {
        var sentences: [String]
        var mood: CharacterMood = .idle
        var theme: WeatherTheme = .cloudy
    }

    private func weatherPart(_ facts: MatchDayFacts, timing: Timing, now: Date, userZone: TimeZone) -> Weather {
        if facts.plan == .outOfRange {
            return Weather(sentences: ["Hava tahmini maça yaklaşık \(MatchDayHorizon.forecastDays) gün kala geliyor, o zaman tekrar bakalım."]
                           + comingSentences(facts, now: now, userZone: userZone))
        }
        guard let ground = facts.ground, let snapshot = facts.snapshot else {
            return Weather(sentences: ["Stadın hava tahminine şu an ulaşamadım.", (facts.forecastError ?? .noData).turkishExplanation])
        }
        var weather: Weather
        if case .hourly(let kickoff) = facts.plan, now >= kickoff.addingTimeInterval(KickoffHours.matchSeconds) {
            // The match is about over: nothing left to say about its weather.
            return Weather(sentences: [])
        } else if case .hourly(let kickoff) = facts.plan,
                  let told = matchHours(KickoffHours.during(snapshot.hourly, kickoff: kickoff, now: now), kickoff: kickoff,
                                        snapshot: snapshot, zone: ground.timeZone, now: now) {
            weather = told
        } else if let day = facts.day {
            weather = matchDay(day, timing: timing, snapshot: snapshot, zone: ground.timeZone, now: now)
        } else {
            return Weather(sentences: ["Bu maç için hava tahmini henüz yok."])
        }
        if timing.dayOffset >= Self.uncertainFromDayOffset {
            weather.sentences.append("Maça daha birkaç gün var, tahmin değişebilir.")
        }
        return weather
    }

    /// The hours of the match. nil when the forecast lacks the hour it starts in (or, once it has started, this hour).
    private func matchHours(_ hours: [HourlyForecast], kickoff: Date, snapshot: WeatherSnapshot, zone: TimeZone, now: Date) -> Weather? {
        let from = max(kickoff, now)
        guard let first = hours.first, first.time <= from else { return nil }
        let started = kickoff <= now
        let isDay = snapshot.daily.isDaylight(at: from, timeZone: zone)
        let told = falling(in: hours)

        // Rain in the first hour is told by its own sentence, with its chance; "hava yağmurlu" would make it certain.
        let sky = first.condition.isPrecipitation ? "" : "hava \(TurkishFormatting.conditionName(first.condition, isDay: isDay)), "
        var air = "\(started ? "Statta şu sıralar" : "Maç saatinde") \(sky)sıcaklık \(TurkishFormatting.temperature(first.temperature))"
        if let feels = first.feelsLike, abs(feels - first.temperature) >= thresholds.notableFeelsLikeDifference {
            air += ", hissedilen \(TurkishFormatting.temperature(feels))"
        }
        var s = [air + "."]

        let during = started ? "Maçın kalanında" : "Maç sırasında"
        if !told.isEmpty {
            for (index, falling) in told.sorted(by: { $0.start < $1.start }).enumerated() {
                let lead = !started && falling.start > first.time ? "Maçın ilerleyen dakikalarında" : during
                s.append(index == 0 ? "\(lead) \(chance(of: falling))" : Self.capitalized(chance(of: falling, also: " da", alsoPossible: " de")))
            }
        } else if let slight = Self.slightChance(hours.map(\.condition)) {
            s.append("\(during) \(slight)")
        } else if Self.isComplete(hours, until: kickoff.addingTimeInterval(KickoffHours.matchSeconds)) {
            s.append("\(during) yağış beklenmiyor.")
        }

        let isFoggyLater = first.condition != .fog && hours.contains { $0.condition == .fog }
        if isFoggyLater { s.append("\(started ? during : "Maçın ilerleyen dakikalarında") sis olabilir.") }

        let wind = Wind(speed: hours.compactMap(\.windSpeedKmh).max(), gust: hours.compactMap(\.windGustKmh).max(), thresholds)
        if wind.isStrong { s.append(wind.sentence) }
        if !started {
            let felt = hours.map { $0.feelsLike ?? $0.temperature }
            s.append(remark(falling: told.first, conditions: hours.map(\.condition), isFoggy: first.condition == .fog || isFoggyLater, wind: wind,
                            cold: felt[0], heat: felt.max() ?? felt[0]))
        }
        return look(time: first.time, temperature: first.temperature, condition: first.condition, isDay: isDay,
                    falling: told.first(where: \.isLikely) ?? told.first, wind: wind, sentences: s)
    }

    /// Only the day is known, or the forecast has no hours for the match yet.
    private func matchDay(_ forecast: DailyForecast, timing: Timing, snapshot: WeatherSnapshot, zone: TimeZone, now: Date) -> Weather {
        let day = ahead(forecast, snapshot: snapshot, zone: zone, now: now)
        let lead: String
        switch (timing.isOtherDayAtGround, timing.dayOffset) {
        case (true, _): lead = "Maç günü statta" // the user's "bugün" is another day than the forecast's
        case (_, 0): lead = "Bugün"
        case (_, 1): lead = "Yarın"
        default: lead = "O gün"
        }
        let falling = falling(on: day), isDay = !Self.isEvening(of: forecast, zone: zone, now: now)
        let sky = day.condition.isPrecipitation ? "" : "hava \(TurkishFormatting.conditionName(day.condition, isDay: isDay)), "
        var s = ["\(lead) \(sky)sıcaklık \(Self.range(day.minTemperature, day.maxTemperature))."]
        s.append(Self.capitalized(falling.map { chance(of: $0) } ?? Self.slightChance([day.condition]) ?? "yağış beklenmiyor."))

        let wind = Wind(speed: day.maxWindKmh, gust: nil, thresholds)
        if wind.isStrong { s.append(wind.sentence) }
        if !timing.hasStarted {
            // The hour is open: cold is judged between the day's lowest and highest, heat near the highest.
            s.append(remark(falling: falling, conditions: [day.condition], isFoggy: day.condition == .fog, wind: wind,
                            cold: (day.minTemperature + day.maxTemperature) / 2, heat: day.maxTemperature - Self.coolerThanTheDaysHigh))
        }
        return look(time: day.date, temperature: day.maxTemperature, condition: day.condition, isDay: isDay, falling: falling,
                    wind: wind, sentences: s)
    }

    /// The character's look goes with the words: a wet hour that is not told (its chance is too small) does not show.
    private func look(time: Date, temperature: Double, condition: WeatherCondition, isDay: Bool, falling: Falling?, wind: Wind,
                      sentences: [String]) -> Weather {
        let isTold = !condition.isPrecipitation || (falling != nil && Self.kind([condition]) == falling?.kind)
        let current = CurrentWeather(time: time, temperature: temperature, feelsLike: temperature, condition: isTold ? condition : .cloudy,
                                     humidity: 0, windSpeedKmh: wind.speed ?? 0, windGustKmh: wind.gust, isDay: isDay)
        let outlook = falling.map {
            PrecipitationOutlook(kind: $0.kind ?? (temperature <= 1 ? .snow : .rain), start: $0.start, end: $0.start.addingTimeInterval(3600),
                                 lastsUntilEndOfDay: false, intensity: $0.intensity, maxProbability: $0.chance, totalMm: nil, isLikely: $0.isLikely)
        }
        let theme = WeatherSummaryEngine.theme(current: current, precipitation: outlook,
                                               wind: WindOutlook(maxSpeedKmh: wind.speed ?? 0, maxGustKmh: wind.gust, isStrong: wind.isStrong),
                                               now: time, leadTime: .infinity)
        return Weather(sentences: sentences, mood: theme == .stormy || wind.isVeryStrong ? .warning : .happy, theme: theme)
    }

    // MARK: - Rain, snow and storms

    struct Falling {
        /// nil: the source gives a chance but not what falls.
        var kind: PrecipitationKind?
        /// Of the first of its hours, for the symbol.
        var condition: WeatherCondition
        var start: Date
        var chance: Int?
        var isLikely: Bool
        var intensity: PrecipitationIntensity

        var noun: String {
            switch kind {
            case nil: return "yağış"
            case .thunderstorm: return "gök gürültülü sağanak"
            case .hail: return "dolu yağışı" // "dolu bekleniyor" about a stadium is also "expected to be full"
            case .snow: return "kar yağışı" // a voice reads "kar bekleniyor" as "kâr" (profit)
            case .sleet: return "karla karışık yağmur"
            case .rain:
                switch intensity {
                case .heavy: return "kuvvetli yağmur"
                case .light: return "hafif yağmur"
                case .moderate, .unknown: return "yağmur"
                }
            }
        }
    }

    /// What falls during the match, the most dangerous first. Every hour of it counts, not only the first wet spell: a
    /// thunderstorm or hail that is at least possible is always told, with its own chance, and beside it the rain or snow
    /// that is likely. Rain or snow that is only possible is told too, unless the storm's sentence already covers it.
    func falling(in hours: [HourlyForecast]) -> [Falling] {
        let engine = WeatherSummaryEngine(thresholds: thresholds)
        let wet = hours.filter(engine.isWetCandidate)
        let dangerous = [wet.filter { $0.condition == .thunderstorm }, wet.filter { $0.condition == .hail }].filter { !$0.isEmpty }
        let other = wet.filter { $0.condition != .thunderstorm && $0.condition != .hail }
        let likely = other.filter(engine.isLikelyWet)
        let storm = dangerous.flatMap { $0 }
        let tellsPossible = likely.isEmpty && !storm.contains(where: engine.isLikelyWet) && Self.addsTo(storm, other)
        return (dangerous + [tellsPossible ? other : likely]).compactMap { hours in
            hours.first.map {
                Falling(kind: Self.kind(hours.map(\.condition)), condition: $0.condition, start: $0.time, chance: hours.compactMap(\.precipitationProbability).max(),
                        isLikely: hours.contains(where: engine.isLikelyWet),
                        intensity: engine.intensity(for: hours, maxRate: hours.compactMap(\.precipitationMm).max()))
            }
        }
    }

    /// What falls on a day of which only the daily forecast is known.
    func falling(on day: DailyForecast) -> Falling? {
        let outlook = WeatherSummaryEngine(thresholds: thresholds).tomorrowOutlook(day)
        let isLikely = outlook?.precipitationLikely ?? false
        guard isLikely || outlook?.precipitationPossible == true else { return nil }
        return Falling(kind: Self.kind([day.condition]), condition: day.condition, start: day.date, chance: day.precipitationProbability,
                       isLikely: isLikely, intensity: day.condition == .heavyRain ? .heavy : .unknown)
    }

    /// Rain that comes before the storm or has a higher chance is news beside it. Always true without a storm.
    private static func addsTo(_ storm: [HourlyForecast], _ rain: [HourlyForecast]) -> Bool {
        guard let stormStart = storm.map(\.time).min(), let rainStart = rain.map(\.time).min() else { return true }
        func highest(_ hours: [HourlyForecast]) -> Int { hours.compactMap(\.precipitationProbability).max() ?? 0 }
        return rainStart < stormStart || highest(rain) > highest(storm)
    }

    /// Snow in one hour and rain in another is told as both. nil: no condition names anything that falls.
    static func kind(_ conditions: [WeatherCondition]) -> PrecipitationKind? {
        if conditions.contains(.thunderstorm) { return .thunderstorm }
        if conditions.contains(.hail) { return .hail }
        if conditions.contains(.sleet) { return .sleet }
        let rain = conditions.contains { [.drizzle, .rain, .heavyRain].contains($0) }
        if conditions.contains(.snow) { return rain ? .sleet : .snow }
        return rain ? .rain : nil
    }

    /// A wet condition whose chance is below "possible".
    private static func slightChance(_ conditions: [WeatherCondition]) -> String? {
        if conditions.contains(.thunderstorm) { return "düşük bir gök gürültülü sağanak ihtimali var." }
        return conditions.contains(where: \.isPrecipitation) ? "düşük bir yağış ihtimali var." : nil
    }

    /// "yağmur bekleniyor, ihtimal yüzde 80." / "kar yağışı ihtimali var, yüzde 40."; a second one is added with "da" / "de".
    private func chance(of falling: Falling, also: String = "", alsoPossible: String = "") -> String {
        if falling.isLikely { return "\(falling.noun)\(also) bekleniyor\(falling.chance.map { ", ihtimal yüzde \($0)" } ?? "")." }
        return "\(falling.noun) ihtimali\(alsoPossible) var\(falling.chance.map { ", yüzde \($0)" } ?? "")."
    }

    // MARK: - Wind

    struct Wind {
        var speed: Double?
        var gust: Double?
        var isStrong: Bool
        /// Gale force; gusts count as such from one and a half times the speed, the ratio of the "strong" thresholds.
        var isVeryStrong: Bool

        init(speed: Double?, gust: Double?, _ thresholds: WeatherThresholds) {
            self.speed = speed
            self.gust = gust
            isStrong = (speed ?? 0) >= thresholds.strongWindKmh || (gust ?? 0) >= thresholds.strongGustKmh
            isVeryStrong = (speed ?? 0) >= thresholds.veryStrongWindKmh || (gust ?? 0) >= thresholds.veryStrongWindKmh * 1.5
        }

        var sentence: String {
            guard let speed else { return "Ani esintiler saatte \(Int((gust ?? 0).rounded())) kilometreyi bulabilir." }
            var sentence = "Rüzgâr saatte \(Int(speed.rounded())) kilometreye kadar çıkabilir"
            if let gust, gust > speed + 5 { sentence += ", ani esintiler \(Int(gust.rounded())) kilometreyi bulabilir" }
            return sentence + "."
        }
    }

    // MARK: - The comment

    /// One line of comment, the most important thing first: what can hurt, then what gets you wet or cold, then the game.
    /// It gives advice to those who go, never news about the match. `cold` and `heat` are felt temperatures.
    private func remark(falling: Falling?, conditions: [WeatherCondition], isFoggy: Bool, wind: Wind, cold: Double, heat: Double) -> String {
        let warmly = "stada gideceksen sıkı giyin"
        let hot = "Hava çok sıcak olabilir, stada gideceksen bol su iç."
        if falling?.kind == .thunderstorm { return "Gök gürültülü havada maç gecikebilir, yola çıkmadan önce duyurulara bak." }
        if wind.isVeryStrong { return "Rüzgâr çok kuvvetli, stada gideceksen açık alanlarda dikkatli ol." }
        if let falling {
            switch falling.kind {
            case .hail: return "Stada gideceksen üstü kapalı bir yer seç."
            case .snow: return "\(Self.capitalized(warmly))\(falling.isLikely ? ", belki turuncu top bile görürüz" : "")."
            case _ where falling.kind == .sleet || cold < clothing.cold:
                return falling.isLikely ? "Zemin ıslak olabilir, \(warmly)." : "\(Self.capitalized(warmly))."
            default:
                // A raincoat, not an umbrella: many grounds do not let umbrellas in.
                if falling.isLikely { return "Zemin \(falling.intensity == .heavy ? "ağırlaşabilir" : "ıslak olabilir"), stada gideceksen yağmurluğunu al." }
                return heat >= Self.hotFeelsLike ? hot : "Stada gideceksen yağmurluğun yanında olsun."
            }
        }
        if conditions.contains(.thunderstorm) { return "Yola çıkmadan önce tahmine bir daha bak." }
        if heat >= Self.hotFeelsLike { return hot }
        if cold < clothing.cold { return "Tribün buz gibi olabilir, stada gideceksen kat kat giyin." }
        if wind.isStrong { return "Rüzgâr uzun topları şaşırtabilir." }
        if isFoggy { return "Sis görüşü düşürebilir." }
        if cold < clothing.cool { return "Tribün soğuk olabilir, \(warmly)." }
        if cold < clothing.mild { return "Hava serin, stada gideceksen üzerine bir şey al." }
        return conditions.contains(where: \.isPrecipitation) ? "Yine de futbol için fena bir hava değil." : "Futbol için güzel bir hava görünüyor."
    }

    // MARK: - The days before the match

    /// While the match is beyond the forecast: what the coming days at its ground are like.
    private func comingSentences(_ facts: MatchDayFacts, now: Date, userZone: TimeZone) -> [String] {
        let days = facts.comingDays(from: now)
        guard days.count > 1, let snapshot = facts.snapshot, let zone = facts.ground?.timeZone else { return [] }
        // This evening today's highest temperature is over.
        let highs = days.filter { !Self.isEvening(of: $0, zone: zone, now: now) }.map(\.maxTemperature)
        guard let low = highs.min(), let high = highs.max() else { return [] }
        let told = days.map { ahead($0, snapshot: snapshot, zone: zone, now: now) }
        func names(_ days: [DailyForecast]) -> String {
            let names = days.map { Self.nearDay($0.date, zone: zone, now: now, userZone: userZone) ?? TurkishFormatting.weekday($0.date, timeZone: zone) }
            let last = names[names.count - 1]
            return (names.count == 1 ? "" : names.dropLast().joined(separator: ", ") + " ve ") + last + (["bugün", "yarın"].contains(last) ? "" : " günü")
        }
        let likely = told.filter { falling(on: $0)?.isLikely == true }, possible = told.filter { falling(on: $0)?.isLikely == false }
        let rain: String
        if likely.isEmpty, possible.isEmpty {
            rain = told.contains { $0.condition.isPrecipitation } ? "Yağış ihtimali düşük." : "Yağış beklenmiyor."
        } else if likely.count == told.count || possible.count == told.count {
            rain = "Her gün yağış \(likely.isEmpty ? "ihtimali var" : "bekleniyor")."
        } else if likely.isEmpty || possible.isEmpty {
            rain = "\(Self.capitalized(names(likely + possible))) yağış \(likely.isEmpty ? "ihtimali var" : "bekleniyor")."
        } else {
            // The nearer days first.
            let startsLikely = likely[0].date < possible[0].date, later = startsLikely ? possible : likely
            let others = later.count > 1 && likely.count + possible.count == told.count ? "diğer günlerde" : names(later)
            rain = startsLikely
                ? "\(Self.capitalized(names(likely))) yağış bekleniyor, \(others) \(others.hasSuffix("yarın") ? "da" : "de") yağış ihtimali var."
                : "\(Self.capitalized(names(possible))) yağış ihtimali var, \(others) yağış bekleniyor."
        }
        return ["Stadın çevresinde önümüzdeki \(days.count) günde gündüz en yüksek sıcaklık \(Self.range(low, high)).", rain]
    }

    /// The last days say something about the pitch, so only a match that is near has them.
    func tellsPastDays(_ facts: MatchDayFacts, now: Date, userZone: TimeZone) -> Bool {
        facts.fixture.map { Self.tellsPastDays(Timing($0, facts: facts, now: now, userZone: userZone)) } ?? false
    }

    private static func tellsPastDays(_ timing: Timing) -> Bool { timing.dayOffset < uncertainFromDayOffset }

    /// Said only for five full days.
    private func pastSentence(_ past: PastWeather?) -> String? {
        guard let days = past?.days, days.count == OpenMeteoPastWeather.dayCount,
              let low = days.map(\.maxTemperature).min(), let high = days.map(\.maxTemperature).max() else { return nil }
        let warmth = "gündüz en yüksek sıcaklık \(Self.range(low, high))ydı."
        let amounts = days.compactMap(\.precipitationSumMm)
        guard amounts.count == days.count else { return "Stadın çevresinde son \(days.count) günde \(warmth)" }
        let total = amounts.reduce(0, +)
        if total >= 1 {
            return "Stadın çevresine son \(days.count) günde toplam yaklaşık \(Int(total.rounded())) milimetre yağış düştü, \(warmth)"
        }
        let dry = total < thresholds.minimumWetHourMm ? "yağışsız" : "neredeyse yağışsız"
        return "Stadın çevresinde son \(days.count) gün \(dry) geçti, \(warmth)"
    }

    // MARK: - Words

    /// "4 ile 9 derece arasında", "eksi 2 ile 3 derece arasında", "5 derece civarında".
    private static func range(_ low: Double, _ high: Double) -> String {
        let from = Int(low.rounded()), to = Int(high.rounded())
        if from == to { return "\(TurkishFormatting.temperature(low)) civarında" }
        return "\(from < 0 ? "eksi \(-from)" : "\(from)") ile \(TurkishFormatting.temperature(high)) arasında"
    }

    /// Every hour until `until` is there, without a gap.
    private static func isComplete(_ hours: [HourlyForecast], until: Date) -> Bool {
        guard let last = hours.last, last.time.addingTimeInterval(3600) >= until else { return false }
        return zip(hours, hours.dropFirst()).allSatisfy { $1.time.timeIntervalSince($0.time) <= 3600 }
    }

    /// The day as far as it is still ahead: of the ground's today only the hours that are left tell what falls and blows,
    /// not the rain of this morning.
    func ahead(_ forecast: DailyForecast, snapshot: WeatherSnapshot, zone: TimeZone, now: Date) -> DailyForecast {
        var day = Self.trusted(forecast, snapshot: snapshot, zone: zone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard calendar.isDate(now, inSameDayAs: day.date), Self.coversEnd(of: day.date, snapshot.hourly, zone: zone) else { return day }
        let left = snapshot.hourly.filter { $0.time > now.addingTimeInterval(-3600) && calendar.isDate($0.time, inSameDayAs: day.date) }
        guard let first = left.first else { return day }
        let told = falling(in: left), rain = told.first(where: \.isLikely) ?? told.first
        let chance = left.compactMap(\.precipitationProbability).max(), amounts = left.compactMap(\.precipitationMm)
        day.precipitationProbability = rain == nil ? chance.map { min($0, thresholds.possiblePrecipitationProbability - 1) } : rain?.chance
        day.precipitationSumMm = amounts.isEmpty ? nil : amounts.reduce(0, +)
        day.maxWindKmh = left.compactMap(\.windSpeedKmh).max() ?? day.maxWindKmh
        if let condition = rain?.condition ?? left.first(where: \.condition.isPrecipitation)?.condition {
            day.condition = condition
        } else if !left.contains(where: { $0.condition == day.condition }) {
            day.condition = first.condition
        }
        return day
    }

    /// It is this day at the ground and the sun has set there.
    static func isEvening(of day: DailyForecast, zone: TimeZone, now: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.isDate(now, inSameDayAs: day.date) && day.sunset.map { now >= $0 } ?? (calendar.component(.hour, from: now) >= 18)
    }

    /// Without its amount of rain when that was added up from the first hours only: it says nothing about the evening.
    static func trusted(_ day: DailyForecast, snapshot: WeatherSnapshot, zone: TimeZone) -> DailyForecast {
        guard !coversEnd(of: day.date, snapshot.hourly, zone: zone) else { return day }
        var day = day
        day.precipitationSumMm = nil
        return day
    }

    /// False when the hourly data stops inside the day that starts at `day`; a day without any hours is not cut short.
    private static func coversEnd(of day: Date, _ hourly: [HourlyForecast], zone: TimeZone) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let end = calendar.date(byAdding: .day, value: 1, to: day).map(calendar.startOfDay(for:)),
              let last = hourly.last(where: { $0.time >= day && $0.time < end }) else { return true }
        return last.time.addingTimeInterval(3600) >= end
    }

    static func capitalized(_ text: String) -> String {
        text.prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + text.dropFirst()
    }
}
