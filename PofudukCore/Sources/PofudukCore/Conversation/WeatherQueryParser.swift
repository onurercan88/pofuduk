import Foundation

/// Deterministic Turkish weather-question parser (no LLM). Keyword based on normalized text
/// ("ı→i, ş→s, ğ→g, ü→u, ö→o, ç→c", apostrophes removed).
public struct WeatherQueryParser: Sendable {
    public init() {}

    public func parse(_ text: String) -> WeatherIntent {
        let normalized = TurkishProvinces.normalize(text)
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
        let tokens = normalized.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let joined = " " + tokens.joined(separator: " ") + " "
        func has(_ phrases: String...) -> Bool { phrases.contains { joined.contains(" \($0)") } }

        let date = parseDate(tokens: tokens, has: has)
        let dayPart = parseDayPart(tokens: tokens, has: has)
        let province = parseProvince(tokens: tokens)
        let (topic, hasTopic) = resolveTopic(tokens: tokens, date: date, has: has)
        let followUpMarker = tokens.first.map { ["peki", "ya", "o", "bir", "ayrica"].contains($0) } ?? false
        let isFollowUp = followUpMarker || (date == nil && province == nil)
        return WeatherIntent(topic: topic, date: date, dayPart: dayPart, province: province, isFollowUp: isFollowUp,
                             hasTopic: hasTopic)
    }

    // MARK: - Recognition

    /// Words that only say *when*, *where* or that it is a question; they carry no topic of their own.
    private static let structureWords: Set<String> = [
        "peki", "ya", "ayrica", "bir", "o", "bu", "su", "an", "ve", "ne", "nasil", "olacak", "olur", "mi", "mu", "var", "yok",
        "kac", "icin", "de", "da", "te", "ta", "saat", "yarin", "yarindan", "bugun", "simdi", "aksam", "sabah", "gece", "ogle",
        "oglen", "ogleden", "sonra", "obur", "gun", "gunu", "gunler", "ertesi", "hafta", "sonu", "sonunda", "haftasonu",
        "haftasonunda", "ayin", "aksami", "sabahi", "gecesi"]
    /// "hava" in any case form: a question about "hava" is a weather question. Exact words, so "havale" is not one.
    private static let weatherWords: Set<String> = ["hava", "havalar", "havasi", "havanin", "havada", "havayi", "havaya",
                                                    "havalarin", "havadan"]
    private static let weekdayNames = ["pazar", "pazartesi", "sali", "carsamba", "persembe", "cuma", "cumartesi"]

    /// The topic, and whether the question named one. Nothing matched and nothing else is left over: it is a bare
    /// "Peki akşam?" (an overview unless the conversation says otherwise). Something is left over: not understood.
    private func resolveTopic(tokens: [String], date: DateReference?, has: (String...) -> Bool) -> (WeatherTopic, Bool) {
        if let topic = parseTopic(date: date, has: has) { return (topic, true) }
        if tokens.contains(where: { Self.weatherWords.contains($0) }) { return (.overview, true) }
        if has("merhaba", "meraba", "selam", "gunaydin", "iyi aksamlar", "iyi gunler", "iyi geceler", "hos geldin") {
            return (.greeting, true)
        }
        if has("tesekkur", "sag ol", "sagol", "eyvallah", "saol") { return (.thanks, true) }
        let bare = !tokens.isEmpty && tokens.allSatisfy(isStructural)
        return bare ? (.overview, false) : (.unknown, true)
    }

    private func isStructural(_ token: String) -> Bool {
        if Self.structureWords.contains(token) || token.first?.isNumber == true || month(of: token) != nil { return true }
        if Self.weekdayNames.contains(where: { token.hasPrefix($0) }) { return true }
        return TurkishProvinces.all.contains { province in
            let name = TurkishProvinces.normalize(province.name)
            return token.hasPrefix(name) && Self.caseSuffixes.contains(String(token.dropFirst(name.count)))
        }
    }

    // MARK: - Date

    private func parseDate(tokens: [String], has: (String...) -> Bool) -> DateReference? {
        // A date wins over any other word: "26 Aralık Salı akşamı" is the 26th, whatever day of the week that is.
        if let date = parseCalendarDay(tokens: tokens) { return date }
        if has("yarindan sonra", "obur gun", "obur gun", "ertesi gun") { return .inDays(2) }
        if has("hafta sonu", "haftasonu", "hafta sonunda", "haftasonunda") { return .weekend }
        if has("yarin") { return .tomorrow }
        if has("bugun", "bu aksam", "bu sabah", "bu gece", "simdi", "su an", "bu ogle") { return .today }
        let weekdays = ["pazar": 1, "pazartesi": 2, "sali": 3, "carsamba": 4, "persembe": 5, "cuma": 6, "cumartesi": 7]
        for token in tokens {
            // Longest match first so "pazartesi" isn't read as "pazar", "cumartesi" not as "cuma".
            for (name, day) in weekdays.sorted(by: { $0.key.count > $1.key.count }) where token.hasPrefix(name) {
                return .weekday(day)
            }
        }
        if let i = tokens.firstIndex(where: { $0 == "gun" || $0.hasPrefix("gun") }), i > 0, let n = Int(tokens[i - 1]),
           (1...14).contains(n), tokens.contains(where: { $0.hasPrefix("sonra") }) {
            return .inDays(n)
        }
        return nil
    }

    // MARK: - Calendar date

    private static let monthStems = ["ocak", "subat", "mart", "nisan", "mayis", "haziran", "temmuz", "agustos", "eylul",
                                     "ekim", "kasim", "aralik"]
    private static let monthLengths = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    /// Case endings of a month name. Exact endings, so "aralıklı yağış" and "saat 12 aralığında" are not dates.
    private static let monthSuffixes: Set<String> = ["", "ta", "te", "da", "de", "a", "e", "ya", "ye", "i", "u", "in", "un",
                                                     "taki", "teki", "daki", "deki"]
    /// "3'ü", "26'sında", "9'unda" (apostrophes are already gone).
    private static let dayEndings: Set<String> = ["", "i", "u", "si", "su", "inda", "inde", "unda", "unde", "sinda",
                                                  "sinde", "sunda", "sunde", "ine", "ina", "une", "una", "sine", "sina",
                                                  "sune", "suna"]

    /// The month a token names (1…12), and whether it reads "of the month" ("aralığın").
    private func month(of token: String) -> (number: Int, genitive: Bool)? {
        for (index, stem) in Self.monthStems.enumerated() {
            var suffix: String?
            if token.hasPrefix(stem) {
                suffix = String(token.dropFirst(stem.count))
            } else if stem.hasSuffix("k"), token.hasPrefix(stem.dropLast() + "g") {
                // "ocağın", "aralığın": the k softens only before a vowel.
                let rest = String(token.dropFirst(stem.count))
                if let first = rest.first, "aeiu".contains(first) { suffix = rest }
            }
            if let suffix, Self.monthSuffixes.contains(suffix) { return (index + 1, suffix == "in" || suffix == "un") }
        }
        return nil
    }

    private func dayNumber(_ token: String) -> (day: Int, suffixed: Bool)? {
        let digits = token.prefix { $0.isNumber }
        let ending = String(token.dropFirst(digits.count))
        guard let day = Int(digits), (1...31).contains(day), Self.dayEndings.contains(ending) else { return nil }
        return (day, !ending.isEmpty)
    }

    /// "26 Aralık", "Aralığın 26'sında", "ayın 3'ünde".
    private func parseCalendarDay(tokens: [String]) -> DateReference? {
        for (previous, token) in zip(tokens, tokens.dropFirst()) {
            if let month = month(of: token), let number = dayNumber(previous),
               number.day <= Self.monthLengths[month.number - 1] {
                return .calendarDay(month: month.number, day: number.day)
            }
            guard let number = dayNumber(token) else { continue }
            if previous == "ayin" && number.suffixed { return .calendarDay(month: nil, day: number.day) }
            if let month = month(of: previous), month.genitive || number.suffixed,
               number.day <= Self.monthLengths[month.number - 1] {
                return .calendarDay(month: month.number, day: number.day)
            }
        }
        return nil
    }

    // MARK: - Time of day

    private func parseDayPart(tokens: [String], has: (String...) -> Bool) -> DayPart? {
        if let hour = parseHour(tokens: tokens, morning: has("sabah"), night: has("gece")) { return .hour(hour) }
        if has("ogleden sonra") { return .afternoon }
        if has("ogle", "oglen") { return .noon }
        if has("sabah") { return .morning }
        if has("aksam") { return .evening }
        if has("gece") { return .night }
        return nil
    }

    /// "saat 17", "17.00", "17:30", "saat 5te" (1–6 without "sabah"/"gece" means afternoon).
    private func parseHour(tokens: [String], morning: Bool, night: Bool) -> Int? {
        for (i, token) in tokens.enumerated() {
            let digits = token.prefix { $0.isNumber }
            guard !digits.isEmpty, let value = Int(digits), (0...24).contains(value) else { continue }
            let afterSaat = i > 0 && tokens[i - 1] == "saat"
            let clockStyle = i + 1 < tokens.count && ["00", "30", "15", "45"].contains(tokens[i + 1])
            guard afterSaat || clockStyle else { continue }
            if (1...6).contains(value) && !morning && !night { return value + 12 }
            return value % 24
        }
        return nil
    }

    // MARK: - Location

    static let caseSuffixes: Set<String> = ["", "da", "de", "ta", "te", "a", "e", "ya", "ye", "dan", "den", "tan",
                                            "ten", "nin", "in", "un", "nun", "daki", "deki"]
    static let dativeSuffixes: Set<String> = ["a", "e", "ya", "ye"]

    /// DestinationResolver (offline part): the destination province named in free text, if any.
    public func province(in text: String) -> TurkishProvinces.Province? {
        parse(text).province
    }

    private func parseProvince(tokens: [String]) -> TurkishProvinces.Province? {
        var matches: [(TurkishProvinces.Province, suffix: String)] = []
        for token in tokens {
            for province in TurkishProvinces.all {
                let name = TurkishProvinces.normalize(province.name)
                guard token.hasPrefix(name) else { continue }
                let suffix = String(token.dropFirst(name.count))
                if Self.caseSuffixes.contains(suffix) { matches.append((province, suffix)) }
            }
        }
        // "İstanbul'dan Ankara'ya" → the destination (dative) wins; otherwise the last mentioned.
        return matches.last { Self.dativeSuffixes.contains($0.suffix) }?.0 ?? matches.last?.0
    }

    // MARK: - Topic

    private func parseTopic(date: DateReference?, has: (String...) -> Bool) -> WeatherTopic? {
        // Explicit phrases only: "Önümüzdeki günlerde yağmur var mı?" is still a rain question.
        if has("detayli hava analiz", "detayli analiz", "uzun vadeli", "uzun vade", "onumuzdeki gunlerde hava") {
            return .longRange
        }
        let rainWords = has("yagmur", "yagis", "yagacak", "yagar", "islan", "saganak", "kar ", "kar yag", "dolu ",
                            "simsek", "yildirim", "gok gurult")
        let rainEnds = has("duracak", "dinecek", "biter", "bitecek", "kesilecek", "durur", "dinmesi", "sona erecek", "sona erer")
        if rainWords && (rainEnds || has("kacta", "ne zaman", "saat kac", "ne vakit", "baslayacak", "baslar")) { return .rainTiming }
        if has("semsiye") { return .umbrella }
        // Laundry and the car wash are rain questions.
        if has("camasir", "araba yika", "arabami yika", "oto yika") { return .rain }
        if has("giy", "kiyafet", "mont", "ceket", "kazak", "sweatshirt", "hirka", "mont yeter",
               "usur", "usuyec", "bunalt", "terle") { return .clothing }
        if has("gun dogumu", "gun batimi", "gundogumu", "gunbatimi", "gunes dogacak", "gunes batacak", "gunes dogar",
               "gunes batar", "gunes ne zaman", "gunes kacta", "kararir", "kararacak") { return .sun }
        if has("gunes kremi", "krem", "uv") { return .uv }
        if has("disari", "cikabilir", "yuruyus", "piknik", "piknig", "kosuya", "kosu yap", "kosmak", "bisiklet", "spor ",
               "gezmek", "gezi", "kamp ", "kampa ", "mangal", "denize", "sahil", "bahce") { return .goingOut }
        if rainWords { return .rain }
        if has("ruzgar", "firtina", "esinti") { return .wind }
        if has("sis var", "sisli", "sis olacak", "sis ola", "sis mi") { return .fog }
        if has("hissedil", "hissedecek", "hissettir", "hissi") { return .feelsLike }
        if has("nem") { return .humidity }
        if has("derece", "sicaklik", "soguk", "sicak", "serin", "isi") { return .temperature }
        if has("gidece", "gidiyor", "gitmek", "gitcem", "yolculuk", "seyahat", "tatil", "ziyaret") { return .travel }
        // Last, so a question about rain this week stays a rain question. Pressure is only in that report.
        if date != .weekend, has("bu hafta", "haftalik", "hafta boyunca", "onumuzdeki hafta", "haftaya", "gelecek hafta",
                                 "onumuzdeki gunler", "basinc") { return .longRange }
        return nil
    }
}
