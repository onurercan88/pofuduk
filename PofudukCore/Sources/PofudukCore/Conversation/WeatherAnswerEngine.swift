import Foundation

/// Answers a resolved question from a snapshot. Every number comes from the snapshot; if the requested
/// day or hours are not covered, it says so instead of guessing.
public struct WeatherAnswerEngine: Sendable {
    public var thresholds: WeatherThresholds
    private let summary: WeatherSummaryEngine
    private let outlooks: WeatherOutlookEngine
    private let dates = ForecastDateResolver()

    /// Days the long-range report covers, today included (16 days of GEFS).
    private static let longRangeDays = 16

    fileprivate static func clock(_ hour: Int) -> String { String(format: "%02d.00", hour) }

    /// Answered from the hours of the day; the others also use the whole day's values, or what is measured now.
    private static let hourlyTopics: [WeatherTopic] = [.rain, .rainTiming, .umbrella, .snow, .hail, .thunder, .fog, .sunny]

    public init(thresholds: WeatherThresholds = .default) {
        self.thresholds = thresholds
        self.summary = WeatherSummaryEngine(thresholds: thresholds)
        self.outlooks = WeatherOutlookEngine(thresholds: thresholds)
    }

    /// Whether the answer to this question looks at the long-range report: the app fetches it only then.
    /// "Kar ne zaman yağacak?" and "Ne zaman güneşli günler olacak?" always do; "Yağmur ne zaman yağacak?" only when
    /// nothing is falling now or expected for the rest of today.
    public func needsLongRange(for query: ResolvedQuery, snapshot: WeatherSnapshot, now: Date) -> Bool {
        let query = settled(query, snapshot: snapshot, now: now)
        guard query.looksAhead else { return false }
        switch query.topic {
        case .snow: return snapshot.current.condition != .snow
        case .sunny: return true
        case .rainTiming:
            guard let day = dates.days(for: query.date, now: now, timeZone: snapshot.place.timeZone).first else { return false }
            return rainLooksAhead(DayContext(day: day, snapshot: snapshot, now: now, dayPart: nil, multiDay: false))
        default: return false
        }
    }

    /// What the asked hours stand for at this time of today. In the afternoon "saat 8'de" is 20.00, in the evening "saat
    /// 2'de" is the coming night's and "sabah" tomorrow's. `isDated`: today was named, so tomorrow is not meant. `days`: from today.
    private func upcoming(_ part: DayPart, _ later: LaterTime?, isDated: Bool, now: Date, calendar: Calendar) -> (part: DayPart, days: Int) {
        let hour = calendar.component(.hour, from: now), minute = calendar.component(.minute, from: now)
        let asked = part.span
        var shifts = [0, 12], said = 0
        switch later {
        case nil: return (part, 0)
        case .fromNow(let minutes)?:
            // "3 saat içinde": the hour it ends in is still asked about, but "24 saat" is not the same hour twice.
            if part.span.count > 1 { return (.span(0, hour + min((minute + minutes + 59) / 60, 24)), 0) }
            let then = hour + (minute + minutes) / 60
            if then < 24 { return (.hour(then), 0) }
            // Past midnight the same hour of the next day is no longer this night's.
            let isThisNight = then < DayPart.night.span.upperBound && !DayPart.smallHours.contains(hour)
            return isThisNight ? (.nightHour(then - 24), 0) : (.hour(then % 24), then / 24)
        case .tomorrow(let from)?: return (part, !isDated && hour >= from ? 1 : 0)
        case .evening(let minute)?: said = minute
        case .next(let every, let minute)?:
            said = minute
            // Half past midnight "saat 2'de" is two in the morning.
            if !isDated { shifts = every == 12 ? (DayPart.smallHours.contains(hour) ? [-12, 0, 12, 24] : [0, 12, 24]) : [0, 24] }
        }
        // "Akşama kadar", said at half past six, is this evening; later it is tomorrow's. "6'ya kadar" is the morning's six.
        if part == .span(0, LaterTime.eveningHour), shifts != [0, 12, 24], (LaterTime.eveningHour..<DayPart.night.span.lowerBound).contains(hour) { return (.evening, 0) }
        let isHour = asked.count == 1, isUntil = asked.lowerBound == 0 && !isHour
        let isAfter = !isUntil && (asked.upperBound == 24 || asked.upperBound == DayPart.night.span.upperBound) && !isHour
        for shift in shifts {
            let from = isUntil ? 0 : asked.lowerBound + shift
            let to = isAfter ? (from < DayPart.night.span.lowerBound ? 24 : DayPart.night.span.upperBound) : asked.upperBound + shift
            guard from >= 0 else { continue }
            if isDated, to > 24, shift > 0 { break }
            // "9'dan 5'e kadar çalışıyorum", said in the evening: tomorrow's working day, not the night.
            if shift == 12, !isHour, !isUntil, !isAfter, asked.count >= 7 { continue }
            // "Saat 8'de" said at ten past eight is the next one; "beşten sonra" may have begun a while ago.
            let isAhead = isHour ? from > hour || (from == hour && minute < said + 10) : isAfter ? from >= hour - 3 : to > hour
            // Before the evening nobody means two at night by "saat 2'de".
            guard isAhead, isUntil || !(25..<30).contains(from) || hour >= 21 else { continue }
            if isHour {
                if from >= DayPart.night.span.upperBound { return (.hour(from - 24), 1) }
                if from >= 24 { return (.nightHour(from - 24), 0) }
                return (shift < 0 ? .nightHour(from) : .hour(from), 0)
            }
            // "Öğlene kadar", asked in the evening, starts now.
            if isUntil { return (.span(0, to), 0) }
            if from >= 28 { return (isAfter ? .span(from - 24, 24) : .span(from - 24, to - 24), 1) }
            return (isAfter ? .span(from, to) : .hours(from, to), 0)
        }
        return (part, 0)
    }

    /// The day and the hours that are meant at this time. "Öğlen yağmur var mı?" → "Yağmur ne zaman yağacak?" at three:
    /// noon was only carried over from the question before. It is over, so this one is answered as if no part had been
    /// named; so is one that asks when it rains after a part without rain. The sunscreen question is about the day's sun,
    /// even after one about the evening.
    private func settled(_ query: ResolvedQuery, snapshot: WeatherSnapshot, now: Date) -> ResolvedQuery {
        guard query.dayPart != nil else { return query }
        // "3 saat sonra" always counts from now.
        var isFromNow = false
        if case .fromNow? = query.later { isFromNow = true }
        var fresh = query
        fresh.dayPart = nil
        fresh.dayPartInherited = false
        // Hours counted from now named no day: "ne zaman yağacak?" goes on with the next rain.
        if isFromNow { fresh.datePhrased = false }
        let isDaysSun = query.dayPartInherited && query.topic == .uv
        var query = query
        func context() -> DayContext? {
            let days = dates.days(for: query.date, now: now, timeZone: snapshot.place.timeZone)
            guard days.count == 1 else { return nil }
            return DayContext(day: days[0], snapshot: snapshot, now: now, dayPart: query.dayPart, multiDay: false)
        }
        guard var asked = context() else { return isDaysSun ? fresh : query }
        if asked.isToday, let part = query.dayPart {
            let isDated = query.date != .today
            let next = upcoming(part, query.later, isDated: isDated, now: now, calendar: asked.calendar)
            // "Sabah yağmur var mı?" → "Peki öğlen?" in the evening: both are tomorrow's; "Peki gece?" is not, but it is of
            // the day that "48 saat sonra" named.
            let earlier = isDated || isFromNow ? 0
                : query.earlier.map { days(of: $0, for: next.part, asked: part, now: now, calendar: asked.calendar) }.max() ?? 0
            query.dayPart = next.part
            // On that day "8'de" is not counted from the present hour: it is read as after a day and an hour that were named.
            if earlier > next.days {
                query.dayPart = part
                if case .next(every: 12, _)? = query.later, let hour = query.earlier.last(where: { $0.minutesToTheHour != nil }) {
                    let before = upcoming(hour.part, hour.later, isDated: false, now: now, calendar: asked.calendar).part
                    query.dayPart = part.inTheEvening(of: before) ?? part
                }
            }
            let ahead = max(next.days, earlier)
            if ahead > 0 { query.date = ahead == 1 ? .tomorrow : .inDays(ahead) }
            if isDaysSun { fresh.date = query.date }
            guard let moved = context() else { return isDaysSun ? fresh : query }
            asked = moved
        }
        if isDaysSun { return fresh }
        if asked.isOver { return query.dayPartInherited ? fresh : query }
        guard query.dayPartInherited, query.topic == .rainTiming else { return query }
        let day = DayContext(day: asked.day, snapshot: snapshot, now: now, dayPart: nil, multiDay: false)
        return day.precipitatingNow || summary.precipitationOutlook(in: asked.hours) == nil ? fresh : query
    }

    /// The day, counted from today, of a time that was asked about before, for the question about `part` that follows it
    /// (`asked`: as it was said, before the present hour made it "saat 20'de" or the coming night's).
    private func days(of time: EarlierTime, for part: DayPart, asked: DayPart, now: Date, calendar: Calendar) -> Int {
        let earlier = upcoming(time.part, time.later, isDated: false, now: now, calendar: calendar), hours = earlier.part.span
        if time.minutesToTheHour != nil {
            let isSmallHour = DayPart.smallHours.contains(hours.lowerBound)
            // "Peki gece?" is the night that hour belongs to.
            if asked.span.upperBound > 24 { return isSmallHour ? max(earlier.days - 1, 0) : earlier.days }
            // "20 saat sonra", past midnight again, was still the night's: "sabah" is the coming morning.
            return earlier.days == 1 && isSmallHour ? 0 : earlier.days
        }
        guard part.span.upperBound <= 24 else { return 0 }
        if case .fromNow? = time.later {
            // "Önümüzdeki 24 saatte" → "Peki sabah?": today's or tomorrow's, whichever those hours have more of.
            let left = part.span.upperBound - max(part.span.lowerBound, calendar.component(.hour, from: now))
            return min(hours.upperBound - 24, part.span.upperBound) - part.span.lowerBound > max(left, 0) ? 1 : 0
        }
        // "Akşama kadar", asked at night, went on to tomorrow evening.
        return hours.lowerBound == 0 && hours.upperBound > 36 ? 1 : earlier.days
    }

    private func minutesToCome(_ query: ResolvedQuery) -> Int? {
        guard case .span? = query.dayPart, case .fromNow(let minutes)? = query.later else { return nil }
        return minutes
    }

    /// Half past midnight, "Bu akşam yağmur var mı?" → "Peki gece?" is about the night to come.
    private func isComingNight(_ query: ResolvedQuery, now: Date, calendar: Calendar) -> Bool {
        query.earlier.contains {
            let time = upcoming($0.part, $0.later, isDated: false, now: now, calendar: calendar), end = time.part.span.upperBound
            // "Yarım saat sonra" and "saat 2'de" are of this night; "16 saat sonra", "23 saat sonra" and "önümüzdeki 24
            // saatte" are not.
            if case .fromNow? = $0.later, time.days > 0 || end > 24 { return true }
            return end <= 24 && end > DayPart.morning.span.lowerBound
        }
    }

    /// Nothing is falling and nothing more is expected today: the rain answer goes on with the next rain.
    private func rainLooksAhead(_ c: DayContext) -> Bool {
        c.isToday && !c.precipitatingNow && summary.precipitationOutlook(in: c.hours) == nil
    }

    /// - Parameter longRange: the long-range days of the place, for the questions about the coming days; nil when the
    ///   place has none (outside its coverage, or they could not be had).
    public func answer(_ query: ResolvedQuery, snapshot: WeatherSnapshot, now: Date,
                       longRange: [OutlookDay]? = nil) -> Briefing {
        var briefing = compose(query, snapshot: snapshot, now: now, longRange: longRange)
        // A place outside the provinces is said first: most answers never name the place they are about.
        if let place = query.namedPlace, !query.topic.isSmallTalk {
            briefing.sentences.insert("\(place.name) için bakıyorum.", at: 0)
        }
        return briefing
    }

    /// The name of a place was in the question but nothing was found under it.
    public func placeNotFound(_ mention: String) -> Briefing {
        Briefing(sentences: ["\(mention) için bir yer bulamadım.",
                             "Bir şehir adı söylersen bakarım; yazılışını ve internet bağlantını da kontrol edebilirsin."],
                 restingMood: .thinking, theme: .cloudy)
    }

    private func compose(_ query: ResolvedQuery, snapshot: WeatherSnapshot, now: Date,
                         longRange: [OutlookDay]?) -> Briefing {
        if let reply = smallTalk(for: query) { return reply }
        let query = settled(query, snapshot: snapshot, now: now)
        let tz = snapshot.place.timeZone
        let requested = dates.days(for: query.date, now: now, timeZone: tz)
        let covered = dates.covered(requested, in: snapshot)
        let theme = WeatherSummaryEngine().analyze(snapshot, now: now).theme
        if requested.isEmpty {
            return Briefing(sentences: ["Bu günler geride kaldı.", "Bugünü ve sonrasını sorabilirsin."], restingMood: .thinking, theme: theme)
        }
        var asksADate = false
        if case .calendarDay = query.date { asksADate = true }

        // "Kar ne zaman yağacak?", "Ne zaman güneşli günler olacak?": no day named, so the coming days are looked at.
        // Not while it is snowing: "Kar ne kadar sürecek?" is about that snow.
        let isSnowingNow = query.topic == .snow && snapshot.current.condition == .snow
        if query.looksAhead, !isSnowingNow, let kind = Self.outlookKind(of: query.topic) {
            let outlook = outlooks.outlook(kind, snapshot: snapshot, longRange: longRange, now: now)
            return outlookBriefing(outlook, query: query, snapshot: snapshot, now: now, theme: theme)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        if asksADate, let day = requested.first {
            if day < calendar.startOfDay(for: now) {
                return Briefing(sentences: ["\(TurkishFormatting.dayMonth(day, timeZone: tz)) geride kaldı.",
                                            "Bugünü ve sonrasını sorabilirsin."], restingMood: .thinking, theme: theme)
            }
        }

        guard !covered.isEmpty else {
            let maxDays = (snapshot.daily.count > 0 ? snapshot.daily.count : 1)
            var missing = "Bu tarih için henüz bir tahminim yok."
            if asksADate, let day = requested.first {
                missing = "\(TurkishFormatting.longDate(day, timeZone: tz)) için henüz bir tahminim yok."
            }
            var reply = [missing, "Şu an en fazla \(maxDays) günlük tahmin verebiliyorum."]
            // The long-range screen looks further, in likelihoods; it is about the place on the home screen.
            if asksADate, query.province == nil, query.namedPlace == nil, let day = requested.first,
               day.timeIntervalSince(now) < Double(Self.longRangeDays - 1) * 86_400 {
                reply.append("Uzak günlerin olasılıklarına \"Önümüzdeki Günlerde Hava Nasıl?\" ekranından bakabilirsin.")
            }
            return Briefing(sentences: reply, restingMood: .sad, theme: theme)
        }

        if case .days(_, let last) = query.date {
            var sentences = days(query.topic, covered.map {
                DayContext(day: $0, snapshot: snapshot, now: now, dayPart: nil, multiDay: covered.count > 1)
            })
            if last != nil, covered.count < requested.count { sentences.append("Sonraki günler için tahmin henüz yayımlanmadı.") }
            if snapshot.isStale(at: now) { sentences.append("Bu bilgiler güncel olmayabilir.") }
            return Briefing(sentences: sentences, restingMood: mood(for: query.topic, theme: theme), theme: theme)
        }

        var sentences: [String] = []
        var summarized: [DayContext] = []
        var rainOutlook: WeatherOutlook?
        var stormFound = false
        var hailFound = false
        var over: String?
        for day in covered {
            // Sunrise and sunset belong to the day, whatever part of it was named.
            let part = query.topic == .sun ? nil : query.dayPart
            var ctx = DayContext(day: day, snapshot: snapshot, now: now, dayPart: part, multiDay: covered.count > 1,
                                 dated: asksADate,
                                 namesDay: query.date != .today || isComingNight(query, now: now, calendar: calendar),
                                 minutesToCome: minutesToCome(query))
            // "Öğlen yağmur var mı?" at four: said to be over. The rest of today is told instead, unless other days were
            // asked too.
            if ctx.isOver {
                let rest = DayContext(day: day, snapshot: snapshot, now: now, dayPart: nil, multiDay: ctx.multiDay, dated: ctx.dated)
                over = overSentence(ctx, goesOn: Self.hourlyTopics.contains(query.topic) && !rest.hours.isEmpty)
                if ctx.multiDay { continue }
                ctx = rest
            }
            // One umbrella for both days; clothes for each, where its hours are known.
            if ctx.multiDay, query.topic == .umbrella || (query.topic == .clothing && covered.contains { day in
                !snapshot.hourly.contains { calendar.isDate($0.time, inSameDayAs: day) }
            }) {
                summarized.append(ctx)
            } else if query.topic == .hail || query.topic == .thunder {
                let result = storm(ctx, hail: query.topic == .hail)
                sentences.append(contentsOf: result.sentences)
                stormFound = stormFound || result.found
                hailFound = hailFound || result.hail
            } else {
                sentences.append(contentsOf: answer(query.topic, ctx))
            }
            // "Yağmur ne zaman yağacak?" and none is coming today: the next rain is told too.
            if query.topic == .rainTiming, query.looksAhead, covered.count == 1, rainLooksAhead(ctx) {
                let next = outlooks.outlook(.rain, snapshot: snapshot, longRange: longRange, now: now, includeToday: false)
                sentences.append(contentsOf: next.sentences)
                rainOutlook = next
            }
        }
        if !summarized.isEmpty { sentences.append(contentsOf: days(query.topic, summarized)) }
        // Said once, however many days were asked. Hail the forecast shows ends with that it is very local. Without any,
        // a thunderstorm found stands in for it: the answer says so first and ends with what that does not tell.
        if query.topic == .hail {
            if stormFound {
                if !hailFound { sentences.insert(WeatherOutlookEngine.hailPreface, at: 0) }
                sentences.append(WeatherOutlookEngine.hailCaveat)
            } else if hailFound {
                sentences.append(WeatherOutlookEngine.hailLocalCaveat)
            }
        }
        if let over { sentences.insert(over, at: 0) }
        if covered.count < requested.count {
            sentences.append("Sonraki günler için tahmin henüz yayımlanmadı.")
        }
        if let rainOutlook {
            return outlookBriefing(WeatherOutlook(sentences: sentences, offersLongRange: rainOutlook.offersLongRange),
                                   query: query, snapshot: snapshot, now: now, theme: theme)
        }
        if snapshot.isStale(at: now) {
            sentences.append("Bu bilgiler güncel olmayabilir.")
        }
        return Briefing(sentences: sentences, restingMood: mood(for: query.topic, theme: theme), theme: theme)
    }

    /// `goesOn`: the answer that follows is about the hours left of today.
    private func overSentence(_ c: DayContext, goesOn: Bool) -> String {
        let part: String
        switch c.dayPart {
        case .morning?: part = "sabah saatleri"
        case .noon?: part = "öğle saatleri"
        case .afternoon?: part = "öğleden sonrası"
        case .evening?: part = "akşam saatleri"
        case .night?: part = "gece saatleri"
        case .hour(let h)?: part = "saat " + Self.clock(h)
        case .span(let from, let to)?:
            part = from == 0 ? "saat " + Self.clock(to) : "saat \(Self.clock(from)) ile \(Self.clock(to)) arası"
        case .nightHour?, nil: part = "" // never over
        }
        if c.multiDay { return "Bugün \(part) geride kaldı." }
        return MatchDayCommentary.capitalized("\(part) geride kaldı") + (goesOn ? ", günün kalanına bakıyorum." : ".")
    }

    /// The topics that look at the coming days when no day is named.
    private static func outlookKind(of topic: WeatherTopic) -> OutlookKind? {
        switch topic {
        case .snow: return .snow
        case .sunny: return .sunny
        case .hail: return .hail
        case .thunder: return .thunder
        default: return nil
        }
    }

    /// The outlook's sentences, the note about old data, and, when the long-range screen has the detail, the
    /// sentence and the button that lead to it.
    private func outlookBriefing(_ outlook: WeatherOutlook, query: ResolvedQuery, snapshot: WeatherSnapshot, now: Date,
                                 theme: WeatherTheme) -> Briefing {
        var sentences = outlook.sentences
        if snapshot.isStale(at: now) { sentences.append("Bu bilgiler güncel olmayabilir.") }
        var action: BriefingAction?
        if outlook.offersLongRange {
            sentences.append(WeatherOutlookEngine.detailSentence)
            action = .openLongRange(query.namedPlace ?? query.province?.place)
        }
        return Briefing(sentences: sentences, restingMood: mood(for: query.topic, theme: theme), theme: theme, action: action)
    }

    /// Questions that need no forecast: a greeting, thanks, or something that is not about the weather.
    /// nil for a weather question. The app asks this first, so no forecast is fetched for these.
    public func smallTalk(for query: ResolvedQuery) -> Briefing? {
        switch query.topic {
        case .greeting:
            return Briefing(sentences: ["Merhaba!", "Hava durumuyla ilgili merak ettiğini sorabilirsin."],
                            restingMood: .happy, theme: .cloudy)
        case .thanks:
            return Briefing(sentences: ["Rica ederim!", "Başka bir şey merak edersen sor."], restingMood: .happy, theme: .cloudy)
        case .unknown:
            return didNotUnderstand()
        default:
            return nil
        }
    }

    public func didNotUnderstand() -> Briefing {
        Briefing(sentences: ["Bunu anlayamadım; ben hava durumuyla ilgili soruları cevaplayabiliyorum.",
                             "Örneğin \"Yarın hava nasıl?\" ya da \"Akşam yağmur var mı?\" diye sorabilirsin."],
                 restingMood: .thinking, theme: .cloudy)
    }

    // MARK: - Context

    struct DayContext {
        let day: Date
        let snapshot: WeatherSnapshot
        let now: Date
        var dayPart: DayPart?
        let multiDay: Bool
        /// The question named a date, so the answer does too ("16 Kasım Pazartesi").
        var dated = false
        /// Another day than today was named, whichever it turned out to be: "Cumartesi gecesi" on that Saturday.
        var namesDay = false
        /// "3 saat içinde", "önümüzdeki 24 saat": the time from now on that `dayPart` stands for.
        var minutesToCome: Int?
        /// "Önümüzdeki 24 saat" is called what it was asked by; "yarım saat içinde" by the clock.
        var hoursToCome: Int? { minutesToCome.flatMap { $0 % 60 == 0 ? $0 / 60 : nil } }
        var calendar: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = snapshot.place.timeZone
            return c
        }
        var isToday: Bool { calendar.isDate(day, inSameDayAs: now) }
        /// The day alone ("Yarın", "Cumartesi"), without the part of it; its night goes on into the next day, so it is
        /// named.
        var dayName: String {
            var whole = self
            whole.dayPart = window.map { $0.lowerBound >= LaterTime.eveningHour && $0.upperBound > 24 } == true || isInSmallHours ? .night : nil
            return whole.label
        }
        /// One clock hour was asked about: the label already says it.
        var asksHour: Bool {
            switch dayPart {
            case .hour?, .nightHour?: return true
            default: return false
            }
        }
        /// The day's summary. Never for an hour after midnight without hourly data: that hour is the next day's.
        var daily: DailyForecast? {
            if let window, window.lowerBound >= 24, hours.isEmpty { return nil }
            return snapshot.daily.first { calendar.isDate($0.date, inSameDayAs: day) }
        }

        var isAfterMidnight: Bool { isToday && DayPart.smallHours.contains(calendar.component(.hour, from: now)) }

        /// After midnight, "bu gece" is the night still going on; otherwise a night runs into the next day. So does the
        /// one named by its day: "Cumartesi gecesi", asked half an hour into that Saturday, has not begun.
        private var isNightGoingOn: Bool { isAfterMidnight && !namesDay }

        /// The asked hours, counted from the day's midnight; those of the next day go on from 24. While a night is going
        /// on, its hours are today's.
        var window: Range<Int>? {
            guard let asked = dayPart?.span else { return nil }
            // Not "akşam 10'dan sonra": that evening is still to come.
            let isOfTheNight = asked.lowerBound == 0 || asked.lowerBound >= 24
                || [.night, .span(23, 26), .span(21, 33)].contains(dayPart)
            guard isNightGoingOn, isOfTheNight, asked.upperBound - 24 > calendar.component(.hour, from: now) else { return asked }
            return max(0, asked.lowerBound - 24)..<(asked.upperBound - 24)
        }

        /// Hours of the night that is going on.
        private var isInSmallHours: Bool {
            guard let window, let asked = dayPart?.span else { return false }
            return asked.lowerBound >= DayPart.night.span.lowerBound && window != asked
        }

        /// Hourly entries for this day/day part; for today only from the current hour on.
        var hours: [HourlyForecast] {
            let calendar = calendar
            let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
            let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) ?? day
            let isToday = isToday, window = window ?? 0..<24
            return snapshot.hourly.filter { h in
                if isToday && h.time < hourStart { return false }
                let hour = calendar.component(.hour, from: h.time)
                if calendar.isDate(h.time, inSameDayAs: day) { return window.contains(hour) }
                return window.upperBound > 24 && window.contains(hour + 24) && calendar.isDate(h.time, inSameDayAs: nextDay)
            }
        }

        /// The hourly data ends before the asked hours do.
        var isCutShort: Bool {
            guard let window, window.upperBound > 24, let last = hours.last else { return false }
            return calendar.isDate(last.time, inSameDayAs: day)
        }

        /// The day after this one, when the asked hours go on into it: from its morning on it has to be named, and past
        /// midnight from its first hour on ("saat 02.00" would be the one to come).
        var nextDay: UmbrellaAdvice.NextDay? {
            let first = isAfterMidnight ? 0 : 6
            guard let window, window.upperBound > 24 + first,
                  let start = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) else { return nil }
            return .init(morning: start.addingTimeInterval(Double(first) * 3600), name: name(ofDay: dayOffset + 1))
        }

        /// The asked part of today is over: no hour of it is left, and the day's values are not that part's.
        var isOver: Bool {
            guard isToday, let window else { return false }
            return window.upperBound <= calendar.component(.hour, from: now)
        }

        /// The asked hours start with the current hour and it is precipitating right now.
        var precipitatingNow: Bool {
            guard isToday, snapshot.current.condition.isPrecipitation, let first = hours.first else { return false }
            return calendar.isDate(first.time, equalTo: now, toGranularity: .hour)
        }

        private var dayOffset: Int { calendar.days(from: now, to: day) }

        /// "Bugün", "Yarın", "Cumartesi": the day so many days from now.
        private func name(ofDay offset: Int) -> String { DayPart.nameOfDay(offset, from: now, calendar: calendar) }

        /// "Yarın", "Cumartesi", "18 Kasım Çarşamba": the day without any part of it.
        var wholeDay: String {
            dated && dayOffset > 1 ? TurkishFormatting.longDate(day, timeZone: calendar.timeZone) : name(ofDay: dayOffset)
        }

        /// "Bu gece", "Yarın gece"
        private func name(ofNight offset: Int) -> String { offset == 0 ? "Bu gece" : name(ofDay: offset) + " gece" }

        /// The day of an hour of the answer: an hour after midnight is the night's before it.
        func dayName(of time: Date) -> String {
            let offset = calendar.days(from: now, to: time)
            guard DayPart.smallHours.contains(calendar.component(.hour, from: time)) else { return name(ofDay: offset) }
            // Half past midnight the next small hours are not this night's.
            if offset > 0, DayPart.smallHours.contains(calendar.component(.hour, from: now)) { return name(ofDay: offset) }
            return offset == 0 ? "Bu gece" : name(ofNight: offset - 1)
        }

        /// "Bugün akşama kadar", "Yarın saat 14.00 sonrasında", "Bu gece saat 22.00 ile 06.00 arasında"
        private func label(of window: Range<Int>, base: String) -> String {
            let from = window.lowerBound, to = window.upperBound, offset = dayOffset
            func clock(_ hour: Int) -> String { WeatherAnswerEngine.clock(hour % 24) }
            if from == 0 {
                let end = to > 24 ? to - 24 : to, name = to > 24 ? name(ofDay: offset + 1) : base
                switch end {
                case DayPart.morning.span.lowerBound: return offset == 0 ? "Sabaha kadar" : name + " sabaha kadar"
                case DayPart.afternoon.span.lowerBound: return name + " öğlene kadar"
                case DayPart.evening.span.lowerBound: return name + " akşama kadar"
                case 24: return name + " gece yarısına kadar"
                default:
                    let day = DayPart.smallHours.contains(end) ? self.name(ofNight: to > 24 ? offset : max(0, offset - 1)) : name
                    return day + " saat " + TurkishGrammar.dative(ofHour: end) + " kadar"
                }
            }
            if from == LaterTime.eveningHour, to == DayPart.night.span.upperBound { return (offset == 0 ? "Bu" : base) + " akşam ve gece" }
            // Hours of the night: those before midnight only when it goes on after it.
            let isNight = from >= LaterTime.eveningHour && to > 24 || window != dayPart?.span
            // Past midnight "bu gece" is the one still going on.
            let tonight = isAfterMidnight && window == dayPart?.span
                ? TurkishFormatting.weekdayNames[calendar.component(.weekday, from: day) - 1] + " gecesi" : "Bu gece"
            let night = isNight ? (offset == 0 ? tonight : base + " gece") : base
            if to > DayPart.night.span.upperBound {
                return (from < 24 ? base : night) + " saat " + clock(from) + " ile " + name(ofDay: offset + 1).lowercasedDay + " saat " + clock(to) + " arasında"
            }
            // "Çarşamba gece yarısından sonra"
            if from == 24 && to == DayPart.night.span.upperBound { return night.replacingOccurrences(of: "gecesi", with: "gece") + " yarısından sonra" }
            if to == 24 { return night + " saat " + clock(from) + " sonrasında" }
            return night + " saat " + clock(from) + " ile " + (to > 24 && !isNight ? "gece " : "") + clock(to) + " arasında"
        }

        /// Before a time of its own: hours that were asked about are not said again.
        func label(at time: Date) -> String {
            if case .span? = dayPart { return dayName(of: time) }
            return label
        }

        /// "Yarın akşam", "Bugün saat 17.00 civarında", "Cumartesi"
        var label: String {
            let offset = dayOffset, base = wholeDay
            let tonight = isAfterMidnight && namesDay
                ? TurkishFormatting.weekdayNames[calendar.component(.weekday, from: day) - 1] + " gecesi" : "Bu gece"
            if offset == 0 {
                // Natural Turkish: "Bu sabah / Bu akşam / Bu gece" rather than "Bugün sabah".
                switch dayPart {
                case .morning?: return "Bu sabah"
                case .evening?: return "Bu akşam"
                case .night?: return tonight
                default: break
                }
            }
            switch dayPart {
            case .morning?: return base + " sabah"
            case .noon?: return base + " öğle saatlerinde"
            case .afternoon?: return base + " öğleden sonra"
            case .evening?: return base + " akşam"
            case .night?: return base + " gece"
            case .hour(let h)?: return base + " saat " + WeatherAnswerEngine.clock(h) + " civarında"
            case .nightHour(let h)?:
                let night = offset != 0 ? base + " gece" : isNightGoingOn && !isInSmallHours ? name(ofDay: 1) : tonight
                return night + " saat " + WeatherAnswerEngine.clock(h) + " civarında"
            case .span?: return hoursToCome.map { "Önümüzdeki \($0) saatte" } ?? label(of: window ?? 0..<24, base: base)
            case nil: return base
            }
        }
        var place: String { TurkishGrammar.locative(snapshot.place.name) }
    }

    // MARK: - Topics

    func answer(_ topic: WeatherTopic, _ c: DayContext) -> [String] {
        switch topic {
        // `.longRange` is answered from the long-range report by the app; here it only falls back to the day.
        // Small talk never gets here: `answer(_:snapshot:now:)` replies to it first.
        case .overview, .travel, .longRange, .greeting, .thanks, .unknown: return overview(c)
        case .feelsLike: return [feelsLike(c) ?? noData(c)]
        case .humidity: return [humidity(c) ?? noData(c)]
        case .sun: return [sun(c) ?? noData(c)]
        case .fog: return [fog(c)]
        case .temperature: return [temperature(c) ?? noData(c)]
        case .rain, .rainTiming: return rain(c, timing: topic == .rainTiming)
        case .snow: return snow(c)
        case .hail, .thunder: return storm(c, hail: topic == .hail).sentences
        case .sunny: return sunny(c)
        case .umbrella: return umbrella(c)
        case .wind: return [wind(c) ?? noData(c)]
        case .uv: return [uv(c) ?? noData(c)]
        case .clothing: return clothing(c)
        case .goingOut: return goingOut(c)
        }
    }

    private func noData(_ c: DayContext) -> String {
        let time = c.dayPart == .noon ? "\(c.dayName) öğle saatleri" : c.hoursToCome.map { "Önümüzdeki \($0) saat" }
            ?? c.label.replacingOccurrences(of: " civarında", with: "")
        let isStretch = ["kadar", "arasında", "sonrasında"].contains { time.hasSuffix($0) }
        return "\(time)\(isStretch ? "" : " için") bu bilgiye ait tahmin verisi yok."
    }

    private func overview(_ c: DayContext) -> [String] {
        var out: [String] = []
        if let t = temperature(c) { out.append(t) }
        out.append(contentsOf: rain(c, timing: false, repeatLabel: out.isEmpty))
        if isWindy(c), let w = wind(c) { out.append(w) }
        if let fog = fogToo(c) { out.append(fog) }
        return out.isEmpty ? [noData(c)] : out
    }

    /// "Bugün hava güneşli mi?": the sky first. For a whole day ahead and for one hour the overview tells it.
    private func sunny(_ c: DayContext) -> [String] {
        let hours = c.hours
        if hours.isEmpty || c.asksHour || (!c.isToday && c.dayPart == nil) { return overview(c) }
        let calendar = c.calendar
        // An early summer sunrise does not make the night a day.
        let byDay = c.dayPart == .night ? [] : hours.filter { outlooks.isDaylight($0.time, snapshot: c.snapshot, calendar: calendar) }
        let told = byDay.isEmpty ? hours : byDay
        // Half of them are most when they come first.
        func isMost(_ count: Int) -> Bool { count * 2 > told.count || (count * 2 == told.count && summary.isLikelyWet(told[0])) }
        let isWet = isMost(told.filter(\.condition.isPrecipitation).count)
        let sky = isWet ? .cloudy : dominantSky(told)
        let words = isMost(told.filter(summary.isLikelyWet).count) ? "çoğunlukla yağışlı"
            : TurkishFormatting.conditionName(sky, isDay: !byDay.isEmpty)
        // Never "güneşli" right before "şu an yağmur var".
        let isBetweenRain = !sky.isPrecipitation && words != "çoğunlukla yağışlı" && (c.precipitatingNow || told.contains(where: summary.isLikelyWet))
        var out = [isBetweenRain ? "\(c.label) yağışlı saatler dışında hava \(words) görünüyor." : "\(c.label) hava \(words) görünüyor."]
        let isSunnyNow = c.isToday && c.snapshot.current.isDay && outlooks.isSunnySky(c.snapshot.current.condition)
        if !outlooks.isSunnySky(sky), let first = byDay.first, !outlooks.isSunnySky(first.condition), !(isSunnyNow && first.time <= c.now),
           let hour = outlooks.clearing(in: byDay, after: c.now, snapshot: c.snapshot, calendar: calendar) {
            out.append("Saat \(TurkishFormatting.clockTime(hour.time, timeZone: calendar.timeZone)) civarında hava açılacak gibi görünüyor.")
        }
        return out + rain(c, timing: false, repeatLabel: false)
    }

    private func temperature(_ c: DayContext) -> String? {
        let hours = c.hours
        if c.asksHour, let h = hours.first {
            let isDay = outlooks.isDaylight(h.time, snapshot: c.snapshot, calendar: c.calendar)
            return "\(c.label) \(c.place) sıcaklık \(TurkishFormatting.temperature(h.temperature)), "
                + "hava \(TurkishFormatting.conditionName(h.condition, isDay: isDay)) olacak."
        }
        if c.dayPart != nil, let lo = hours.map(\.temperature).min(), let hi = hours.map(\.temperature).max() {
            return range(prefix: "\(c.label) \(c.place) sıcaklık", lo, hi)
        }
        if c.isToday, c.dayPart == nil, !c.multiDay {
            let now = "\(c.place) şu an \(TurkishFormatting.temperature(c.snapshot.current.temperature))"
            if let d = c.daily {
                return now + "; gün içinde en düşük \(TurkishFormatting.temperature(d.minTemperature)), en yüksek \(TurkishFormatting.temperature(d.maxTemperature))."
            }
            return now + "."
        }
        if let d = c.daily {
            let sky = unconfirmedPrecipitation(c) == nil ? d.condition : dominantSky(hours)
            return "\(c.label) \(c.place) hava \(TurkishFormatting.conditionName(sky)); " +
                "sıcaklık \(TurkishFormatting.temperature(d.minTemperature).replacingOccurrences(of: " derece", with: "")) ile \(TurkishFormatting.temperature(d.maxTemperature)) arasında olacak."
        }
        if let lo = hours.map(\.temperature).min(), let hi = hours.map(\.temperature).max() {
            return range(prefix: "\(c.label) \(c.place) sıcaklık", lo, hi)
        }
        return nil
    }

    /// The day's summary says precipitation but neither the hours nor the probability back it up
    /// (a short, weak shower). Said as such, never "çisentili" followed by "yağış beklenmiyor".
    private func unconfirmedPrecipitation(_ c: DayContext) -> WeatherCondition? {
        guard let d = c.daily, d.condition.isPrecipitation, !c.precipitatingNow else { return nil }
        if c.hours.isEmpty {
            guard let prob = d.precipitationProbability, prob < thresholds.possiblePrecipitationProbability else { return nil }
        } else if summary.precipitationOutlook(in: c.hours) != nil {
            return nil
        }
        return d.condition
    }

    /// The most frequent dry condition of the hours; cloudy when there is none.
    private func dominantSky(_ hours: [HourlyForecast]) -> WeatherCondition {
        let dry = hours.map(\.condition).filter { !$0.isPrecipitation }
        let counts = Dictionary(grouping: dry) { $0 }.mapValues(\.count)
        return counts.max { ($0.value, $0.key.rawValue) < ($1.value, $1.key.rawValue) }?.key ?? .cloudy
    }

    /// What the day's summary names falls, or fell, at an hour that was not asked about: no word on the asked ones.
    private func fallsAtAnotherTime(_ c: DayContext) -> Bool {
        let hours = c.hours
        return !hours.isEmpty && !hours.contains { $0.condition.isPrecipitation }
            && c.snapshot.hourly.contains { c.calendar.isDate($0.time, inSameDayAs: c.day) && $0.condition.isPrecipitation }
    }

    private func noPrecipitation(_ c: DayContext, repeatLabel: Bool) -> String {
        let text: String
        switch fallsAtAnotherTime(c) ? nil : unconfirmedPrecipitation(c) {
        case .drizzle?: text = "yer yer hafif çisenti olabilir ama belirgin bir yağış beklenmiyor."
        case .some: text = "yağış ihtimali düşük; belirgin bir yağış beklenmiyor."
        case nil: text = "yağış beklenmiyor."
        }
        if repeatLabel { return "\(c.label) \(text)" }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private func range(prefix: String, _ lo: Double, _ hi: Double) -> String {
        if Int(lo.rounded()) == Int(hi.rounded()) { return "\(prefix) \(TurkishFormatting.temperature(hi)) civarında olacak." }
        return "\(prefix) \(TurkishFormatting.temperature(lo).replacingOccurrences(of: " derece", with: "")) ile \(TurkishFormatting.temperature(hi)) arasında olacak."
    }

    /// `repeatLabel: false` is used after a sentence that already named the day (avoids "Yarın … Yarın …").
    private func rain(_ c: DayContext, timing: Bool, repeatLabel: Bool = true) -> [String] {
        let hours = c.hours
        let tz = c.snapshot.place.timeZone
        if !hours.isEmpty {
            guard let p = summary.precipitationOutlook(in: hours) else {
                if c.precipitatingNow {
                    // Only the asked hours are known to be dry: "bu sabah" says nothing about the afternoon.
                    if c.asksHour { return ["Şu an yağış var."] }
                    let when = c.dayPart == nil ? "sonraki saatlerde" : c.label.prefix(1).lowercased() + c.label.dropFirst()
                    return ["Şu an yağış var ama \(when) başka yağış beklenmiyor."]
                }
                return [noPrecipitation(c, repeatLabel: repeatLabel)] + (c.isCutShort ? ["Gece yarısından sonrası için saatlik tahmin henüz yok."] : [])
            }
            let noun = p.kind == .snow ? "kar"
                : (p.kind == .thunderstorm ? "gök gürültülü sağanak" : (p.kind == .hail ? "dolu" : "yağmur"))
            let start = TurkishFormatting.clockTime(p.start, timeZone: tz)
            // The rain after the first one: "ne zaman yağacak?" is not answered by the first alone.
            let later = p.isLikely && !c.asksHour ? laterRain(c, after: p) : []
            // Precipitating now while the forecast's period starts later: don't announce a "start".
            if c.precipitatingNow, let first = hours.first,
               let relation = summary.laterPrecipitationRelation(current: c.snapshot.current, outlook: p,
                                                                 hours: c.snapshot.hourly, hourStart: first.time),
               let nowNoun = CharacterPersonalityEngine.precipitationNoun(c.snapshot.current.condition) {
                let change = PrecipitationWords.change(from: c.snapshot.current.condition, to: p, underWay: false)
                guard p.isLikely else {
                    let prob = p.maxProbability.map { " yüzde \($0) civarında" } ?? ""
                    let also = change == .same ? " da" : ""
                    return ["Şu an \(nowNoun) var. Saat \(start) sonrasında\(also) \(PrecipitationWords.noun(p.kind)) ihtimali\(prob)."]
                }
                switch (relation, change) {
                case (.resumes, .same):
                    return ["Şu an \(nowNoun) var; ara verip saat \(start) civarında yeniden başlaması bekleniyor."] + later
                case (.resumes, _):
                    return ["Şu an \(nowNoun) var, ara verebilir; saat \(start) civarında \(PrecipitationWords.noun(p.kind)) bekleniyor."] + later
                case (_, .other):
                    return ["Şu an \(nowNoun) var; saat \(start) civarında \(PrecipitationWords.turning(into: p.kind)) bekleniyor."] + later
                case (.intensifies, _):
                    return ["Şu an \(nowNoun) var; saat \(start) civarında kuvvetlenmesi bekleniyor."] + later
                case (.continues, .milder):
                    return ["Şu an \(nowNoun) var; yağışın sonraki saatlerde de sürmesi bekleniyor."] + later
                case (.continues, .same):
                    return ["Şu an \(nowNoun) var ve sonraki saatlerde de sürmesi bekleniyor."] + later
                }
            }
            // The wet period includes the current hour and it is falling: say so, no "start" time.
            let fallingNow = c.precipitatingNow && (hours.first.map { p.start <= $0.time } ?? false)
                ? CharacterPersonalityEngine.precipitationNoun(c.snapshot.current.condition) : nil
            let change = PrecipitationWords.change(from: c.snapshot.current.condition, to: p, underWay: true)
            if !p.isLikely {
                if let fallingNow, change == .other {
                    return [PrecipitationWords.alsoPossible("Şu an \(fallingNow) var", p)]
                }
                if let fallingNow {
                    let prob = p.maxProbability.map { ", yağış ihtimali yüzde \($0) civarında" } ?? ""
                    return ["Şu an \(fallingNow) var; sürüp sürmeyeceği kesin değil\(prob)."]
                }
                let prob = p.maxProbability.map { "yüzde \($0) civarında" } ?? "düşük"
                return ["\(c.label) yağış ihtimali \(prob); kesin değil. En olası zaman saat \(start) civarı."]
            }
            // The rain does not stop where the asked hours do.
            let end = summary.endOfLikelyRain(p, hourly: c.snapshot.hourly)
            var s: String
            if let fallingNow {
                let hoursLeft = max(1, Int((end.timeIntervalSince(c.now) / 3600).rounded()))
                s = PrecipitationWords.goingOn("Şu an \(fallingNow) var", change, p.kind,
                                               lasting: hoursLeft >= 2 ? "yaklaşık \(hoursLeft) saat daha sürebilir" : nil)
                    .joined(separator: " ")
                if timing, hoursLeft < 2 { s += " Yağışın saat \(TurkishFormatting.clockTime(end, timeZone: tz)) civarında dinmesi bekleniyor." }
            } else {
                var isSpan = false
                if case .span? = c.dayPart { isSpan = true }
                let showStart = (timing || c.dayPart == nil || isSpan) && !c.asksHour
                // "Akşam yağmur kaçta başlar?" and it has been raining since five by then.
                let begin = showStart && c.dayPart != nil ? beginning(of: p, c) : p.start
                if begin <= c.now, change == .same, let nowNoun = CharacterPersonalityEngine.precipitationNoun(c.snapshot.current.condition) {
                    // Asked about seven o'clock while it rains until eight.
                    return ["Şu an \(nowNoun) var ve saat \(TurkishFormatting.clockTime(end, timeZone: tz)) civarına kadar sürebilir."] + later
                }
                let start = TurkishFormatting.clockTime(begin, timeZone: tz)
                let day = isSpan || begin < p.start ? c.dayName(of: begin) : c.label
                switch (repeatLabel, showStart) {
                case (true, true): s = "\(day) saat \(start) civarında \(noun) bekleniyor."
                case (true, false): s = "\(c.label) \(noun) bekleniyor."
                // "Yarın öğlene kadar sıcaklık …": it may still be today's.
                case (false, true) where c.nextDay != nil: s = "\(day) saat \(start) civarında \(noun) bekleniyor."
                case (false, true): s = "Saat \(start) civarında \(noun) bekleniyor."
                case (false, false): s = "O saatlerde \(noun) bekleniyor."
                }
                let duration = Int((end.timeIntervalSince(begin) / 3600).rounded())
                if duration >= 2 && !c.asksHour { s.removeLast(); s += ", yaklaşık \(duration) saat sürebilir." }
            }
            var out = [s]
            switch p.intensity {
            case .heavy: out.append("Yer yer kuvvetli olabilir.")
            case let intensity where fallingNow != nil
                && PrecipitationWords.contradicts(intensity, now: c.snapshot.current.condition): break
            case .moderate: out.append("Orta şiddette bir yağış görünüyor.")
            case .light: out.append("Hafif bir yağış görünüyor.")
            case .unknown: break
            }
            out += later
            if c.isToday, c.dayPart == nil, !c.multiDay, p.kind != .snow,
               let total = WeatherSummaryEngine.totalSentence(summary.wetTotalMm(hours)) {
                out.append(total)
            }
            return out
        }
        if let d = c.daily, let prob = d.precipitationProbability {
            if prob < thresholds.possiblePrecipitationProbability { return [noPrecipitation(c, repeatLabel: repeatLabel)] }
            return ["\(c.label) yağış ihtimali yüzde \(prob). Saatlik ayrıntı henüz yok."]
        }
        return [noData(c)]
    }

    /// When the first likely period of the asked hours really began: the hours before them may be as wet. The current
    /// hour counts only while it is raining.
    private func beginning(of p: PrecipitationOutlook, _ c: DayContext) -> Date {
        guard let first = c.hours.first, p.start == first.time else { return p.start }
        var start = p.start
        let day = c.calendar.startOfDay(for: start)
        let earliest = c.snapshot.current.condition.isPrecipitation ? c.now.addingTimeInterval(-3600) : c.now
        while let before = c.snapshot.hourly.last(where: { $0.time < start && $0.time >= start.addingTimeInterval(-3600) }),
              before.time >= day, before.time > earliest, summary.isLikelyWet(before) { start = before.time }
        return start
    }

    /// "Saat 17.00 ile 20.00 arasında yine yağmur bekleniyor.": the likely rain of the asked hours after the first one.
    private func laterRain(_ c: DayContext, after first: PrecipitationOutlook) -> [String] {
        let hours = c.hours, tz = c.snapshot.place.timeZone
        var periods: [PrecipitationOutlook] = [], end = summary.endOfLikelyRain(first, hourly: c.snapshot.hourly)
        while let next = summary.precipitationOutlook(in: hours.filter({ $0.time >= end })), next.isLikely {
            periods.append(next)
            end = summary.endOfLikelyRain(next, hourly: c.snapshot.hourly)
        }
        guard let last = periods.last else { return [] }
        if periods.count > 2 {
            // What is no ordinary rain is named.
            var kinds: [PrecipitationKind] = []
            for kind in periods.map(\.kind) where kind != .rain && kind != first.kind && !kinds.contains(kind) { kinds.append(kind) }
            let named = kinds.map(PrecipitationWords.noun).joined(separator: " ve ")
            return ["Sonrasında da aralıklı yağış bekleniyor\(named.isEmpty ? "" : "; \(named) da olabilir")."]
        }
        func clock(_ date: Date) -> String { TurkishFormatting.clockTime(date, timeZone: tz) }
        func isInSmallHours(_ date: Date) -> Bool { DayPart.smallHours.contains(c.calendar.component(.hour, from: date)) }
        func times(_ p: PrecipitationOutlook, after before: PrecipitationOutlook) -> String {
            let isNight = isInSmallHours(p.start), day = c.dayName(of: p.start)
            // "Bu gece saat 02.00 civarında …" and what comes the day after it. "Gece saat 02.00" did not say which day.
            let isUnnamed = !c.isAfterMidnight && before.start != first.start && isInSmallHours(before.start)
            let isNextDay = c.window != nil && !isNight && (isUnnamed || day != c.dayName(of: before.start))
            let isNextNight = isNight && !c.calendar.isDate(p.start, inSameDayAs: hours[0].time)
            // Past midnight "gece saat 02.00" could be the night still going on.
            let isNamed = isNextDay || (isNextNight && c.isAfterMidnight)
            let when = (isNamed ? day.lowercasedDay + " saat " : isNextNight ? "gece saat " : "saat ") + clock(p.start)
            // It may go on after the asked hours.
            let end = summary.endOfLikelyRain(p, hourly: c.snapshot.hourly)
            return end.timeIntervalSince(p.start) > 3600 ? when + " ile \(clock(end)) arasında" : when + " civarında"
        }
        if periods.count == 2, periods[0].kind == last.kind {
            return [MatchDayCommentary.capitalized("\(times(periods[0], after: first)) ve \(times(last, after: periods[0])) \(last.kind == first.kind ? "yine " : "")\(PrecipitationWords.noun(last.kind)) bekleniyor.")]
        }
        var before = first
        return periods.map { p in
            defer { before = p }
            return MatchDayCommentary.capitalized("\(times(p, after: before)) \(p.kind == before.kind ? "yine " : "")\(PrecipitationWords.noun(p.kind)) bekleniyor.")
        }
    }

    /// A snow question about a named day: the snow when it is coming, otherwise that none is and what falls instead.
    private func snow(_ c: DayContext) -> [String] {
        let hours = c.hours
        let current = c.snapshot.current
        if !hours.isEmpty {
            let wet = summary.precipitationOutlook(in: hours)
            // Falling now although the wet period of the hours is something else (the forecast missed it).
            if c.precipitatingNow, current.condition == .snow, wet?.kind != .snow { return ["Şu an kar yağıyor."] }
            // Looked for hour by hour: the first wet period may start as rain and turn to snow, or be followed by it.
            if let first = outlooks.firstSnowHour(in: hours) {
                if let wet, wet.kind == .snow, wet.start == first.time { return rain(c, timing: true) }
                var out: [String] = []
                if c.precipitatingNow, current.condition != .snow,
                   let noun = CharacterPersonalityEngine.precipitationNoun(current.condition) {
                    out.append("Şu an \(noun) var.")
                }
                out.append(outlooks.snowSentence(first, day: c.label(at: first.time), timeZone: c.snapshot.place.timeZone, timed: !c.asksHour))
                return out
            }
            // The day's own forecast says snow, the hours do not: do not say "none" over a doubtful forecast. Not for
            // today, whose figures also cover the hours that have passed.
            if !c.isToday, c.dayPart == nil, let day = c.daily, day.condition == .snow,
               (day.precipitationProbability ?? 100) >= thresholds.possiblePrecipitationProbability {
                let chance = day.precipitationProbability.map { " Yağış ihtimali yüzde \($0)." } ?? ""
                return ["\(c.label) kar ihtimali var.\(chance)"]
            }
            var out = ["\(c.label) kar beklenmiyor."]
            if c.precipitatingNow, let noun = CharacterPersonalityEngine.precipitationNoun(current.condition) {
                out.append("Şu an \(noun) var, kar değil.")
            } else if wet != nil {
                out.append(contentsOf: rain(c, timing: false, repeatLabel: false))
            }
            return out
        }
        guard let day = c.daily else { return [noData(c)] }
        let probability = day.precipitationProbability.map { " Yağış ihtimali yüzde \($0)." } ?? ""
        switch day.condition {
        case .snow: return ["\(c.label) kar bekleniyor.\(probability)"]
        case .sleet: return ["\(c.label) karla karışık yağmur bekleniyor.\(probability)"]
        default:
            if let noun = CharacterPersonalityEngine.precipitationNoun(day.condition) {
                return ["\(c.label) kar beklenmiyor; \(noun) ihtimali var.\(probability)"]
            }
            return ["\(c.label) kar beklenmiyor."]
        }
    }

    /// A hail or thunder question about a named day. Hail: the hail of the forecast when there is some, else the
    /// thunderstorms it comes with (the answer says so: `compose` adds that once for all the days asked), else that
    /// none is seen. Thunder: the thunderstorms only.
    /// - found: a thunderstorm is expected that day. hail: the forecast shows hail that day.
    private func storm(_ c: DayContext, hail asksHail: Bool) -> (sentences: [String], found: Bool, hail: Bool) {
        let none = asksHail ? "\(c.label) dolu ve gök gürültülü sağanak görünmüyor." : "\(c.label) gök gürültülü sağanak görünmüyor."
        let notThis = asksHail ? "dolu değil" : "gök gürültülü sağanak değil"
        let hours = c.hours
        let current = c.snapshot.current
        let possible = thresholds.possiblePrecipitationProbability
        if !hours.isEmpty {
            if asksHail {
                if c.precipitatingNow, current.condition == .hail { return (["Şu an dolu yağıyor."], false, true) }
                if let first = outlooks.firstHailHour(in: hours) {
                    let sentence = outlooks.hailSentence(first, day: c.label(at: first.time), timeZone: c.snapshot.place.timeZone, timed: !c.asksHour)
                    return ([sentence], false, true)
                }
                // The day's own forecast says hail, the hours do not: do not say "none" over a doubtful forecast. Not for
                // today, whose figures also cover the hours that have passed.
                if !c.isToday, c.dayPart == nil, let day = c.daily, day.condition == .hail,
                   (day.precipitationProbability ?? 100) >= possible {
                    let chance = day.precipitationProbability.map { " Yağış ihtimali yüzde \($0)." } ?? ""
                    return (["\(c.label) dolu ihtimali var.\(chance)"], false, true)
                }
            }
            if c.precipitatingNow, current.condition == .thunderstorm {
                return (["Şu an gök gürültülü sağanak var."], true, false)
            }
            if let first = outlooks.firstStormHour(in: hours) {
                let sentence = outlooks.stormSentence(first, day: c.label(at: first.time), timeZone: c.snapshot.place.timeZone, timed: !c.asksHour)
                return ([sentence], true, false)
            }
            if !c.isToday, c.dayPart == nil, let day = c.daily, day.condition == .thunderstorm,
               (day.precipitationProbability ?? 100) >= possible {
                let chance = day.precipitationProbability.map { " Yağış ihtimali yüzde \($0)." } ?? ""
                return (["\(c.label) gök gürültülü sağanak ihtimali var.\(chance)"], true, false)
            }
            var out = [none]
            if c.precipitatingNow, let noun = CharacterPersonalityEngine.precipitationNoun(current.condition) {
                out.append("Şu an \(noun) var, \(notThis).")
            } else if summary.precipitationOutlook(in: hours) != nil {
                out.append(contentsOf: rain(c, timing: false, repeatLabel: false))
            }
            return (out, false, false)
        }
        guard let day = c.daily else { return ([noData(c)], false, false) }
        let probability = day.precipitationProbability.map { " Yağış ihtimali yüzde \($0)." } ?? ""
        let confirmed = (day.precipitationProbability ?? 100) >= possible
        if asksHail, day.condition == .hail, confirmed { return (["\(c.label) dolu ihtimali var.\(probability)"], false, true) }
        if day.condition == .thunderstorm, confirmed {
            return (["\(c.label) gök gürültülü sağanak ihtimali var.\(probability)"], true, false)
        }
        // A doubtful thunderstorm (or hail) day is "none"; it must not be named again as a chance.
        let doubtful = day.condition == .thunderstorm || (asksHail && day.condition == .hail)
        if !doubtful, let noun = CharacterPersonalityEngine.precipitationNoun(day.condition) {
            return ([none, "\(c.label) \(noun) ihtimali var.\(probability)"], false, false)
        }
        return ([none], false, false)
    }

    private func umbrella(_ c: DayContext) -> [String] {
        let rainInfo = rain(c, timing: true)
        // Same source as `rain`: hourly data decides when present. Today's daily probability also covers
        // hours already past, so using it here would contradict "yağış beklenmiyor".
        guard !c.hours.isEmpty else {
            guard let prob = c.daily?.precipitationProbability else { return [noData(c)] }
            return [prob >= thresholds.possiblePrecipitationProbability
                    ? "Yanına bir şemsiye almanda fayda var." : "Şemsiyeye gerek yok gibi görünüyor."] + rainInfo
        }
        // A part of the day says nothing about what comes after it.
        let periodEnd = c.dayPart == nil ? c.calendar.dateInterval(of: .day, for: c.day)?.end ?? .distantFuture
            : .distantFuture
        let advice = UmbrellaAdvisor(thresholds: thresholds).advice(
            hours: c.hours, current: c.precipitatingNow ? c.snapshot.current.condition : nil, periodEnd: periodEnd)
        guard advice.isNeeded else { return ["Şemsiyeye gerek yok gibi görünüyor."] + rainInfo }
        let words = advice.sentences(timeZone: c.snapshot.place.timeZone, day: c.isToday ? nil : c.dayName,
                                     period: c.dayPart == nil ? nil : c.label, nextDay: c.nextDay)
        // While it is falling, the first sentence already is the answer.
        if advice.fallingNow { return words }
        return [advice.isLikely ? "Evet, şemsiye almanı öneririm." : "Belki lazım olur."] + words
    }

    /// The highest value of the asked hours. The day's own maximum belongs to them only when a whole day ahead is asked
    /// about; otherwise it stands in when no hour has a value.
    private func peak(_ c: DayContext, daily: Double?, _ hourly: (HourlyForecast) -> Double?) -> Double? {
        let ofHours = c.hours.compactMap(hourly).max()
        let wholeDay = !c.isToday && c.dayPart == nil
        if let ofHours, !wholeDay { return ofHours }
        return [ofHours, daily].compactMap { $0 }.max()
    }

    /// The label of a `peak`: today's maximum may be over already, then the value is only that of the hours left.
    private func peakLabel(_ c: DayContext, _ value: Double, daily: Double?) -> String {
        guard c.isToday, c.dayPart == nil, let daily, value.rounded() < daily.rounded() else { return c.label }
        return "Bugünün kalanında"
    }

    private func maxWind(_ c: DayContext) -> Double? { peak(c, daily: c.daily?.maxWindKmh) { $0.windSpeedKmh } }

    private func maxGust(_ c: DayContext) -> Double? { c.hours.compactMap(\.windGustKmh).max() }

    private func isWindy(_ c: DayContext) -> Bool {
        (maxWind(c) ?? 0) >= thresholds.strongWindKmh || (maxGust(c) ?? 0) >= thresholds.strongGustKmh
    }

    private func wind(_ c: DayContext) -> String? {
        guard let speed = maxWind(c) else { return nil }
        let gust = maxGust(c)
        var s = "\(peakLabel(c, speed, daily: c.daily?.maxWindKmh)) rüzgâr saatte \(Int(speed.rounded())) kilometreye kadar çıkabilir"
        if let gust, gust > speed + 5 { s += ", ani esintiler \(Int(gust.rounded())) kilometreyi bulabilir" }
        return s + (isWindy(c) ? ". Açık alanlarda dikkatli ol." : ".")
    }

    private func uv(_ c: DayContext) -> String? {
        guard let uv = peak(c, daily: c.daily?.uvIndexMax, { $0.uvIndex }) else { return nil }
        let label = peakLabel(c, uv, daily: c.daily?.uvIndexMax)
        let level = Int(uv.rounded())
        if uv >= thresholds.highUVIndex { return "\(label) UV indeksi \(level) seviyesine çıkıyor; güneş kremi kullanmanı öneririm." }
        if uv >= 3 { return "\(label) UV indeksi \(level), orta seviyede. Uzun süre güneşte kalacaksan güneş kremi iyi olur." }
        return "\(label) UV indeksi \(level), düşük seviyede."
    }

    /// "Hava kaç gibi hissettirecek?": now, or the range of the felt temperature over the asked hours.
    private func feelsLike(_ c: DayContext) -> String? {
        if c.isToday, c.dayPart == nil, !c.multiDay {
            let current = c.snapshot.current
            let actual = TurkishFormatting.temperature(current.temperature)
            if abs(current.feelsLike - current.temperature) < 1 {
                return "\(c.place) şu an hava \(actual); hissedilen sıcaklık da buna yakın."
            }
            return "\(c.place) şu an hava \(actual) ama \(TurkishFormatting.temperature(current.feelsLike)) gibi hissediliyor."
        }
        let felt = c.hours.compactMap(\.feelsLike)
        guard let lo = felt.min(), let hi = felt.max() else { return nil }
        return range(prefix: "\(c.label) \(c.place) hissedilen sıcaklık", lo, hi)
    }

    /// Humidity is only known for now; a day or hour later is said not to be known.
    private func humidity(_ c: DayContext) -> String? {
        guard c.isToday, c.dayPart == nil || c.minutesToCome != nil, !c.multiDay, c.snapshot.current.humidity > 0 else { return nil }
        let value = c.snapshot.current.humidity
        var text = "\(c.place) şu an nem yüzde \(value)."
        if value >= 80 { text += " Hava bunaltıcı hissettirebilir." } else if value <= 30 { text += " Hava oldukça kuru." }
        return text
    }

    /// Sunrise and sunset of the day, from the daily forecast.
    private func sun(_ c: DayContext) -> String? {
        guard let day = c.daily else { return nil }
        let tz = c.snapshot.place.timeZone
        let prefix = "\(c.label) \(c.place)"
        switch (day.sunrise, day.sunset) {
        case let (rise?, set?):
            return "\(prefix) gün doğumu saat \(TurkishFormatting.clockTime(rise, timeZone: tz)), gün batımı saat \(TurkishFormatting.clockTime(set, timeZone: tz))."
        case let (rise?, nil):
            return "\(prefix) gün doğumu saat \(TurkishFormatting.clockTime(rise, timeZone: tz))."
        case let (nil, set?):
            return "\(prefix) gün batımı saat \(TurkishFormatting.clockTime(set, timeZone: tz))."
        case (nil, nil):
            return nil
        }
    }

    /// Fog among the asked hours belongs to the weather in general; for one hour the sky already says it.
    private func fogToo(_ c: DayContext) -> String? {
        guard !c.asksHour, c.hours.contains(where: { $0.condition == .fog }) else { return nil }
        return fog(c, repeatLabel: false)
    }

    private func fog(_ c: DayContext, repeatLabel: Bool = true) -> String {
        let tz = c.snapshot.place.timeZone
        let foggy = c.hours.filter { $0.condition == .fog }
        if !foggy.isEmpty, c.asksHour { return "\(c.label) sis bekleniyor." }
        if let first = foggy.first, let last = foggy.last {
            let start = TurkishFormatting.clockTime(first.time, timeZone: tz)
            let end = TurkishFormatting.clockTime(last.time.addingTimeInterval(3600), timeZone: tz)
            let when = repeatLabel ? "\(c.label(at: first.time)) saat" : "Saat"
            return first.time == last.time ? "\(when) \(start) civarında sis bekleniyor."
                : "\(when) \(start) ile \(end) arasında sis bekleniyor."
        }
        if !c.hours.isEmpty { return "\(c.label) sis beklenmiyor." }
        return c.daily?.condition == .fog ? "\(c.label) sisli bir hava bekleniyor." : noData(c)
    }

    private func clothing(_ c: DayContext) -> [String] {
        // "Akşam ne giysem?" is about the evening, not about the warmth of midday.
        let asked = c.dayPart == nil || c.hours.isEmpty ? nil : ClothingRecommendationEngine.Asked(
            hours: c.hours, label: c.label, clothesLabel: c.hoursToCome.map { "Önümüzdeki \($0) saat için" }, isNow: c.precipitatingNow,
            nextDay: c.nextDay)
        guard let rec = ClothingRecommendationEngine(thresholds: thresholds).recommend(for: c.snapshot, day: c.day, now: c.now, asked: asked,
                                                                                             dayName: c.wholeDay) else {
            return [noData(c)]
        }
        return rec.sentences
    }

    private func goingOut(_ c: DayContext) -> [String] {
        var out: [String] = []
        if let t = temperature(c) { out.append(t) }
        out.append(contentsOf: rain(c, timing: false, repeatLabel: out.isEmpty))
        if isWindy(c), let w = wind(c) { out.append(w) }
        if let fog = fogToo(c) { out.append(fog) }
        return out
    }

    private func mood(for topic: WeatherTopic, theme: WeatherTheme) -> CharacterMood {
        switch theme {
        case .stormy: return .warning
        case .sunny: return .happy
        default: return .idle
        }
    }
}
