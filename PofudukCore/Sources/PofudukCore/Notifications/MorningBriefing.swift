import Foundation

/// "Pofuduk Günaydın" settings, stored on device.
public struct MorningBriefingSettings: Codable, Equatable, Sendable {
    public var isEnabled: Bool = true
    /// Local minute of day (default 07:30).
    public var minuteOfDay: Int = 7 * 60 + 30
    /// Speak automatically when the app is opened in the morning (otherwise text only).
    public var speaksAutomatically: Bool = true
    /// Also send a text notification at the chosen time (needs notification permission).
    public var sendsNotification: Bool = false
    /// "yyyy-MM-dd" of the last morning greeting shown, so it happens once per day.
    public var lastGreetedDay: String?

    public init() {}

    public static let presets = [7 * 60, 7 * 60 + 30, 8 * 60, 8 * 60 + 30]
}

public final class MorningBriefingStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "pofuduk.morningBriefing"
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> MorningBriefingSettings {
        guard let data = defaults.data(forKey: key),
              let s = try? JSONDecoder().decode(MorningBriefingSettings.self, from: data) else { return MorningBriefingSettings() }
        return s
    }
    public func save(_ s: MorningBriefingSettings) {
        if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: key) }
    }
}

/// Builds the morning greeting/briefing and its optional notification. All facts come from the snapshot.
public struct MorningBriefingEngine: Sendable {
    public var thresholds: WeatherThresholds
    /// Morning greeting window ends at this local hour.
    public var morningEndsHour = 12

    public init(thresholds: WeatherThresholds = .default) {
        self.thresholds = thresholds
    }

    // MARK: - When to greet

    public static func dayKey(_ date: Date, timeZone: TimeZone) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        let x = c.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", x.year ?? 0, x.month ?? 0, x.day ?? 0)
    }

    /// True between the chosen time and noon, once per day.
    public func shouldGreet(now: Date, settings: MorningBriefingSettings, timeZone: TimeZone) -> Bool {
        guard settings.isEnabled, settings.lastGreetedDay != Self.dayKey(now, timeZone: timeZone) else { return false }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        let x = c.dateComponents([.hour, .minute], from: now)
        let minute = (x.hour ?? 0) * 60 + (x.minute ?? 0)
        return minute >= settings.minuteOfDay && minute < morningEndsHour * 60
    }

    // MARK: - Spoken briefing

    /// `introducing`: he says who he is, once (`IntroductionStore`).
    public func briefing(snapshot: WeatherSnapshot, analysis: WeatherAnalysis, warnings: [OfficialWarning] = [],
                         clothing: ClothingRecommendation?, now: Date, introducing: Bool = false) -> Briefing {
        let tz = snapshot.place.timeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        let active = warnings.filter { $0.isActive(at: now) && $0.level > .green }.sorted { $0.level > $1.level }
        let serious = (active.first?.level ?? .green) >= .orange || analysis.outlookTheme == .stormy
        let p = analysis.precipitation
        var s: [String] = []

        let greeting = serious ? "Günaydın." : "Günaydın!"
        s.append(introducing ? "\(greeting) Ben Pofuduk." : greeting)
        if !serious, p == nil, analysis.outlookTheme == .sunny || analysis.outlookTheme == .cloudy, analysis.wind?.isStrong != true {
            s.append("Bugün senin için güzel bir gün olabilir.")
        }
        if snapshot.source == .demo { s.append("Şu an örnek verilerle konuşuyorum, bu gerçek bir tahmin değil.") }
        if analysis.isStale {
            s.append("Bu bilgiler saat \(TurkishFormatting.clockTime(analysis.retrievedAt, timeZone: tz)) itibarıyla alındı, güncel olmayabilir.")
        }
        for w in active.prefix(2) {
            s.append("Dikkat! Bulunduğun bölge için MGM tarafından \(w.level.turkishName) seviyede meteorolojik uyarı yayımlanmış.")
            s.append("\(w.hazard) bekleniyor. Lütfen resmi uyarının detaylarını incelemeyi unutma.")
        }

        // Temperature arc: morning start → afternoon peak.
        let today = snapshot.hourly.filter { calendar.isDate($0.time, inSameDayAs: now) }
        func hour(_ h: HourlyForecast) -> Int { calendar.component(.hour, from: h.time) }
        let nowHour = calendar.component(.hour, from: now)
        let morning = today.filter { hour($0) >= max(nowHour, 7) && hour($0) <= 9 }.map(\.temperature)
        let afternoon = today.filter { (12...17).contains(hour($0)) }.map(\.temperature)
        let place = TurkishGrammar.locative(snapshot.place.name)
        if nowHour < 10, let start = morning.first {
            s.append("\(place) sabah \(TurkishFormatting.temperature(start))yle başlıyoruz.")
        } else {
            s.append("\(place) şu an \(TurkishFormatting.temperature(analysis.current.temperature)).")
        }
        if let peak = afternoon.max(), let start = morning.first ?? Optional(analysis.current.temperature) {
            if peak - start >= 2 {
                s.append("Öğleden sonra sıcaklık \(TurkishFormatting.temperature(peak))ye çıkıyor.")
            } else {
                s.append("Gün boyunca sıcaklık \(TurkishFormatting.temperature(peak)) civarında.")
            }
        }

        // Rain. Precipitating now: never "başlıyor"/"beklenmiyor" as if it were dry (see LaterPrecipitationRelation).
        let nowNoun = CharacterPersonalityEngine.precipitationNoun(analysis.current.condition)
        if let p, let nowNoun {
            s.append(Self.rainNow(nowNoun, analysis, p, calendar: calendar, now: now))
            if p.isLikely, p.intensity == .heavy { s.append("Yağışın yer yer kuvvetli olması bekleniyor.") }
        } else if p == nil, analysis.hasHourlyCoverage, let nowNoun {
            s.append("Şu sıralar \(nowNoun) var; ardından gün boyu başka yağış beklenmiyor.")
        } else if let p {
            let part = Self.dayPartPhrase(calendar.component(.hour, from: p.start))
            let noun = p.kind == .snow ? "kar" : (p.kind == .thunderstorm ? "gök gürültülü sağanak" : (p.kind == .hail ? "dolu" : "yağmur"))
            if p.isLikely {
                s.append("Ancak \(part) \(noun) bekleniyor.")
                if p.intensity == .heavy { s.append("Yağışın yer yer kuvvetli olması bekleniyor.") }
            } else {
                s.append("\(part.prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + part.dropFirst()) \(noun) ihtimali var, ama kesin değil.")
            }
        } else if analysis.hasHourlyCoverage {
            s.append("Gün boyu yağış beklenmiyor.")
        }
        s.append(contentsOf: analysis.umbrellaSentences)

        if let wind = analysis.wind, wind.isStrong {
            s.append(CharacterPersonalityEngine().windSentence(wind))
        }
        if analysis.isHighUV, let uv = analysis.uvMax {
            s.append("Öğle saatlerinde UV indeksi \(Int(uv.rounded())) seviyesine çıkıyor, güneş kremini unutma.")
        }
        if let clothing, clothing.isNoteworthy { s.append(clothing.briefingSentence) }

        if serious {
            s.append("Lütfen dikkatli ol ve gereksiz yere dışarı çıkma.")
        } else if p?.isLikely == true, p?.kind == .snow {
            s.append("Dışarı çıkacaksan sıkı giyin!")
        } else {
            s.append("Güzel bir gün geçirmeni dilerim!")
        }

        let mood: CharacterMood = serious ? .warning : .happy
        return Briefing(sentences: s, restingMood: mood, theme: analysis.theme, greetingOnceKnown: introducing ? greeting : nil)
    }

    /// It is falling now and the rest of the day has a wet period `p`, under way or still ahead.
    private static func rainNow(_ nowNoun: String, _ a: WeatherAnalysis, _ p: PrecipitationOutlook,
                                calendar: Calendar, now: Date) -> String {
        let part = dayPartPhrase(calendar.component(.hour, from: p.start))
        let change = PrecipitationWords.change(from: a.current.condition, to: p, underWay: a.laterPrecipitation == nil)
        let coming = PrecipitationWords.noun(p.kind)
        let start = "Şu sıralar \(nowNoun) var"
        let goingOn = change == .milder ? "; yağışın bir süre daha sürmesi bekleniyor" : " ve bir süre daha sürmesi bekleniyor"
        if p.isLikely, let relation = a.laterPrecipitation {
            if relation == .resumes {
                return "Şu anki \(nowNoun) ara verebilir; \(part) \(change == .same ? "yeniden başlaması" : coming) bekleniyor."
            }
            if change == .other { return "\(start); \(part) \(PrecipitationWords.turning(into: p.kind)) bekleniyor." }
            return relation == .intensifies ? "\(start); \(part) kuvvetlenmesi bekleniyor." : "\(start)\(goingOn)."
        }
        // Still ahead and only possible. In the morning itself "sabah saatlerinde de" would say nothing.
        if a.laterPrecipitation != nil, part != dayPartPhrase(calendar.component(.hour, from: now)) {
            return change == .other ? "\(start); \(part) \(coming) da olabilir, ama kesin değil."
                : "\(start); \(part) \(part.hasSuffix("e") ? "de" : "da") \(coming) olabilir, ama kesin değil."
        }
        if change == .other { return "\(start); \(coming) da \(p.isLikely ? "bekleniyor" : "olabilir, ama kesin değil")." }
        if !p.isLikely { return "\(start); sürüp sürmeyeceği kesin değil." }
        if p.lastsUntilEndOfDay {
            return "\(start)\(change == .milder ? "; yağış" : " ve") gün sonuna kadar sürebilir."
        }
        return "\(start)\(p.end.timeIntervalSince(now) > 3600 ? goingOn : "")."
    }

    static func dayPartPhrase(_ hour: Int) -> String {
        switch hour {
        case 5..<11: return "sabah saatlerinde"
        case 11..<14: return "öğle saatlerinde"
        case 14..<18: return "öğleden sonra"
        case 18..<22: return "akşam"
        default: return "gece"
        }
    }

    // MARK: - Notification

    /// How many mornings are scheduled ahead. Nothing guarantees that the app gets to run in between, so the next
    /// morning may not wait for a fresh forecast; after a week without the app the notifications end.
    public static let morningsAhead = 7

    /// The coming mornings at the chosen time of the phone's clock (`timeZone`). A morning whose forecast is from that day
    /// or the day before tells it, with the time it was made; the others only say good morning and claim nothing.
    public func notifications(snapshot: WeatherSnapshot?, settings: MorningBriefingSettings, now: Date,
                              timeZone: TimeZone) -> [PlannedNotification] {
        guard settings.isEnabled, settings.sendsNotification else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let mornings = (0...Self.morningsAhead).compactMap { offset -> PlannedNotification? in
            // By the clock, also on the day the clocks change.
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                  let fire = calendar.date(bySettingHour: settings.minuteOfDay / 60, minute: settings.minuteOfDay % 60, second: 0, of: day),
                  fire > now else { return nil }
            // The minute is part of the id: a time changed after today's notification is a new one.
            return PlannedNotification(id: "\(NotificationCategory.morningBriefing.rawValue)-\(Self.dayKey(fire, timeZone: timeZone))-\(settings.minuteOfDay)",
                                       category: .morningBriefing, fireDate: fire, title: "Günaydın! ☀️",
                                       body: forecastText(snapshot, on: fire, calendar: calendar) ?? Self.reminder, isTimeSensitive: false)
        }
        return Array(mornings.prefix(Self.morningsAhead))
    }

    static let reminder = "Bugün hava nasıl olacak? Pofuduk'u aç, sana anlatsın."

    /// Nil when the forecast is older than the day before, or does not reach that day.
    private func forecastText(_ snapshot: WeatherSnapshot?, on fire: Date, calendar: Calendar) -> String? {
        guard let snapshot, snapshot.source != .demo, let dayBefore = calendar.date(byAdding: .day, value: -1, to: fire) else { return nil }
        let date = Self.dayKey(fire, timeZone: calendar.timeZone)
        let made = Self.dayKey(snapshot.retrievedAt, timeZone: calendar.timeZone)
        // The day of the phone's calendar, looked up in the place's.
        guard made == date || made == Self.dayKey(dayBefore, timeZone: calendar.timeZone), let day = snapshot.daily.first(where: { Self.dayKey($0.date, timeZone: snapshot.place.timeZone) == date }) else { return nil }
        var body = "Bugün \(TurkishFormatting.temperature(day.minTemperature).replacingOccurrences(of: " derece", with: "")) ile \(TurkishFormatting.temperature(day.maxTemperature)) arası, \(TurkishFormatting.conditionName(day.condition))."
        if let prob = day.precipitationProbability, prob >= thresholds.possiblePrecipitationProbability {
            body += " Yağış ihtimali %\(prob)."
        }
        let time = (made == date ? "" : "dün ") + TurkishFormatting.clockTime(snapshot.retrievedAt, timeZone: calendar.timeZone)
        return body + " Ayrıntılar için Pofuduk'u aç. Kaynak: \(snapshot.source.attribution) tahmini, \(time) itibarıyla."
    }
}
