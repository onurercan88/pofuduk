import Foundation

/// What a "when will it ..." question asks about.
public enum OutlookKind: Equatable, Sendable {
    case snow, sunny, rain
    /// Thunderstorms; and hail, which is looked for first and, where the forecast shows none, taken from the
    /// thunderstorms it comes with.
    case thunder, hail
}

/// One coming day of the long-range report, reduced to what such a question needs.
public struct OutlookDay: Equatable, Sendable {
    /// Start of the day in the place's time zone.
    public var date: Date
    public var isPartial: Bool
    /// Share (%) of the scenarios with rain that day.
    public var rainChance: Int?
    /// Share (%) of the scenarios with snow that day; nil when the source had no snow information.
    public var snowChance: Int?

    public init(date: Date, isPartial: Bool = false, rainChance: Int? = nil, snowChance: Int? = nil) {
        self.date = date
        self.isPartial = isPartial
        self.rainChance = rainChance
        self.snowChance = snowChance
    }
}

extension LongRangeAnalysis {
    /// The days of this report, for "Kar ne zaman yağacak?" and its kind.
    public var outlookDays: [OutlookDay] {
        days.map { OutlookDay(date: $0.date, isPartial: $0.isPartial, rainChance: $0.rainChance, snowChance: $0.snowChance) }
    }
}

public struct WeatherOutlook: Equatable, Sendable {
    public var sentences: [String]
    /// The long-range report has days, so its screen can show the detail behind these sentences.
    public var offersLongRange: Bool
}

/// "Kar ne zaman yağacak?", "Ne zaman güneşli günler olacak?", "Ne zaman yağmur yağacak?": looks at the coming days,
/// first in the regular forecast (days right after today, with the sky of each), then in the long-range report
/// (likelihoods only). Every claim is backed by a number or a condition of those; what the data does not hold is said
/// not to be known, never guessed.
public struct WeatherOutlookEngine: Sendable {
    /// Said when the long-range screen can show the detail: the answer's button opens it.
    public static let detailSentence = "Ayrıntıyı \"Önümüzdeki Günlerde Hava Nasıl?\" ekranında görebilirsin."
    /// Said first when the forecast shows no hail but a thunderstorm was found: what follows is the thunderstorms.
    public static let hailPreface = "Tahminde dolu görünmüyor; dolu genelde gök gürültülü sağanakla geldiği için ona bakıyorum."
    /// Said last in such an answer: that a thunderstorm comes does not say where or when the hail falls.
    public static let hailCaveat = "Dolunun ne zaman ve nerede düşeceğini önceden söyleyemem."
    /// Said last when the forecast itself shows hail.
    public static let hailLocalCaveat = "Dolu çok yerel olur; tam yerini önceden söyleyemem."
    /// From this share (%) of the long-range scenarios a day counts as snowy.
    static let snowyChance = 30
    /// Up to this share (%) of scenarios with rain a long-range day counts as dry.
    static let dryChance = 20
    /// From this share (%) of scenarios with rain a long-range day counts as rainy.
    static let rainyChance = 40

    public var thresholds: WeatherThresholds

    public init(thresholds: WeatherThresholds = .default) {
        self.thresholds = thresholds
    }

    /// - Parameters:
    ///   - longRange: the long-range days of the place; nil when there are none (outside its coverage, or it failed).
    ///   - includeToday: also say how it is now and today (the rain answer already did).
    public func outlook(_ kind: OutlookKind, snapshot: WeatherSnapshot, longRange: [OutlookDay]?, now: Date,
                        includeToday: Bool = true) -> WeatherOutlook {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = snapshot.place.timeZone
        let zone = snapshot.place.timeZone
        let today = calendar.startOfDay(for: now)
        func offset(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        }

        // The regular forecast first; the long-range report only for the days after its last day.
        let ahead = snapshot.daily.filter { offset($0.date) > 0 }
        let lastDailyOffset = ahead.last.map { offset($0.date) } ?? 0
        let far = (longRange ?? []).filter { !$0.isPartial && offset($0.date) > lastDailyOffset }
        let window = max(lastDailyOffset, far.last.map { offset($0.date) } ?? 0)
        let hasLongRange = !(longRange ?? []).isEmpty

        // Days of the report that the regular forecast covers too: looked at for snow the forecast does not show.
        let nearby = (longRange ?? []).filter { !$0.isPartial && offset($0.date) > 0 && offset($0.date) <= lastDailyOffset }

        var sentences: [String] = []
        // A hail answer looks for hail first. Only where the forecast shows none does it look at the thunderstorms hail
        // comes with, and then says so and ends with what that does not tell.
        let isHail = kind == .hail
        if includeToday {
            let (lead, answered) = todaySentences(kind, snapshot: snapshot, calendar: calendar, now: now)
            sentences += lead
            if answered {
                if isHail { sentences.append(Self.hailLocalCaveat) }
                return WeatherOutlook(sentences: sentences, offersLongRange: hasLongRange)
            }
        }

        func when(_ date: Date) -> String {
            switch offset(date) {
            case ...1 where !DayPart.namesTomorrow(at: now, calendar: calendar): return "yarın"
            case ...6: return "\(TurkishFormatting.weekday(date, timeZone: zone)) günü"
            default: return "\(TurkishFormatting.dayMonth(date, timeZone: zone)) \(TurkishFormatting.weekday(date, timeZone: zone))"
            }
        }
        func sentenceStart(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
        func chance(_ percent: Int?) -> String { percent.map { "; yağış ihtimali yüzde \($0)" } ?? "" }
        let beyond = "Daha uzak günler için şu an tahminim yok."
        let nothingAhead = "Sonraki günler için şu an tahminim yok."
        let uncertain = "O kadar uzak günler daha belirsiz."
        // A day counts by its own forecast or by one of its hours: a rainy day may have a thunderstorm or hail in it.
        func hours(of day: DailyForecast) -> [HourlyForecast] {
            snapshot.hourly.filter { calendar.isDate($0.time, inSameDayAs: day.date) }
        }
        func stormHour(on day: DailyForecast) -> HourlyForecast? { firstStormHour(in: hours(of: day)) }
        func hailHour(on day: DailyForecast) -> HourlyForecast? { firstHailHour(in: hours(of: day)) }

        switch kind {
        case .snow:
            if let day = ahead.first(where: { isSnow($0) }) {
                sentences.append("İlk kar ihtimali \(when(day.date)) görünüyor\(chance(day.precipitationProbability)).")
            } else if let day = ahead.first(where: { isSleet($0) }) {
                sentences.append("Karla karışık yağmur ihtimali \(when(day.date)) görünüyor\(chance(day.precipitationProbability)).")
            } else if let day = (nearby + far).first(where: { ($0.snowChance ?? 0) >= Self.snowyChance }),
                      let percent = day.snowChance {
                if offset(day.date) <= lastDailyOffset {
                    sentences.append("Uzun vadeli tahminde \(when(day.date)) için yüzde \(percent) kar ihtimali var; "
                                     + "günlük tahmin henüz kar göstermiyor.")
                } else {
                    sentences.append("Uzun vadeli tahminde ilk kar ihtimali \(when(day.date)) civarında görünüyor, yüzde \(percent) kadar.")
                    sentences.append(uncertain)
                }
            } else {
                // "No snow" is only said for days something is known about.
                let known = far.filter { $0.snowChance != nil }
                let seen = max(lastDailyOffset, known.last.map { offset($0.date) } ?? 0)
                sentences.append(seen > 0 ? "Önümüzdeki \(seen) günde kar görünmüyor." : nothingAhead)
                if far.isEmpty {
                    if seen > 0 { sentences.append(beyond) }
                } else if known.isEmpty {
                    sentences.append("Uzun vadeli tahminde kar bilgisi yok.")
                } else {
                    sentences.append(known.count < far.count ? "Daha uzak günler için kar bilgisi yok." : uncertain)
                }
            }

        case .sunny:
            let sunny = ahead.filter { isSunny($0) }
            if let day = sunny.first {
                let sky = TurkishFormatting.conditionName(day.condition)
                sentences.append("\(sentenceStart(when(day.date))) hava \(sky) görünüyor.")
                if sunny.count >= 2 {
                    sentences.append("\(ahead.count) günlük tahminde güneşli ya da parçalı bulutlu \(sunny.count) gün var.")
                }
            } else if let day = ahead.first(where: { isDry($0) }) {
                sentences.append("Önümüzdeki \(lastDailyOffset) günde güneşli gün görünmüyor; "
                                 + "\(when(day.date)) yağışsız ama \(TurkishFormatting.conditionName(day.condition)) görünüyor.")
            } else if let day = far.first(where: { ($0.rainChance ?? 100) <= Self.dryChance }) {
                sentences.append("Yağış ihtimalinin düşük olduğu ilk gün \(when(day.date)) civarında.")
                sentences.append("Güneş mi bulut mu olacağını o kadar uzaktan söyleyemem.")
            } else if window > 0 {
                sentences.append("Önümüzdeki \(window) günde belirgin bir güneşli gün görünmüyor.")
                sentences.append(far.isEmpty ? beyond : uncertain)
            } else {
                sentences.append(nothingAhead)
            }

        case .thunder:
            // Only the regular forecast says thunderstorms: the long-range report has rain and snow likelihoods only.
            if let day = ahead.first(where: { isStorm($0) || stormHour(on: $0) != nil }) {
                let percent = stormHour(on: day)?.precipitationProbability ?? day.precipitationProbability
                sentences.append("İlk gök gürültülü sağanak ihtimali \(when(day.date)) görünüyor\(chance(percent)).")
            } else if lastDailyOffset > 0 {
                sentences.append("Önümüzdeki \(lastDailyOffset) günde gök gürültülü sağanak görünmüyor.")
                sentences.append(beyond)
            } else {
                sentences.append(nothingAhead)
            }

        case .hail:
            // Hail has its own entry in the regular forecast only (Apple Weather); the long-range report has none.
            if let day = ahead.first(where: { isHailDay($0) || hailHour(on: $0) != nil }) {
                let percent = hailHour(on: day)?.precipitationProbability ?? day.precipitationProbability
                sentences.append("İlk dolu ihtimali \(when(day.date)) görünüyor\(chance(percent)).")
                sentences.append(Self.hailLocalCaveat)
            } else {
                // None in the forecast: the thunderstorms hail comes with, today first. Not "no hail": other sources
                // do not report it on its own.
                let today = includeToday
                    ? todaySentences(.thunder, snapshot: snapshot, calendar: calendar, now: now) : (sentences: [], answered: false)
                if today.answered {
                    sentences += [Self.hailPreface] + today.sentences + [Self.hailCaveat]
                } else if let day = ahead.first(where: { isStorm($0) || stormHour(on: $0) != nil }) {
                    let percent = stormHour(on: day)?.precipitationProbability ?? day.precipitationProbability
                    sentences.append(Self.hailPreface)
                    sentences.append("İlk gök gürültülü sağanak ihtimali \(when(day.date)) görünüyor\(chance(percent)).")
                    sentences.append(Self.hailCaveat)
                } else if lastDailyOffset > 0 {
                    sentences.append("Önümüzdeki \(lastDailyOffset) günde dolu ve gök gürültülü sağanak görünmüyor.")
                    sentences.append(beyond)
                } else {
                    sentences.append(nothingAhead)
                }
            }

        case .rain:
            if let day = ahead.first(where: { isWet($0) }) {
                let noun = CharacterPersonalityEngine.precipitationNoun(day.condition) ?? "yağış"
                sentences.append("Bir sonraki \(noun) ihtimali \(when(day.date)) görünüyor\(chance(day.precipitationProbability)).")
            } else if let day = far.first(where: { ($0.rainChance ?? 0) >= Self.rainyChance }), let percent = day.rainChance {
                sentences.append("Uzun vadeli tahminde ilk yağış ihtimali \(when(day.date)) civarında, yüzde \(percent) kadar.")
                sentences.append(uncertain)
            } else if window > 0 {
                sentences.append("Önümüzdeki \(window) günde yağış görünmüyor.")
                sentences.append(far.isEmpty ? beyond : uncertain)
            } else {
                sentences.append(nothingAhead)
            }
        }
        return WeatherOutlook(sentences: sentences, offersLongRange: hasLongRange)
    }

    // MARK: - Today

    /// The first of these hours with snow in the forecast (else with sleet), whatever falls before it: the first wet
    /// period of a day may start as rain.
    func firstSnowHour(in hours: [HourlyForecast]) -> HourlyForecast? {
        func expected(_ hour: HourlyForecast) -> Bool {
            (hour.precipitationProbability ?? 100) >= thresholds.possiblePrecipitationProbability
        }
        return hours.first { $0.condition == .snow && expected($0) } ?? hours.first { $0.condition == .sleet && expected($0) }
    }

    /// "Bugün saat 17.00 civarında kar bekleniyor."; "ihtimali var" below the likely threshold. `timed`: false when
    /// `day` already says the hour.
    func snowSentence(_ hour: HourlyForecast, day: String, timeZone: TimeZone, timed: Bool = true) -> String {
        let noun = hour.condition == .snow ? "kar" : "karla karışık yağmur"
        let likely = (hour.precipitationProbability ?? 100) >= thresholds.likelyPrecipitationProbability
        let time = timed ? " saat \(TurkishFormatting.clockTime(hour.time, timeZone: timeZone)) civarında" : ""
        return "\(day)\(time) \(noun) \(likely ? "bekleniyor" : "ihtimali var")."
    }

    /// The first of these hours with a thunderstorm in the forecast that is more than a stray chance.
    func firstStormHour(in hours: [HourlyForecast]) -> HourlyForecast? {
        hours.first {
            $0.condition == .thunderstorm && ($0.precipitationProbability ?? 100) >= thresholds.possiblePrecipitationProbability
        }
    }

    /// "Bugün saat 17.00 civarında gök gürültülü sağanak bekleniyor."; "ihtimali var" below the likely threshold.
    /// `timed`: false when `day` already says the hour.
    func stormSentence(_ hour: HourlyForecast, day: String, timeZone: TimeZone, timed: Bool = true) -> String {
        let likely = (hour.precipitationProbability ?? 100) >= thresholds.likelyPrecipitationProbability
        let time = timed ? " saat \(TurkishFormatting.clockTime(hour.time, timeZone: timeZone)) civarında" : ""
        return "\(day)\(time) gök gürültülü sağanak \(likely ? "bekleniyor" : "ihtimali var")."
    }

    /// The first of these hours with hail in the forecast that is more than a stray chance.
    func firstHailHour(in hours: [HourlyForecast]) -> HourlyForecast? {
        hours.first {
            $0.condition == .hail && ($0.precipitationProbability ?? 100) >= thresholds.possiblePrecipitationProbability
        }
    }

    /// "Bugün saat 17.00 civarında dolu bekleniyor."; "ihtimali var" below the likely threshold. `timed`: false when
    /// `day` already says the hour.
    func hailSentence(_ hour: HourlyForecast, day: String, timeZone: TimeZone, timed: Bool = true) -> String {
        let likely = (hour.precipitationProbability ?? 100) >= thresholds.likelyPrecipitationProbability
        let time = timed ? " saat \(TurkishFormatting.clockTime(hour.time, timeZone: timeZone)) civarında" : ""
        return "\(day)\(time) dolu \(likely ? "bekleniyor" : "ihtimali var")."
    }

    /// How it is now and today for the asked kind. `answered`: that settles the question (snow is falling or coming
    /// today), the coming days need not be searched.
    private func todaySentences(_ kind: OutlookKind, snapshot: WeatherSnapshot, calendar: Calendar, now: Date)
        -> (sentences: [String], answered: Bool) {
        let current = snapshot.current
        let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let hoursLeft = snapshot.hourly.filter { calendar.isDate($0.time, inSameDayAs: now) && $0.time >= hourStart }
        switch kind {
        case .rain:
            return ([], false)
        case .hail:
            // Hail only: the thunderstorms it comes with are looked at by the caller, once no hail is found.
            if current.condition == .hail { return (["Şu an dolu yağıyor."], true) }
            if let hour = firstHailHour(in: hoursLeft) {
                return ([hailSentence(hour, day: "Bugün", timeZone: snapshot.place.timeZone)], true)
            }
            return ([], false)
        case .thunder:
            if current.condition == .thunderstorm { return (["Şu an gök gürültülü sağanak var."], true) }
            if let hour = firstStormHour(in: hoursLeft) {
                return ([stormSentence(hour, day: "Bugün", timeZone: snapshot.place.timeZone)], true)
            }
            if let noun = CharacterPersonalityEngine.precipitationNoun(current.condition) {
                return (["Şu an \(noun) var, gök gürültülü sağanak değil."], false)
            }
            return ([], false)
        case .snow:
            if current.condition == .snow { return (["Şu an kar yağıyor."], true) }
            let sleet = current.condition == .sleet
            var lead = sleet ? ["Şu an karla karışık yağmur var."] : []
            if let hour = firstSnowHour(in: hoursLeft), !(sleet && hour.condition == .sleet) {
                lead.append(snowSentence(hour, day: "Bugün", timeZone: snapshot.place.timeZone))
                return (lead, true)
            }
            if !sleet, let noun = CharacterPersonalityEngine.precipitationNoun(current.condition) {
                lead.append("Şu an \(noun) var, kar değil.")
            }
            return (lead, false)
        case .sunny:
            var lead: [String]
            if let noun = CharacterPersonalityEngine.precipitationNoun(current.condition) {
                lead = ["Şu an \(noun) var."]
            } else {
                lead = ["Şu an hava \(TurkishFormatting.conditionName(current.condition, isDay: current.isDay))."]
            }
            // Not sunny now, but it may clear while there is still daylight.
            if !(current.isDay && isSunnySky(current.condition)),
               let hour = clearing(in: hoursLeft, after: now, snapshot: snapshot, calendar: calendar) {
                let time = TurkishFormatting.clockTime(hour.time, timeZone: snapshot.place.timeZone)
                lead.append("Bugün saat \(time) civarında hava açılacak gibi görünüyor.")
            }
            return (lead, false)
        }
    }

    func isSunnySky(_ condition: WeatherCondition) -> Bool { condition == .clear || condition == .partlyCloudy }

    /// The first hour by daylight, after this moment, with a sunny sky and hardly a chance of rain.
    func clearing(in hours: [HourlyForecast], after now: Date, snapshot: WeatherSnapshot, calendar: Calendar) -> HourlyForecast? {
        hours.first {
            $0.time > now && isSunnySky($0.condition) && ($0.precipitationProbability ?? 0) < thresholds.possiblePrecipitationProbability
                && isDaylight($0.time, snapshot: snapshot, calendar: calendar)
        }
    }

    /// Between that day's sunrise and sunset; 07:00–18:00 when the forecast has none.
    func isDaylight(_ time: Date, snapshot: WeatherSnapshot, calendar: Calendar) -> Bool {
        if let day = snapshot.daily.first(where: { calendar.isDate($0.date, inSameDayAs: time) }),
           let sunrise = day.sunrise, let sunset = day.sunset {
            return time >= sunrise && time < sunset
        }
        return (7..<18).contains(calendar.component(.hour, from: time))
    }

    // MARK: - Days of the regular forecast

    /// A day's own probability must not contradict its sky: a "rain" day at 10 % is a doubtful one.
    private func isConfirmed(_ day: DailyForecast) -> Bool {
        (day.precipitationProbability ?? 100) >= thresholds.possiblePrecipitationProbability
    }
    private func isSnow(_ day: DailyForecast) -> Bool { day.condition == .snow && isConfirmed(day) }
    private func isSleet(_ day: DailyForecast) -> Bool { day.condition == .sleet && isConfirmed(day) }
    private func isStorm(_ day: DailyForecast) -> Bool { day.condition == .thunderstorm && isConfirmed(day) }
    private func isHailDay(_ day: DailyForecast) -> Bool { day.condition == .hail && isConfirmed(day) }
    private func isWet(_ day: DailyForecast) -> Bool { day.condition.isPrecipitation && isConfirmed(day) }
    private func isSunny(_ day: DailyForecast) -> Bool { isSunnySky(day.condition) && isDry(day) }
    private func isDry(_ day: DailyForecast) -> Bool {
        !day.condition.isPrecipitation && (day.precipitationProbability ?? 0) < thresholds.possiblePrecipitationProbability
    }
}
