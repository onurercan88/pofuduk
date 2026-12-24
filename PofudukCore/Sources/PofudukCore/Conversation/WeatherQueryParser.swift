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
        let (province, city, cityPositions) = parseLocation(tokens: tokens)
        // "Yıldırım" and "Şimşek" named as a place, not as lightning ("Bursa Yıldırım hava durumu").
        let stormNames = stormWordNames(tokens: tokens)
        // A city's name is not a word of the question ("Montreal" is not about a "mont").
        let words = tokens.enumerated().filter { !cityPositions.contains($0.offset) && !stormNames.contains($0.offset) }
            .map(\.element)
        let wording = " " + words.joined(separator: " ") + " "
        func asks(_ phrases: String...) -> Bool { phrases.contains { wording.contains(" \($0)") } }
        let (topic, hasTopic) = resolveTopic(tokens: words, date: date, namesCity: city != nil, has: asks)
        // A name no offline list knows, but that is written like a place ("Kadıköy'de hava nasıl?").
        let mention = province == nil && city == nil
            ? placeMention(in: text, topic: topic, stormNames: Set(stormNames.map { tokens[$0] })) : nil
        let followUpMarker = tokens.first.map { ["peki", "ya", "o", "bir", "ayrica"].contains($0) } ?? false
        // A name that is only a guess may turn out to be no place at all: it does not end a follow-up.
        let namesPlace = province != nil || city != nil || (mention != nil && mention?.isGuess == false)
        let isFollowUp = followUpMarker || (date == nil && !namesPlace)
        return WeatherIntent(topic: topic, date: date, dayPart: dayPart, province: province, namedPlace: city?.place,
                             placeMention: mention?.name, placeMentionIsGuess: mention?.isGuess ?? false,
                             asksWhen: has("ne zaman", "ne vakit"), isFollowUp: isFollowUp, hasTopic: hasTopic)
    }

    // MARK: - Recognition

    /// Words that only say *when*, *where* or that it is a question; they carry no topic of their own.
    private static let structureWords: Set<String> = [
        "peki", "ya", "ayrica", "bir", "o", "bu", "su", "an", "ve", "ne", "nasil", "olacak", "olur", "mi", "mu", "var", "yok",
        "kac", "icin", "de", "da", "te", "ta", "saat", "yarin", "yarindan", "bugun", "simdi", "aksam", "sabah", "gece", "ogle",
        "oglen", "ogleden", "sonra", "obur", "gun", "gunu", "gunler", "ertesi", "hafta", "sonu", "sonunda", "haftasonu",
        "haftasonunda", "ayin", "aksami", "sabahi", "gecesi"]
    /// "hava" in any case form: a question about "hava" is a weather question. Exact words, so "havale" is not one.
    static let weatherWords: Set<String> = ["hava", "havalar", "havasi", "havanin", "havada", "havayi", "havaya",
                                                    "havalarin", "havadan"]
    private static let weekdayNames = ["pazar", "pazartesi", "sali", "carsamba", "persembe", "cuma", "cumartesi"]

    /// The topic, and whether the question named one. Nothing matched and nothing else is left over: it is a bare
    /// "Peki akşam?" (an overview unless the conversation says otherwise). Something is left over: not understood.
    func resolveTopic(tokens: [String], date: DateReference?, namesCity: Bool = false,
                      has: (String...) -> Bool) -> (WeatherTopic, Bool) {
        if let topic = parseTopic(date: date, has: has) { return (topic, true) }
        if tokens.contains(where: { Self.weatherWords.contains($0) }) { return (.overview, true) }
        if has("merhaba", "meraba", "selam", "gunaydin", "iyi aksamlar", "iyi gunler", "iyi geceler", "hos geldin") {
            return (.greeting, true)
        }
        if has("tesekkur", "sag ol", "sagol", "eyvallah", "saol") { return (.thanks, true) }
        // "Peki Londra?" or "Londra?": the city's words are already taken out.
        let bare = (!tokens.isEmpty || namesCity) && tokens.allSatisfy(isStructural)
        return bare ? (.overview, false) : (.unknown, true)
    }

    func isStructural(_ token: String) -> Bool {
        if Self.structureWords.contains(token) || token.first?.isNumber == true || month(of: token) != nil { return true }
        if Self.weekdayNames.contains(where: { token.hasPrefix($0) }) { return true }
        return isProvinceToken(token)
    }

    /// A province's name with a case ending or none ("bursa", "bursada").
    func isProvinceToken(_ token: String) -> Bool {
        TurkishProvinces.all.contains { province in
            let name = TurkishProvinces.normalize(province.name)
            return token.hasPrefix(name) && Self.caseSuffixes.contains(String(token.dropFirst(name.count)))
        }
    }

    /// What follows lightning asked about ("yıldırım var mı", "yıldırım düşer", "yıldırım çakacak", "yıldırım riski"):
    /// the start of the word, or the whole word.
    private static let lightningFollowerPrefixes = ["var", "yok", "ol", "dus", "cak", "gorun", "risk", "uyari", "tehlike",
                                                    "gelir", "geliyor", "vur"]
    private static let lightningFollowerWords: Set<String> = ["mi", "mu", "ne", "nerede", "neden", "nicin"]
    /// What a place called Yıldırım is followed by ("Yıldırım Mahallesi", "Yıldırım ilçesi", "Yıldırım Beyazıt").
    private static let placeFollowerPrefixes = ["ilce", "mahalle", "semt", "beyazit", "bayezid"]
    /// Little words between the name and what follows it ("Yıldırım için hava", "Yıldırım bu akşam hava nasıl").
    private static let fillerBeforeFollower: Set<String> = ["icin", "bu", "su", "an"]
    private static let bareProvinceNames = Set(TurkishProvinces.all.map { TurkishProvinces.normalize($0.name) })

    private func isDayWord(_ token: String) -> Bool {
        let joined = " \(token) "
        func has(_ phrases: String...) -> Bool { phrases.contains { joined.contains(" \($0)") } }
        return parseDate(tokens: [token], has: has) != nil || parseDayPart(tokens: [token], has: has) != nil
    }

    /// "Yıldırım" and "Şimşek" are lightning, but also a district of Bursa and a surname. The word after the name
    /// (past a day, "için" or a province) decides: lightning asked about ("var mı", "düşer mi", "riski") keeps it a
    /// storm question; "hava", "ilçesi" or "Mahallesi" make it a place, as does "hava durumu" before it. Right beside a
    /// bare province name ("Bursa Yıldırım yarın kaç derece") it is a place when the rest of the question asks about
    /// the weather or any other topic. "Bursa'da yıldırım var mı?" (the province's own ending says where it falls) and
    /// "Yıldırım düşer mi?" stay lightning questions. Returns the positions of the words read as names.
    func stormWordNames(tokens: [String]) -> Set<Int> {
        let asksWeather = tokens.contains { Self.weatherWords.contains($0) }
        var positions: Set<Int> = []
        for (index, token) in tokens.enumerated() where token == "yildirim" || token == "simsek" {
            var follow = index + 1
            while follow < tokens.count,
                  isProvinceToken(tokens[follow]) || Self.fillerBeforeFollower.contains(tokens[follow])
                    || isDayWord(tokens[follow]) {
                follow += 1
            }
            let next = follow < tokens.count ? tokens[follow] : nil
            if let next, Self.lightningFollowerWords.contains(next)
                || Self.lightningFollowerPrefixes.contains(where: { next.hasPrefix($0) }) { continue }
            if let next, Self.weatherWords.contains(next) || Self.placeFollowerPrefixes.contains(where: { next.hasPrefix($0) }) {
                positions.insert(index)
                continue
            }
            let before = index > 0 ? tokens[index - 1] : nil
            if let before, Self.weatherWords.contains(before) || before == "durumu" {
                positions.insert(index)
                continue
            }
            // Any other topic named ("Yıldırım kaç derece", "Bursa Yıldırım rüzgâr var mı") says it is a look-up.
            let rest = tokens.enumerated().filter { $0.offset != index }.map(\.element)
            let wording = " " + rest.joined(separator: " ") + " "
            func has(_ phrases: String...) -> Bool { phrases.contains { wording.contains(" \($0)") } }
            let besideProvince = (before.map(Self.bareProvinceNames.contains) ?? false)
                || (index + 1 < tokens.count && Self.bareProvinceNames.contains(tokens[index + 1]))
            if parseTopic(date: nil, has: has) != nil || (besideProvince && (asksWeather || next == "nasil")) {
                positions.insert(index)
            }
        }
        return positions
    }

    // MARK: - Date

    func parseDate(tokens: [String], has: (String...) -> Bool) -> DateReference? {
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

    func parseDayPart(tokens: [String], has: (String...) -> Bool) -> DayPart? {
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

    // MARK: - Topic

    /// Ways of asking about sun, clear sky and dry weather (normalized). Each is the start of a word or phrase.
    private static let sunnyPhrases = ["gunesli", "gunes acacak", "gunes acar", "gunes cikacak", "gunes cikar",
                                       "gunes gorunecek", "gunes gorunur", "gunes ne zaman ac", "gunes ne zaman cik",
                                       "gunes ne zaman gorun", "hava acil", "hava ne zaman acil", "havalar ne zaman acil",
                                       "hava acik", "bulutsuz", "yagmursuz", "hava guzel", "hava ne zaman guzel",
                                       "havalar ne zaman guzel", "hava duzel", "hava ne zaman duzel",
                                       "havalar ne zaman duzel", "guzel gunler ne zaman", "ne zaman guzel gun"]

    private func parseTopic(date: DateReference?, has: (String...) -> Bool) -> WeatherTopic? {
        // Explicit phrases only: "Önümüzdeki günlerde yağmur var mı?" is still a rain question.
        if has("detayli hava analiz", "detayli analiz", "uzun vadeli", "uzun vade", "onumuzdeki gunlerde hava") {
            return .longRange
        }
        // Hail and thunder: told apart below. For the questions that pass them by, they are rain.
        // "yildirim"/"simsek" as whole words only: "Yıldırım'da" is a district of Bursa, "Şimşek'te" a surname.
        let stormWords = has("dolu ", "simsek ", "simsekler", "yildirim ", "yildirimlar", "gok gurult", "gok gurl")
        let rainWords = has("yagmur", "yagis", "yagacak", "yagar", "islan", "saganak", "kar ", "kar yag") || stormWords
        let rainEnds = has("duracak", "dinecek", "biter", "bitecek", "kesilecek", "durur", "dinmesi", "sona erecek", "sona erer")
        let clothingWords = has("giy", "kiyafet", "mont", "ceket", "kazak", "sweatshirt", "hirka", "mont yeter",
                                "usur", "usuyec", "bunalt", "terle")
        let goingOut = has("disari", "cikabilir", "yuruyus", "piknik", "piknig", "kosuya", "kosu yap", "kosmak", "bisiklet",
                           "spor ", "gezmek", "gezi", "kamp ", "kampa ", "mangal", "denize", "sahil", "bahce")
        // Sun and clear sky ("Ne zaman güneşli günler olacak?"), first of all: "yağmursuz" would be taken for rain.
        // Not when it asks about rain, going out, what to wear, an umbrella, or sunrise and sunset.
        if !rainEnds, !clothingWords, !goingOut, !rainWords || has("yagmursuz"),
           !has("semsiye", "krem", "kacta", "saat kac", "dogacak", "batacak", "dogar", "batar", "dogum", "batim"),
           Self.sunnyPhrases.contains(where: { has($0) }) { return .sunny }
        // "kar" as a whole word: not kara, karar, karışık. Another kind of rain named too: a rain question.
        let snowFocus = has("kar ", "karli ", "karlar ") && !has("yagmur", "saganak", "islan") && !stormWords
        // How long a storm lasts ("Gök gürültüsü ne zaman geçecek?") is the rain's ending too.
        let stormEnds = stormWords && has("gececek", "gecer", "gecmesi", "surecek", "surer", "surmesi", "bitmesi", "devam")
        // Going out is asked in so many words; "dışarıda" or "bahçede" only say where it falls.
        let stormGoingOut = has("disari cik", "cikabilir", "yuruyus", "piknik", "piknig", "kosuya", "kosu yap", "kosmak",
                                "bisiklet", "spor ", "gezmek", "gezi", "kamp ", "kampa ", "mangal", "denize", "sahil")
        // Hail or thunder named alone ("Dolu ne zaman yağacak?"): a question of its own, not the rain's. Named with rain
        // or snow ("Dolu ya da kar yağacak mı?") it asks about precipitation in general. Going out, clothes and the
        // umbrella are still those questions; how long it lasts is the rain's ending.
        let stormFocus = stormWords && !rainEnds && !stormEnds && !clothingWords && !stormGoingOut && !has("semsiye")
            && !has("yagmur", "yagis ", "saganak", "islan", "kar ", "kar yag", "karli ", "karlar ")
        if stormFocus { return has("dolu ") ? .hail : .thunder }
        if rainWords && !(snowFocus && !rainEnds)
            && (rainEnds || stormEnds || has("kacta", "ne zaman", "saat kac", "ne vakit", "baslayacak", "baslar")) { return .rainTiming }
        if has("semsiye") { return .umbrella }
        // Laundry and the car wash are rain questions.
        if has("camasir", "araba yika", "arabami yika", "oto yika") { return .rain }
        if clothingWords { return .clothing }
        if has("gun dogumu", "gun batimi", "gundogumu", "gunbatimi", "gunes dogacak", "gunes batacak", "gunes dogar",
               "gunes batar", "gunes ne zaman", "gunes kacta", "kararir", "kararacak") { return .sun }
        if has("gunes kremi", "krem", "uv") { return .uv }
        if goingOut { return .goingOut }
        if snowFocus { return .snow }
        if rainWords { return .rain }
        if has("ruzgar", "firtina", "esinti") { return .wind }
        if has("sis var", "sisli", "sis olacak", "sis ola", "sis mi") { return .fog }
        if has("hissedil", "hissedecek", "hissettir", "hissi") { return .feelsLike }
        if has("nem") { return .humidity }
        if has("derece", "sicaklik", "soguk", "sicak", "serin", "isi") { return .temperature }
        if has("gidece", "gidiyor", "gitmek", "gitcem", "yolcu", "yola cik", "seyahat", "tatil", "ziyaret") { return .travel }
        // Last, so a question about rain this week stays a rain question. Pressure is only in that report.
        if date != .weekend, has("bu hafta", "haftalik", "hafta boyunca", "onumuzdeki hafta", "haftaya", "gelecek hafta",
                                 "onumuzdeki gunler", "basinc") { return .longRange }
        return nil
    }
}
