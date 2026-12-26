import Foundation

/// Deterministic Turkish weather-question parser (no LLM). Keyword based on normalized text
/// ("ı→i, ş→s, ğ→g, ü→u, ö→o, ç→c", apostrophes removed).
public struct WeatherQueryParser: Sendable {
    /// Today's (1 = Sunday … 7 = Saturday), for "yarın akşam ve pazar sabah" and "önümüzdeki cuma"; nil: not known.
    private let weekday: Int?
    /// The hour it is, for the day "önümüzdeki 36 saat" end on; nil: not known.
    private let hour: Int?

    public init(weekday: Int? = nil, hour: Int? = nil) {
        self.weekday = weekday
        self.hour = hour
    }

    public func parse(_ text: String) -> WeatherIntent {
        let normalized = Self.withDatesAndTimesRead(Self.withDaysReadAsOne(TurkishProvinces.normalize(text)
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")))
        let question = QuestionWords(normalized)
        let tokens = question.tokens
        let joined = " " + tokens.joined(separator: " ") + " "
        func has(_ phrases: String...) -> Bool { phrases.contains { joined.contains(" \($0)") } }

        let (namedDate, sharesTime) = parseDate(question)
        var reader = TimeOfDayReader(words: question, date: namedDate, isDateWord: isDateWord)
        var time = reader.read()
        // "Yarına kadar" starts now, and several days are answered as a whole.
        if time.part == nil, has("yarina kadar", "yarina dek") { time = AskedTime(part: .span(0, 30), fromNow: true) }
        switch namedDate {
        case .days?: time = AskedTime()
        case .both? where !sharesTime: time = AskedTime()
        default: break
        }
        var date = time.fromNow ? .today : namedDate
        let (province, city, cityPositions) = parseLocation(tokens: tokens)
        // "Yıldırım" and "Şimşek" named as a place, not as lightning ("Bursa Yıldırım hava durumu").
        let stormNames = stormWordNames(tokens: tokens)
        // A city's name is not a word of the question ("Montreal" is not about a "mont").
        let words = tokens.enumerated().filter { !cityPositions.contains($0.offset) && !stormNames.contains($0.offset) }
            .map(\.element)
        let wording = " " + words.joined(separator: " ") + " "
        func asks(_ phrases: String...) -> Bool { phrases.contains { wording.contains(" \($0)") } }
        let (topic, hasTopic) = resolveTopic(tokens: words, date: date, namesCity: city != nil, has: asks)
        if date == nil, time.part == nil, topic != .longRange, !topic.isSmallTalk {
            date = parsePeriod(question, topic: topic) ?? daysToCome(question)
        }
        // A name no offline list knows, but that is written like a place ("Kadıköy'de hava nasıl?").
        let mention = province == nil && city == nil
            ? placeMention(in: text, topic: topic, stormNames: Set(stormNames.map { tokens[$0] })) : nil
        let followUpMarker = tokens.first.map { ["peki", "ya", "o", "bir", "ayrica"].contains($0) } ?? false
        // A name that is only a guess may turn out to be no place at all: it does not end a follow-up.
        let namesPlace = province != nil || city != nil || (mention != nil && mention?.isGuess == false)
        // Hours counted from now name no day: "Ankara'da yağmur var mı?" → "3 saat içinde yağar mı?" is about Ankara.
        let namesNoDay = date == nil || (namedDate == nil && (time.fromNow || date == daysToCome(question)))
        // "Yarın yağmur var mı?" → "Ankara'da?": the same question about another place.
        let isFollowUp = followUpMarker || (namesNoDay && (!namesPlace || !hasTopic))
        return WeatherIntent(topic: topic, date: date, dayPart: time.part, province: province, namedPlace: city?.place,
                             placeMention: mention?.name, placeMentionIsGuess: mention?.isGuess ?? false,
                             asksWhen: has("ne zaman", "ne vakit", "hangi gun"), later: time.later,
                             isLength: time.isLength, isFollowUp: isFollowUp, hasTopic: hasTopic)
    }

    // MARK: - Recognition

    /// Words that only say *when*, *where* or that it is a question; they carry no topic of their own.
    private static let structureWords: Set<String> = [
        "peki", "ya", "ayrica", "bir", "o", "bu", "su", "an", "ve", "ne", "nasil", "olacak", "olur", "mi", "mu", "var", "yok",
        "kac", "icin", "de", "da", "te", "ta", "saat", "yarin", "yarindan", "bugun", "simdi", "aksam", "sabah", "gece", "ogle",
        "oglen", "ogleden", "aksama", "sabaha", "ogleye", "oglene", "geceye", "sonra", "obur", "gun", "gunu", "gunler", "ertesi", "hafta", "sonu", "sonunda", "haftasonu",
        "haftasonunda", "ayin", "aksami", "sabahi", "gecesi", "haftaya", "gelecek", "onumuzdeki", "kacta", "zaman", "vakit", "hangi", "kadar", "dek",
        "once", "itibaren", "arasi", "arasinda", "baslar", "baslayacak", "biter", "bitecek",
        "saatte", "saatlik", "dakika", "dakikada", "dk", "icinde", "icerisinde", "boyunca"]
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
        // "Kaçta?", "Ne zaman?" after an answer about rain.
        if bare, has("kacta", "ne zaman", "ne vakit", "hangi gun") { return (.rainTiming, false) }
        return bare ? (.overview, false) : (.unknown, true)
    }

    func isStructural(_ token: String) -> Bool {
        if Self.structureWords.contains(token) || token.first?.isNumber == true || QuestionWords.isNumber(token) || month(of: token) != nil { return true }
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

    /// A day on its own: "yarın", "cumartesi".
    private func isDateWord(_ token: String) -> Bool { parseDay([token]) != nil }

    /// A day or a part of it.
    func isDayWord(_ token: String) -> Bool { isDateWord(token) || TimeOfDayReader.isPartWord(token) }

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

    /// The day of the clause that asks: "Cuma pikniğe gideceğiz, yarın hava nasıl?" is about tomorrow. A day of a plan
    /// counts when the question has none, two of them are a trip: "Cuma gidiyorum, pazar dönüyorum, hava nasıl?".
    /// `sharesTime`: of two days, whether the time in the question is that of both ("cumartesi ve pazar akşamı").
    private func parseDate(_ question: QuestionWords) -> (date: DateReference?, sharesTime: Bool) {
        let words = question.withEndingsJoined()
        var dated: [(date: DateReference, asks: Bool, isPlan: Bool, isOthers: Bool, isChoice: Bool, words: [String])] = []
        var sharesTime = true
        for clause in words.clauses {
            let tokens = clause.filter { i in
                let next = words.token(i + 1) ?? ""
                switch words.tokens[i] {
                // "Bugünden sıcak mı yarın?", "bugün gibi mi yarın?": what it is compared with.
                case "bugunden": return ["itibaren", "sonra"].contains(next)
                case "bugun", "bugunku": return next != "gibi"
                case "bugune": return next != "gore"
                // "Pazartesiden beri yağıyor": since when.
                default: return !next.hasPrefix("beri")
                }
            }.map { words.tokens[$0] }
            let two = parseTwoDays(tokens)
            guard let date = parseDays(tokens) ?? two?.date ?? parseDay(tokens) else { continue }
            if let two, two.date == date { sharesTime = two.sharesTime }
            let end = clause.upperBound - 1, last = words.token(end - 1) ?? ""
            let isChoice = clause.count > 1 && words.isQuestion(end) && (isDayWord(last) || last.first?.isNumber == true
                || month(of: last) != nil || ["gun", "gunu", "sonu", "haftasonu"].contains(last))
            dated.append((date, words.asks(clause), words.isPlan(end), words.isPlanOfOthers(end), isChoice, tokens))
        }
        // "Cuma mı cumartesi mi yağacak?"
        let choices = dated.filter(\.isChoice)
        if let first = choices.first, let last = choices.last, first.date != last.date {
            guard choices.count == 2 else { return (.days(from: DayBound(first.date), to: DayBound(last.date)), true) }
            return (.both(first.date, last.date), isTimeShared(first.words, last.words))
        }
        return (askedDate(dated.map { ($0.date, $0.asks, $0.isPlan, $0.isOthers, $0.words) }), sharesTime)
    }

    private func askedDate(_ dated: [(date: DateReference, asks: Bool, isPlan: Bool, isOthers: Bool, words: [String])]) -> DateReference? {
        if let asked = dated.last(where: \.asks) { return asked.date }
        let plans = dated.filter(\.isPlan)
        if let first = plans.first, let last = plans.last, first.date != last.date {
            // "Cuma akşam arkadaşlar geliyor, cumartesi pikniğe gideceğiz": two plans, no trip.
            if first.isOthers, !last.isOthers { return last.date }
            // "Bu akşam çıkıyorum, yarın sabah döneceğim": the hours of one night, which the reader of the time tells.
            if first.date == .today, first.words.contains(where: TimeOfDayReader.isLateWord), last.date == .tomorrow,
               last.words.contains(where: { TimeOfDayReader.isPartWord($0) || $0.first?.isNumber == true }) { return .tomorrow }
            return .days(from: DayBound(first.date), to: DayBound(last.date))
        }
        return dated.last?.date
    }

    /// "Cumaya kadar", "perşembeden sonra", "cuma ile pazar arası".
    private func parseDays(_ tokens: [String]) -> DateReference? {
        func isAblative(_ token: String) -> Bool { token.hasSuffix("dan") || token.hasSuffix("den") || token.hasSuffix("tan") || token.hasSuffix("ten") }
        /// The day whose last word is at `end`, and its first word: "26 aralığa", "cuma akşamına", but not "yarın akşama".
        func day(endingAt end: Int) -> (date: DateReference, start: Int)? {
            let before = end > 0 ? tokens[end - 1] : ""
            // "13 Kasım'dan 15'ine kadar"
            if let number = dayNumber(tokens[end]), QuestionWords.possessiveEndings.contains(number.ending),
               before != "ayin", month(of: before)?.genitive != true, !TimeOfDayReader.isPartWord(before) {
                return (.calendarDay(month: nil, day: number.day), end)
            }
            for start in stride(from: end, through: max(0, end - 2), by: -1) {
                guard let date = parseDay(Array(tokens[start...end])) else { continue }
                // "haftaya cumaya", "gelecek hafta cumaya"
                if case .weekday(let named) = date {
                    for wider in [start - 1, start - 2] where wider >= 0 && parseDay(Array(tokens[wider...end])) == .weekdayNextWeek(named) {
                        return (.weekdayNextWeek(named), wider)
                    }
                }
                let last = tokens[end]
                let isWhole = start == end || parseDay(Array(tokens[start..<end])) != date || last.hasPrefix("gun")
                    || (TimeOfDayReader.isPartWord(last) && ["ina", "ine", "indan", "inden"].contains { last.hasSuffix($0) })
                return isWhole ? (date, start) : nil
            }
            return nil
        }
        /// Before the time said with a day: "cuma akşam 10dan" ends at "cuma".
        func dayEnd(before end: Int) -> Int {
            var last = end
            while last >= 0, TimeOfDayReader.isPartWord(tokens[last]) || tokens[last].first?.isNumber == true || tokens[last] == "saat" { last -= 1 }
            return last
        }
        if let days = parseMonthDays(tokens) { return days }
        for i in tokens.indices.dropFirst() {
            let token = tokens[i], before = tokens[i - 1]
            // "Cuma akşam 10'dan pazar sabah 10'a kadar"; the hours of one night are told by the reader of the time.
            let last = dayEnd(before: i - 1)
            if ["kadar", "dek"].contains(token), last > 0, last < i - 1, let to = day(endingAt: last), to.start > 0, isAblative(tokens[to.start - 1]) {
                let first = dayEnd(before: to.start - 1)
                // "bu akşam 10dan"
                if let from = first < 0 ? nil : day(endingAt: first) ?? day(endingAt: first + 1), from.date != to.date {
                    if !isDayAfter(from.date, to.date) { return .days(from: DayBound(from.date), to: DayBound(to.date)) }
                    if from.date != .today { return from.date }
                }
            }
            let isUntil = ["kadar", "dek"].contains(token) && "ae".contains(before.last!) && !Self.weekdayNames.contains(before)
            let isBefore = token.hasPrefix("once") && isAblative(before)
            if isUntil || isBefore, let to = day(endingAt: i - 1), to.date != .today, to.date != .tomorrow {
                let from = to.start > 0 && isAblative(tokens[to.start - 1]) ? day(endingAt: to.start - 1) : nil
                return .days(from: from.map { DayBound($0.date) }, to: DayBound(to.date, isIncluded: isUntil && to.date != .weekend))
            }
            // "Cumadan pazartesiye"
            if let last = token.last, "ae".contains(last), i + 1 == tokens.count || !["kadar", "dek"].contains(tokens[i + 1]), let to = day(endingAt: i),
               to.start > 0, isAblative(tokens[to.start - 1]), let from = day(endingAt: to.start - 1), from.date != to.date {
                return .days(from: DayBound(from.date), to: DayBound(to.date))
            }
            // "Bu öğleden sonra" and "bu akşamdan sonra" are hours of today.
            if token.hasPrefix("sonra") || token == "itibaren", isAblative(before), let from = day(endingAt: i - 1),
               !before.hasPrefix("geceyarisi"),
               token == "itibaren" || (from.date != .tomorrow && (from.date != .today || before.hasPrefix("bugun") || before.hasPrefix("gece"))) {
                return .days(from: DayBound(from.date, isIncluded: token == "itibaren"), to: nil)
            }
            if token == "arasi" || token.hasPrefix("arasin"), let to = day(endingAt: i - 1), to.start > 0 {
                let isJoined = ["ile", "ve", "la", "le"].contains(tokens[to.start - 1])
                if to.start > (isJoined ? 1 : 0), let from = day(endingAt: to.start - (isJoined ? 2 : 1)), from.date != to.date {
                    return .days(from: DayBound(from.date), to: DayBound(to.date))
                }
            }
        }
        return nil
    }

    /// "13-15 Kasım", "13 ile 15 Kasım arası", "ayın 13'ünden 15'ine kadar", "13'ü ile 15'i arası".
    private func parseMonthDays(_ tokens: [String]) -> DateReference? {
        for i in tokens.indices where i == 0 || tokens[i - 1] != "saat" {
            let joining = i + 1 < tokens.count && ["ile", "ve", "veya"].contains(tokens[i + 1]) ? tokens[i + 1] : nil
            let next = joining == nil ? i + 1 : i + 2
            guard next < tokens.count, let first = dayNumber(tokens[i]), let last = dayNumber(tokens[next]), first.day < last.day else { continue }
            let named = i > 0 ? month(of: tokens[i - 1]) : nil
            let following = next + 1 < tokens.count ? month(of: tokens[next + 1]) : nil
            let month: Int?
            if let following, last.day <= Self.monthLengths[following.number - 1] {
                month = following.number
            } else if !last.ending.isEmpty, !first.ending.isEmpty || (i > 0 && tokens[i - 1] == "ayin") {
                month = named?.genitive == true ? named?.number : nil
            } else { continue }
            // "13, 14 ve 15 Kasım"
            var earliest = first.day, k = i - 1
            while k >= 0 {
                if ["ve", "veya"].contains(tokens[k]) { k -= 1 }
                guard k >= 0, let earlier = dayNumber(tokens[k]), earlier.ending == first.ending, earlier.day < earliest, k == 0 || tokens[k - 1] != "saat" else { break }
                earliest = earlier.day
                k -= 1
            }
            let from = DateReference.calendarDay(month: month, day: earliest), to = DateReference.calendarDay(month: month, day: last.day)
            // "13 ve 15 Kasım" leaves out the 14th.
            if let joining, joining != "ile", earliest == first.day, !tokens.contains(where: { $0.hasPrefix("aras") }) { return .both(from, to) }
            return .days(from: DayBound(from), to: DayBound(to))
        }
        return nil
    }

    /// "Bugün ve yarın", "bu akşam ve yarın", "cumartesi pazar". Nil when it is one stretch of hours ("yarın akşam ve cuma sabah").
    private func parseTwoDays(_ tokens: [String]) -> (date: DateReference, sharesTime: Bool)? {
        /// With the time said after the day: "yarın akşam", "cuma saat 8de".
        func day(endingAt end: Int) -> (date: DateReference, start: Int)? {
            guard end >= 0 else { return nil }
            for start in stride(from: end, through: max(0, end - 3), by: -1) {
                guard isStructural(tokens[start]) || isDayWord(tokens[start]) else { return nil }
                guard let date = parseDay(Array(tokens[start...end])) else { continue }
                // "haftaya cuma"
                if case .weekday(let named) = date {
                    for wider in [start - 1, start - 2] where wider >= 0 && parseDay(Array(tokens[wider...end])) == .weekdayNextWeek(named) {
                        return (.weekdayNextWeek(named), wider)
                    }
                }
                return (date, start)
            }
            return nil
        }
        func day(startingAt start: Int) -> (date: DateReference, end: Int)? {
            for end in start..<min(start + 2, tokens.count) {
                if let date = parseDay(Array(tokens[start...end])) { return (date, end) }
            }
            return nil
        }
        for i in tokens.indices.dropFirst() {
            let isOr = tokens[i] == "ya" && i + 1 < tokens.count && tokens[i + 1] == "da"
            let isJoined = isOr || ["ve", "veya", "ile", "yada"].contains(tokens[i])
            let next = isOr ? i + 2 : isJoined ? i + 1 : i
            guard next < tokens.count, let first = day(endingAt: i - 1), let (following, end) = day(startingAt: next), first.date != following else { continue }
            var second = following
            if case .weekdayNextWeek = first.date, case .weekday(let named) = second { second = .weekdayNextWeek(named) }
            if !isJoined {
                // "13 Kasım - 15 Kasım"
                if case .calendarDay = first.date, case .calendarDay = second { return (.days(from: DayBound(first.date), to: DayBound(second)), true) }
                switch first.date {
                case .weekday where first.start == i - 1, .weekdayNextWeek: if !isDayAfter(first.date, second) { continue }
                default: continue
                }
            }
            // "Yarın, cuma ve cumartesi"
            var earliest = first
            while let earlier = day(endingAt: earliest.start - 1), earlier.date != earliest.date { earliest = earlier }
            // "Cuma cumartesi pazar", "cuma, cumartesi ve pazar"
            var latest = second, last = end
            while last + 1 < tokens.count {
                let k = ["ve", "veya"].contains(tokens[last + 1]) ? last + 2 : last + 1
                guard k < tokens.count, isDateWord(tokens[k]) || tokens[k] == "obur", let later = day(startingAt: k), later.date != latest else { break }
                (latest, last) = later
            }
            if earliest.start < first.start || latest != second { return (.days(from: DayBound(earliest.date), to: DayBound(latest)), true) }
            // "Cuma gecesi cumartesi sabahı": the night is the Friday's.
            var own = Array(tokens[first.start..<i]), others = Array(tokens[next...])
            while !isJoined, others.count > 1, TimeOfDayReader.isPartWord(others[0]) { own.append(others.removeFirst()) }
            if isDayAfter(first.date, second), own.contains(where: TimeOfDayReader.isLateWord),
               let part = others.lazy.compactMap(TimeOfDayReader.stem(ofPart:)).first, part != "gece",
               !own.contains(where: { TimeOfDayReader.stem(ofPart: $0) == part }) { return first.date == .today ? nil : (first.date, true) }
            return (.both(first.date, second), isTimeShared(own, others))
        }
        return nil
    }

    /// The words about one day and those about the next: "cumartesi ve pazar akşamı" is about both evenings, "bu akşam ve
    /// yarın" and "cuma sabah mı cumartesi akşam mı" have no time in common.
    private func isTimeShared(_ first: [String], _ second: [String]) -> Bool {
        let one = first.lazy.compactMap(TimeOfDayReader.stem(ofPart:)).first, other = second.lazy.compactMap(TimeOfDayReader.stem(ofPart:)).first
        guard let one else { return true }
        if let other { return one == other }
        // "Akşam cuma mı cumartesi mi yağar?"
        let isSaidFirst = first.firstIndex(where: TimeOfDayReader.isPartWord).map { $0 < (first.firstIndex(where: isDateWord) ?? 0) } ?? false
        return isSaidFirst
    }

    /// The second day right after the first; the one after "yarın" is taken for it when today is not known.
    private func isDayAfter(_ first: DateReference, _ second: DateReference) -> Bool {
        switch (first, second) {
        case (.today, .tomorrow), (.tomorrow, .inDays(2)): return true
        case (.tomorrow, .weekday(let other)): return weekday.map { other == ($0 + 1) % 7 + 1 } ?? true
        case (.weekday(let one), .weekday(let other)), (.weekdayNextWeek(let one), .weekdayNextWeek(let other)): return other == one % 7 + 1
        default: return false
        }
    }

    /// "Önümüzdeki 48 saat"; up to a day it is told by the hour.
    private func daysToCome(_ words: QuestionWords) -> DateReference? {
        let tokens = words.tokens
        guard !tokens.indices.contains(where: words.isPast) else { return nil }
        for i in tokens.indices where words.isToCome(i, "saat") {
            guard let count = QuestionWords.count(tokens, endingAt: i - 1), (25...1000).contains(count) else { continue }
            return .days(from: nil, to: DayBound(.inDays(hour.map { ($0 + count) / 24 } ?? (count + 23) / 24)))
        }
        return nil
    }

    /// "Bu hafta", "gelecek hafta", "önümüzdeki 3 gün": the days of a question that is not the long-range report's.
    private func parsePeriod(_ words: QuestionWords, topic: WeatherTopic) -> DateReference? {
        let tokens = words.tokens
        for (i, token) in tokens.enumerated() {
            let before = i > 0 ? tokens[i - 1] : "", next = i + 1 < tokens.count ? tokens[i + 1] : ""
            let isToCome = ["gelecek", "onumuzdeki"].contains(before)
            if token == "haftaya", ["kadar", "dek"].contains(next) {
                return QuestionWords.count(tokens, endingAt: i - 1) == nil ? .days(from: nil, to: DayBound(.inDays(7))) : nil
            }
            if token == "haftaya" || (token.hasPrefix("hafta") && isToCome) {
                return .days(from: DayBound(.weekdayNextWeek(2)), to: DayBound(.weekdayNextWeek(1)))
            }
            if token.hasPrefix("gun"), let count = QuestionWords.count(tokens, endingAt: i - 1), (1...14).contains(count),
               ["boyunca", "icinde"].contains(next) || (i > 1 && ["gelecek", "onumuzdeki"].contains(tokens[i - 2])) {
                return .days(from: nil, to: DayBound(.inDays(count)))
            }
            // Snow, sun, hail and thunder are looked for in all the days of the forecast when none is named.
            if topic.looksAheadWhenUndated { continue }
            if token.hasPrefix("hafta"), ["bu", "tum", "butun"].contains(before) || next == "boyunca" || next == "ici" || token == "haftalik" {
                return .days(from: nil, to: DayBound(.weekday(next == "ici" ? 6 : 1)))
            }
            if token.hasPrefix("gunler"), isToCome { return .days(from: nil, to: DayBound(.inDays(6))) }
        }
        return nil
    }

    private func parseDay(_ tokens: [String]) -> DateReference? {
        let joined = " " + tokens.joined(separator: " ") + " "
        func has(_ phrases: String...) -> Bool { phrases.contains { joined.contains(" \($0)") } }
        // A date wins over any other word: "26 Aralık Salı akşamı" is the 26th, whatever day of the week that is.
        if let date = parseCalendarDay(tokens: tokens) { return date }
        if has("haftaya bugun") { return .inDays(7) }
        if has("yarindan sonra", "obur gun", "ertesi gun") { return .inDays(2) }
        if has("hafta sonu", "haftasonu", "hafta sonunda", "haftasonunda") { return .weekend }
        if has("yarin") { return .tomorrow }
        if has("bugun", "bu aksam", "bu sabah", "bu gece", "simdi", "su an", "bu ogle") { return .today }
        let weekdays = ["pazar": 1, "pazartesi": 2, "sali": 3, "carsamba": 4, "persembe": 5, "cuma": 6, "cumartesi": 7]
        for (i, token) in tokens.enumerated() {
            // Longest match first so "pazartesi" isn't read as "pazar", "cumartesi" not as "cuma".
            for (name, day) in weekdays.sorted(by: { $0.key.count > $1.key.count }) where token.hasPrefix(name) {
                let before = i > 0 ? tokens[i - 1] : "", twoBefore = i > 1 ? tokens[i - 2] : ""
                let isNextWeeks = ["haftaya", "obur", "sonraki"].contains(before)
                    || (before == "hafta" && ["gelecek", "onumuzdeki", "obur", "sonraki"].contains(twoBefore))
                    || (["gelecek", "onumuzdeki"].contains(before) && day == weekday)
                return isNextWeeks ? .weekdayNextWeek(day) : .weekday(day)
            }
        }
        for i in tokens.indices.dropFirst() where tokens[i].hasPrefix("gun") || tokens[i] == "hafta" {
            if let n = QuestionWords.count(tokens, endingAt: i - 1), (1...60).contains(n), tokens.contains(where: { $0.hasPrefix("sonra") }) {
                return .inDays(tokens[i] == "hafta" ? n * 7 : n)
            }
        }
        return nil
    }

    /// "Haftaya cuma": one day, not the week.
    private func isInNextWeek(_ date: DateReference?) -> Bool {
        if case .weekdayNextWeek? = date { return true }
        return date == .inDays(7)
    }

    // MARK: - Calendar date

    private static let monthStems = ["ocak", "subat", "mart", "nisan", "mayis", "haziran", "temmuz", "agustos", "eylul",
                                     "ekim", "kasim", "aralik"]
    private static let monthLengths = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    /// Case endings of a month name. Exact endings, so "aralıklı yağış" and "saat 12 aralığında" are not dates.
    private static let monthSuffixes: Set<String> = ["", "ta", "te", "da", "de", "a", "e", "ya", "ye", "i", "u", "in", "un",
                                                     "taki", "teki", "daki", "deki", "dan", "den", "tan", "ten"]
    /// "3'ü", "26'sında", "9'unda" (apostrophes are already gone).
    private static let dayEndings = QuestionWords.possessiveEndings.union(["", "i", "u", "si", "su"])

    /// "Cumartesiyi pazara bağlayan gece" is Saturday's; "öbürgün" and "öbürsü gün" are two words like "öbür gün"; "2,5 saat"
    /// is "2 buçuk saat".
    private static func withDaysReadAsOne(_ text: String) -> String {
        text.replacingOccurrences(of: "\\bobur(su)? ?gun", with: "obur gun", options: .regularExpression)
            .replacingOccurrences(of: "\\b([a-z]+?)y?[iu] ([0-9]+ )?[a-z]+ baglayan gece", with: "$1 gece", options: .regularExpression)
            .replacingOccurrences(of: "(?<![0-9.,:/])([0-9]{1,2})[.,]5(?= ?(saat|yas|kilo|km))", with: "$1 bucuk", options: .regularExpression)
    }

    /// "13.11'de", "14/11" and "15.11.2026" are days, read with the name of their month; "18.10'da" and "14.05'te" are
    /// times, as trains leave at ten past. "8.20'de" is read by its quarter: the forecast goes by the hour.
    private static func withDatesAndTimesRead(_ text: String) -> String {
        guard text.range(of: "[0-9][.:/][0-9]", options: .regularExpression) != nil else { return text }
        var text = text
        // "Yarın 15.08'de trenim var", "cuma 14.12'de otobüsüm var"
        let isDayNamed = text.range(of: "\\b(yarin|bugun|obur gun|bu (aksam|gece|sabah)|(\(weekdayNames.joined(separator: "|")))\\b.*\\b(tren|otobus|ucag|vapur))",
                                    options: .regularExpression) != nil
        for (i, name) in monthStems.enumerated() {
            let month = i + 1, twoDigits = month < 10 ? "0\(month)" : "\(month)"
            let alone = month == 5 || month == 10 || isDayNamed ? "(?!)" : "(?<!saat |aksam |sabah |gece |oglen )"
            let pattern = "(?<![0-9.:/])(?:([0-9]{1,2})(?:/0?\(month)(?:/[0-9]{2,4})?|[.]0?\(month)[.][0-9]{4})"
                + "|\(alone)(1[3-9]|2[0-9]|3[01])[.]\(twoDigits))(?![.:/]?[0-9])"
            text = text.replacingOccurrences(of: pattern, with: "$1$2 \(name)", options: .regularExpression)
        }
        let hour = "(?<![0-9.:/])([01]?[0-9]|2[0-3])[.:]", end = "(?![.:/]?[0-9]| ?derece)"
        return text
            .replacingOccurrences(of: hour + "(?:0[1-9]|1[0-46-9]|2[0-9])" + end, with: "$1.15", options: .regularExpression)
            .replacingOccurrences(of: hour + "(?:3[1-9]|4[0-46-9]|5[0-9])" + end, with: "$1.45", options: .regularExpression)
    }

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

    private func dayNumber(_ token: String) -> (day: Int, ending: String)? {
        let digits = token.prefix { $0.isNumber }
        let ending = String(token.dropFirst(digits.count))
        guard let day = Int(digits), (1...31).contains(day), Self.dayEndings.contains(ending) else { return nil }
        return (day, ending)
    }

    /// "26 Aralık", "Aralığın 26'sında", "ayın 3'ünde".
    private func parseCalendarDay(tokens: [String]) -> DateReference? {
        for (previous, token) in zip(tokens, tokens.dropFirst()) {
            if let month = month(of: token), let number = dayNumber(previous),
               number.day <= Self.monthLengths[month.number - 1] {
                return .calendarDay(month: month.number, day: number.day)
            }
            guard let number = dayNumber(token) else { continue }
            if previous == "ayin" && !number.ending.isEmpty { return .calendarDay(month: nil, day: number.day) }
            if let month = month(of: previous), month.genitive || !number.ending.isEmpty,
               number.day <= Self.monthLengths[month.number - 1] {
                return .calendarDay(month: month.number, day: number.day)
            }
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
    /// Said in passing too: "Güneş var ama kaç derece?" asks about something else.
    private static let sunnyRemarks = ["gunes var", "gunes ol", "gunes gor"]

    private func parseTopic(date: DateReference?, has: (String...) -> Bool) -> WeatherTopic? {
        // Explicit phrases only: "Önümüzdeki günlerde yağmur var mı?" is still a rain question.
        if has("detayli hava analiz", "detayli analiz", "uzun vadeli", "uzun vade", "onumuzdeki gunlerde hava") {
            return .longRange
        }
        // Hail and thunder: told apart below. For the questions that pass them by, they are rain.
        // "yildirim"/"simsek" as whole words only: "Yıldırım'da" is a district of Bursa, "Şimşek'te" a surname.
        let stormWords = has("dolu ", "simsek ", "simsekler", "yildirim ", "yildirimlar", "gok gurult", "gok gurl")
        let rainWords = has("yagmur", "yagis", "yagacak", "yagar", "islan", "saganak", "kar ", "kar yag") || stormWords
        let ends = has("duracak", "dinecek", "biter", "bitecek", "kesilecek", "durur", "dinmesi", "sona erecek", "sona erer")
        // Of the rain only: "Güneşli hava ne kadar sürecek?", "Kar ne kadar sürecek?" are about the sun and the snow.
        let rainEnds = ends || has("kesilir", "diner ", "diniyor", "surer", "surecek")
        let clothingWords = has("giy", "kiyafet", "mont", "ceket", "kazak", "sweatshirt", "hirka", "mont yeter",
                                "usur", "usuyec", "bunalt", "terle")
        let goingOut = has("disari", "cikabilir", "yuruyus", "piknik", "piknig", "kosuya", "kosu yap", "kosmak", "bisiklet",
                           "spor ", "gezmek", "gezi", "kamp ", "kampa ", "mangal", "denize", "sahil", "bahce")
        // Sun and clear sky ("Ne zaman güneşli günler olacak?"), first of all: "yağmursuz" would be taken for rain.
        // Not when it asks about rain, going out, what to wear, an umbrella, or sunrise and sunset.
        let otherTopic = has("derece", "sicak", "soguk", "serin", "ruzgar", "firtina", "uv", "sis ", "sisli", "hissed", "nem ")
        if !ends, !clothingWords, !goingOut, !rainWords || has("yagmursuz"),
           !has("semsiye", "krem", "kacta", "saat kac", "dogacak", "batacak", "dogar", "batar", "dogum", "batim"),
           Self.sunnyPhrases.contains(where: { has($0) }) || (!otherTopic && Self.sunnyRemarks.contains(where: { has($0) })) { return .sunny }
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
        if rainWords && !(snowFocus && !ends)
            && (rainEnds || stormEnds || has("kacta", "ne zaman", "hangi gun", "saat kac", "ne vakit", "baslayacak", "baslar")) { return .rainTiming }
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
        if has("sis ", "sisli") { return .fog }
        if has("hissedil", "hissedecek", "hissettir", "hissi") { return .feelsLike }
        if has("nem") { return .humidity }
        if has("derece", "sicaklik", "soguk", "sicak", "serin", "isi") { return .temperature }
        if has("gidece", "gidiyor", "gitmek", "gitcem", "yolcu", "yola cik", "seyahat", "tatil", "ziyaret") { return .travel }
        // Last, so a question about rain this week stays a rain question. Pressure is only in that report.
        if date != .weekend, !isInNextWeek(date), has("bu hafta", "haftalik", "hafta boyunca", "onumuzdeki hafta", "haftaya", "gelecek hafta",
                                 "onumuzdeki gunler", "haftanin hava", "3 gunluk", "5 gunluk", "7 gunluk", "10 gunluk", "14 gunluk",
                                 "30 gunluk", "basinc") { return .longRange }
        return nil
    }
}
