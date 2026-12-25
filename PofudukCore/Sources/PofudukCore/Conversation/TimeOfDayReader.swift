import Foundation

/// The time of day in a question. `fromTonight`: "yarın sabaha kadar" starts tonight, so the day asked about is today.
/// `isSpan`: it said from when or until when ("akşama kadar"), so the part asked about before does not go on.
struct AskedTime {
    var part: DayPart?
    var fromTonight = false
    var isSpan = false
    /// What is meant instead once it is over; nil when it is tied to today ("bu sabah") or asks about the past.
    var later: LaterTime?
}

/// Reads the part of the day or the clock hour a question asks about, from its normalized words. A part word moves the
/// hour it belongs to ("akşam saat 8de" is 20.00, "saat 6da sabah koşusu" 06.00) and no other one ("bu akşam yola
/// çıkıyorum, yarın saat 9da"). Greetings and since when it has been raining name no time asked about; a range that is
/// more than one part is answered from the whole day, which tells the hours, or from the night when it runs into it.
struct TimeOfDayReader {
    private enum Part {
        case morning, noon, afternoon, evening, night, dawn

        var isLate: Bool { self == .evening || self == .night }
    }

    private let tokens: [String]
    private let date: DateReference?
    private let isDateWord: (String) -> Bool
    /// Words that name no time asked about.
    private var ignored: [Bool]
    /// "8'i 10 geçe" without "saat": the 8 is an hour.
    private var hoursPast: Set<Int> = []
    /// "sabaha kadar", "sabaha karşı".
    private var towardsMorning = false
    /// The evening or the night of the named day was said with it: "yarın gece sabaha kadar".
    private var nightOfTheDay = false
    private var isSpan = false
    /// Where "akşama kadar" or "saat 5ten sonra" is said: the hour of an earlier clause is not asked about.
    private var spanEnd: Int?
    /// The word of the time that was chosen.
    private var chosen: Int?
    private var isBareHour = false
    /// "Sabah 6ya kadar".
    private var endsInMorning = false

    init(tokens: [String], date: DateReference?, isDateWord: @escaping (String) -> Bool) {
        self.tokens = tokens
        self.date = date
        self.isDateWord = isDateWord
        ignored = Array(repeating: false, count: tokens.count)
    }

    mutating func read() -> AskedTime {
        var time = find()
        time.isSpan = isSpan
        time.later = later(than: time)
        return time
    }

    private func later(than time: AskedTime) -> LaterTime? {
        // "Sabah yağmur yağdı mı?", "Yağmur yağdı mı sabah?", but not "Dün yağdı, sabah da yağar mı?".
        let asksAboutPast = tokens.indices.contains { i in
            isPastVerb(tokens[i]) && (chosen.map { i > $0 || $0 == tokens.count - 1 } ?? true || isQuestion(i + 1))
        }
        guard !asksAboutPast else { return nil }
        let isTiedToToday = tokens.contains { $0.hasPrefix("bugun") } || zip(tokens, tokens.dropFirst()).contains { $0 == "bu" && $1.hasPrefix("sabah") }
        if isBareHour { return isTiedToToday ? .evening : .eveningOrTomorrow }
        guard !isTiedToToday else { return nil }
        if let part = time.part { return part.hours.upperBound < 12 ? .tomorrow : nil }
        // "Sabah 9dan akşam 6ya kadar", "Sabah çıkıp akşam döneceğim".
        guard isSpan, let first = tokens.indices.first(where: { Self.isPartWord(tokens[$0]) }), tokens[first].hasPrefix("sabah"), tokens[first] != "sabaha",
              !Self.greetingWords.contains(token(first - 1) ?? ""), !tokens.contains("beri"), !tokens.contains("beridir") else { return nil }
        return endsInMorning ? .tonight : .tomorrow
    }

    private mutating func find() -> AskedTime {
        greetings()
        minutesPast()
        spans()
        let between = tokens.indices.dropFirst().first { i in
            (tokens[i] == "arasi" || tokens[i].hasPrefix("arasin"))
                && (startsWithDigit(tokens[i - 1]) || Self.isPartWord(tokens[i - 1]) || tokens[i - 1].hasPrefix("saat"))
        }
        if let between {
            isSpan = true
            endBeforeMidnight(between - 1)
        }
        earlierClauses()
        if between == nil, let i = tokens.indices.first(where: { isClockHour($0) }) {
            // "Sabah 8de çıkacağım, akşam 6da döneceğim": the whole day, as for two parts of it.
            if let last = tokens.indices.last(where: { part($0) != nil || isClockHour($0) }), last > i, (i..<last).contains(where: endsClause) {
                isSpan = true
                return AskedTime(part: nil)
            }
            chosen = i
            return AskedTime(part: clockHour(i))
        }
        if towardsMorning {
            if nightOfTheDay || date == nil || date == .today { return AskedTime(part: .night) }
            return date == .tomorrow ? AskedTime(part: .night, fromTonight: true) : AskedTime(part: nil)
        }
        let places = tokens.indices.filter { part($0) != nil }
        chosen = places.last
        let named = places.compactMap { part($0) }
        let parts = Set(named)
        if isSpan, parts.count > 1, let first = named.first, let last = named.last {
            // "akşam 10 ile gece 2 arası", "gece 12 ile sabah 6 arası": the night; anything else is most of the day.
            return AskedTime(part: first.isLate && (last.isLate || last == .morning) ? .night : nil)
        }
        // "Sabah ve akşam yağmur var mı?", "Sabah çıkıp akşam döneceğim, yağmur var mı?": the whole day tells both.
        if parts.count > 1 {
            let areInTwoClauses = (places[0]..<places[places.count - 1]).contains(where: endsClause)
            if areInTwoClauses || !parts.allSatisfy(\.isLate) {
                isSpan = true
                return AskedTime(part: areInTwoClauses && named[0].isLate && named[named.count - 1] == .morning ? .night : nil)
            }
        }
        if parts.contains(.afternoon) { return AskedTime(part: .afternoon) }
        if parts.contains(.noon) { return AskedTime(part: .noon) }
        if parts.contains(.morning) { return AskedTime(part: .morning) }
        if parts.contains(.evening) { return AskedTime(part: .evening) }
        if parts.contains(.night) { return AskedTime(part: .night) }
        return AskedTime(part: nil)
    }

    private func token(_ i: Int) -> String? { tokens.indices.contains(i) ? tokens[i] : nil }

    // MARK: - What is not asked about

    /// "İyi akşamlar, yarın hava nasıl?"
    private mutating func greetings() {
        for i in tokens.indices.dropFirst() where Self.greetingWords.contains(tokens[i - 1]) {
            if Self.isPartWord(tokens[i]), tokens[i].hasSuffix("lar") || tokens[i].hasSuffix("ler") { ignored[i] = true }
        }
    }

    /// "8'i 10 geçe", "8'i çeyrek geçe": written like "gece" after normalizing. "Ayın 3'ü gece" has no minutes.
    private mutating func minutesPast() {
        for i in tokens.indices where tokens[i] == "gece" {
            var k = i - 1
            while k >= 0, Self.minuteWords.contains(tokens[k]) || tokens[k].allSatisfy(\.isNumber) { k -= 1 }
            guard k >= 0, k < i - 1, let hour = number(tokens[k]), Self.accusativeEndings.contains(hour.ending) else { continue }
            for j in (k + 1)...i { ignored[j] = true }
            hoursPast.insert(k)
        }
    }

    /// Since when ("sabahtan beri"), until when ("akşama kadar") and from when ("saat 5'ten sonra").
    private mutating func spans() {
        for i in tokens.indices.dropFirst() {
            let token = tokens[i]
            let before = tokens[i - 1]
            if token == "beri" || token == "beridir" {
                ignoreTime(endingAt: i - 1)
            } else if token == "yana" && before == "bu" {
                ignoreTime(endingAt: i - 2)
            } else if (token == "karsi" || token == "dogru") && before == "sabaha" {
                towardsMorning = true
                if isNightNamed(before: i - 1) { nightOfTheDay = true }
                ignored[i - 1] = true
            } else if token == "kadar", startsWithDigit(before), isTemperatureVerb(self.token(i + 1)) {
                // "Sıcaklık gece 5e kadar düşer mi?": the 5 is no hour.
                ignored[i - 1] = true
            } else if token == "kadar" || token == "dek" {
                // "sabaha kadar", "akşam 10dan sabah 7ye kadar".
                let isHourOfMorning = startsWithDigit(before) && self.token(i - 2) == "sabah" && Self.isLateWord(tokens[startOfTime(endingAt: i - 1)])
                if before == "sabaha" || isHourOfMorning {
                    towardsMorning = true
                    if isNightNamed(before: isHourOfMorning ? i - 2 : i - 1) { nightOfTheDay = true }
                }
                if startsWithDigit(before), self.token(i - 2) == "sabah" { endsInMorning = true }
                if isMidnight(i - 1) {
                    endAtMidnight(i - 1)
                } else {
                    endSpan(at: i - 1, keepsLateParts: goesOnInTheNight(until: i - 1))
                    endBeforeMidnight(i - 1)
                }
            } else if token.hasPrefix("once"), isMidnight(i - 1) {
                endAtMidnight(i - 1)
            } else if token.hasPrefix("sonra") || token.hasPrefix("once") || token == "itibaren",
                      isAblative(before), !before.hasPrefix("ogle") {
                endSpan(at: i - 1, keepsLateParts: !token.hasPrefix("once"))
            }
        }
    }

    /// "gece yarısına kadar", "gece yarısından önce": the word at `i` is "yarısına".
    private func isMidnight(_ i: Int) -> Bool {
        guard tokens[i].hasPrefix("yarisi"), let before = token(i - 1) else { return false }
        return Self.isNightWord(before)
    }

    private mutating func endAtMidnight(_ i: Int) {
        ignoreTime(endingAt: i - 1, keepsLateParts: true)
        ignored[i - 1] = true
        isSpan = true
    }

    private mutating func endSpan(at end: Int, keepsLateParts: Bool) {
        guard ignoreTime(endingAt: end, keepsLateParts: keepsLateParts) else { return }
        isSpan = true
        spanEnd = end
    }

    /// "akşam 7den gece 12ye", "akşam 8 ile gece 11": the evening, not the night that begins there. `i`: the last hour.
    private mutating func endBeforeMidnight(_ i: Int) {
        guard let hour = number(tokens[i])?.value, (9...12).contains(hour), let word = token(i - 1), Self.isNightWord(word),
              let evening = tokens[..<(i - 1)].lastIndex(where: { $0.hasPrefix("aksam") }) else { return }
        let start = tokens[(evening + 1)..<(i - 1)].compactMap { number($0)?.value }.first ?? 0
        if !(9...12).contains(start) { ignored[i - 1] = true }
    }

    /// "akşam 8den 11e kadar" is in the evening and "gece 2ye kadar" in the night; "akşam 8e kadar" ends there.
    private func goesOnInTheNight(until end: Int) -> Bool {
        let start = startOfTime(endingAt: end)
        guard Self.isLateWord(tokens[start]) else { return false }
        if Self.isNightWord(tokens[start]), let hour = number(tokens[end])?.value, (1...5).contains(hour) { return true }
        return tokens[start..<end].contains { startsWithDigit($0) && isAblative($0) }
    }

    /// Between the day and "sabaha": "yarın gece sabaha kadar", "yarın 22den sabaha kadar".
    private func isNightNamed(before morning: Int) -> Bool {
        if let last = token(morning - 1), startsWithDigit(last), isAblative(last) { return true }
        for k in stride(from: morning - 1, through: 0, by: -1) {
            if Self.isLateWord(tokens[k]), !ignored[k] { return true }
            if isDateWord(tokens[k]) { return false }
        }
        return false
    }

    private func isTemperatureVerb(_ token: String?) -> Bool {
        guard let token else { return false }
        return Self.temperatureVerbs.contains { token.hasPrefix($0) }
            || (token.hasPrefix("cik") && tokens.contains { $0.hasPrefix("sicakl") || $0.hasPrefix("derece") })
    }

    /// The time of an earlier clause is not asked about: "Sabah 8de yağmur yağdı, akşam da yağar mı?" and "Saat 8de maç
    /// var, akşam yağmur yağar mı?" ask about the evening, "Bu akşam yola çıkıyorum, yarın hava nasıl?" about all of
    /// tomorrow, and "Sabah 9da çıkıyorum, akşama kadar yağmur yağar mı?" about the hours until then.
    private mutating func earlierClauses() {
        if let spanEnd {
            let start = startOfTime(endingAt: spanEnd)
            let isOnePart = partEnding(at: start - 1) != nil // "öğleden sonra 3ten sonra"
            let earlier = (0..<start).filter { isClockHour($0) || (!isOnePart && part($0).map { !$0.isLate } == true) }
            for i in earlier { ignored[i] = true }
        }
        let named = tokens.indices.filter { part($0) != nil || isClockHour($0) }
        for (first, next) in zip(named, named.dropFirst()) {
            let between = (first + 1)..<next
            let asksInNext = between.contains(where: endsClause) && !isPlan(next, named)
            if tokens[between].contains(where: isPastVerb) || (part(next) != nil && asksInNext) {
                for i in named where i <= first { ignored[i] = true }
            } else if asksInNext {
                // An hour without its own part may still belong to the one before: "Akşam maç var, saat 8de …".
                for i in named where i <= first && isClockHour(i) { ignored[i] = true }
            }
        }
        for i in named where !ignored[i] {
            guard let day = tokens.indices.first(where: { $0 > i && (isDateWord(tokens[$0]) || Self.otherDayWords.contains(tokens[$0])) }) else { continue }
            if ((i + 1)..<day).contains(where: { isPastVerb(tokens[$0]) || endsClause($0) }) { ignored[i] = true }
        }
    }

    /// "… akşam döneceğim, …": the part at `i` is in a clause that says what happens then, not in the question.
    private func isPlan(_ i: Int, _ named: [Int]) -> Bool {
        let end = named.first { $0 > i && !isClockHour($0) } ?? tokens.count
        return ((i + 1)..<end).contains(where: endsClause)
    }

    /// The time that ends at `end`, with what belongs to it: "akşam saat 8den". `keepsLateParts`: the evening and the
    /// night are not over with that hour ("akşam 8den sonra"). False when there is no time.
    @discardableResult
    private mutating func ignoreTime(endingAt end: Int, keepsLateParts: Bool = false) -> Bool {
        guard let last = token(end), Self.isPartWord(last) || startsWithDigit(last) else { return false }
        for i in startOfTime(endingAt: end)...end where !(keepsLateParts && Self.isLateWord(tokens[i])) { ignored[i] = true }
        return true
    }

    private func startOfTime(endingAt end: Int) -> Int {
        var start = end
        while start > 0, tokens[start - 1] == "saat" || Self.isPartWord(tokens[start - 1]) || startsWithDigit(tokens[start - 1]) {
            start -= 1
        }
        return start
    }

    // MARK: - Parts of the day

    private func part(_ i: Int) -> Part? {
        guard let token = token(i), !ignored[i] else { return nil }
        let next = self.token(i + 1) ?? ""
        if token.hasPrefix("ogle") {
            if token.hasSuffix("den"), next.hasPrefix("sonra") { return .afternoon }
            if token.hasSuffix("den"), next.hasPrefix("once") { return .morning }
            return .noon
        }
        if token.hasPrefix("sabah") { return .morning }
        if token.hasPrefix("aksam") { return .evening }
        return Self.isNightWord(token) ? .night : nil
    }

    /// The part word that ends at `i`: one word, or two ("öğleden sonra").
    private func partEnding(at i: Int) -> Part? {
        if let part = part(i) { return part }
        guard let token = token(i), let before = self.token(i - 1) else { return nil }
        if token == "karsi" || token == "dogru" { return before == "sabaha" ? .dawn : nil }
        if token.hasPrefix("sonra") || token.hasPrefix("once") { return before.hasPrefix("ogle") ? part(i - 1) : nil }
        return nil
    }

    // MARK: - Clock hours

    private func isClockHour(_ i: Int) -> Bool {
        guard let (value, ending) = number(tokens[i]), !ignored[i], (0...24).contains(value) else { return false }
        if hoursPast.contains(i) || token(i - 1) == "saat" { return true }
        let next = token(i + 1) ?? ""
        if isMinutes(next) { return true }
        // "gece 2de", "akşam 8 gibi": the part of the day says that the number is an hour.
        return partEnding(at: i - 1) != nil
            && (Self.hourEndings.contains(ending) || (ending.isEmpty && Self.hourFollowers.contains(next)))
    }

    private func isMinutes(_ token: String) -> Bool {
        guard let minutes = number(token) else { return false }
        return Self.minutes.contains(token.prefix(2)) && Self.minuteEndings.contains(minutes.ending)
    }

    private mutating func clockHour(_ i: Int) -> DayPart {
        let value = number(tokens[i])!.value
        if value == 24 { return .nightHour(0) }
        if value > 12 { return .hour(value) }
        let part = partOfHour(i, value: value)
        // "10.00" and "09.00" are written on a 24-hour clock.
        isBareHour = part == nil && (7...11).contains(value) && !tokens[i].hasPrefix("0") && !(value > 9 && isMinutes(token(i + 1) ?? ""))
        switch part {
        case .morning?: return .hour(value)
        case .noon?, .afternoon?: return .hour((1...6).contains(value) ? value + 12 : value)
        case .evening?: return value % 12 <= 3 ? .nightHour(value % 12) : .hour(value + 12)
        case .night?:
            if DayPart.smallHours.contains(value % 12) { return .nightHour(value % 12) }
            return .hour(value == 6 ? 6 : value + 12)
        case .dawn?: return smallHour(value)
        case nil:
            // "02.00" is written on a 24-hour clock; "saat 5te" is the afternoon's.
            if value == 0 || tokens[i].hasPrefix("0") { return smallHour(value) }
            return .hour(value <= 6 ? value + 12 : value)
        }
    }

    /// An hour on the 24-hour clock: of the coming night when no other day is named.
    private func smallHour(_ value: Int) -> DayPart {
        DayPart.smallHours.contains(value) && (date == nil || date == .today) ? .nightHour(value) : .hour(value)
    }

    /// The part word right before the hour, or an earlier one no other day, hour or finished event separates from it;
    /// otherwise the one right after it. "Bu akşam maç var, saat 10da çarşıya çıkacağım": what the speaker does is
    /// another matter, only a night goes on into it.
    private func partOfHour(_ i: Int, value: Int) -> Part? {
        let after = partAfterHour(i)
        var isOtherClause = false
        for k in stride(from: i - 1, through: 0, by: -1) {
            if let part = partEnding(at: k) {
                let isRightBefore = k == i - 1 || (k == i - 2 && tokens[i - 1] == "saat")
                if isOtherClause {
                    if after != nil { return after }
                    // "Sabah okula gidiyor, saat 3te çıkıyor"; but who has a match in the evening leaves for it at 19.00.
                    if part == .morning, (1...5).contains(value) { return nil }
                    let isEveningHour = part == .evening && (7...9).contains(value)
                    if part != .night, !isEveningHour, tokens[(i + 1)...].contains(where: { Self.firstPersonVerb.matches($0) }) { return nil }
                }
                // Nobody calls these the evening, unless they are said together.
                if part == .evening, (1...3).contains(value), !isRightBefore { return after }
                return part
            }
            if startsWithDigit(tokens[k]) || isDateWord(tokens[k]) || Self.otherDayWords.contains(tokens[k]) || isPastVerb(tokens[k]) { break }
            if endsClause(k) { isOtherClause = true }
        }
        if after == .evening, (1...3).contains(value) { return nil }
        return after ?? laterPart(i, value: value)
    }

    /// "Saat 8de yağmur var mı akşam?"; not "saat 10da çıkıp akşam döneceğim".
    private func laterPart(_ i: Int, value: Int) -> Part? {
        guard let k = tokens.indices.first(where: { $0 > i + 1 && part($0) != nil }), let part = part(k),
              !["da", "de", "mi", "mu"].contains(token(k + 1) ?? ""), !(i..<tokens.count).contains(where: endsClause) else { return nil }
        switch part {
        case .morning: return (4...11).contains(value) ? part : nil
        case .evening: return (4...11).contains(value) ? part : nil
        case .night: return (9...12).contains(value) || (1...5).contains(value) ? part : nil
        default: return nil
        }
    }

    /// "saat 6da sabah koşusuna"; not "saat 10da, akşam da".
    private func partAfterHour(_ i: Int) -> Part? {
        var k = i + 1
        while let next = token(k), isMinutes(next) || Self.hourFollowers.contains(next) { k += 1 }
        if let following = token(k + 1), following == "da" || following == "de" { return nil }
        return part(k) ?? (token(k) == "sabaha" ? partEnding(at: k + 1) : nil)
    }

    /// "Bu akşam maç var, …", "çıkıyorum, …", "çıkıp …"; not "var mı".
    private func endsClause(_ i: Int) -> Bool {
        guard Self.clauseEnd.matches(tokens[i]), !isQuestion(i + 1) else { return false }
        // The verb of the question itself: "Akşam hava nasıl olacak yarın?", "Sabah mı yağacak akşam mı?".
        for k in stride(from: i - 1, through: 0, by: -1) {
            if isQuestion(k) || Self.askingWords.contains(tokens[k]) { return false }
            if Self.clauseEnd.matches(tokens[k]) || isPastVerb(tokens[k]) { break }
        }
        return true
    }

    private func isQuestion(_ i: Int) -> Bool { token(i).map { Self.questionWord.matches($0) } ?? false }

    private func number(_ token: String) -> (value: Int, ending: String)? {
        let digits = token.prefix { $0.isNumber }
        guard (1...2).contains(digits.count), let value = Int(digits) else { return nil }
        return (value, String(token.dropFirst(digits.count)))
    }

    private func startsWithDigit(_ token: String) -> Bool { token.first?.isNumber == true }

    private func isAblative(_ token: String) -> Bool { ["dan", "den", "tan", "ten"].contains { token.hasSuffix($0) } }

    private func isPastVerb(_ token: String) -> Bool { token != "alti" && Self.pastVerb.matches(token) }

    // MARK: - Words

    /// Starts like a part of the day, whatever the word is ("geçecek" too): never a name of a place.
    static func isPartWord(_ token: String) -> Bool { ["ogle", "sabah", "aksam", "gece"].contains { token.hasPrefix($0) } }

    /// "gece" in any form; not "geçer", "geçecek", "geçen", "geçemez".
    private static func isNightWord(_ token: String) -> Bool {
        token.hasPrefix("gece") && (token == "gecenin" || !passingStems.contains { token.hasPrefix($0) })
    }

    private static func isLateWord(_ token: String) -> Bool { token.hasPrefix("aksam") || isNightWord(token) }

    private static let passingStems = ["gecer", "gecec", "gecen", "geceb", "gecemez", "gecemiyor", "gecemey"]
    private static let greetingWords: Set<String> = ["iyi", "hayirli"]
    private static let minuteWords: Set<String> = ["bes", "on", "yirmi", "yirmibes", "ceyrek"]
    private static let accusativeEndings: Set<String> = ["i", "u", "yi", "yu"]
    private static let minutes: Set<Substring> = ["00", "15", "30", "45"]
    private static let minuteEndings: Set<String> = ["", "da", "de", "ta", "te", "dan", "den", "tan", "ten", "a", "e", "ya", "ye",
                                                     "daki", "deki", "taki", "teki"]
    private static let hourEndings: Set<String> = ["da", "de", "ta", "te", "daki", "deki", "taki", "teki"]
    private static let hourFollowers: Set<String> = [
        "gibi", "civari", "civarinda", "civarlari", "civarlarinda", "sulari", "sularinda", "bucuk", "bucukta", "de", "da", "te", "ta"]
    private static let otherDayWords: Set<String> = ["hafta", "haftaya", "haftasonu", "ertesi", "obur"]
    private static let temperatureVerbs = ["dus", "gerile", "yuksel", "ulas", "iner", "inec", "inebil", "inmez"]

    /// A whole word of a pattern.
    private struct WordPattern {
        let pattern: String
        init(_ pattern: String) { self.pattern = "^(?:\(pattern))$" }
        func matches(_ word: String) -> Bool { word.range(of: pattern, options: .regularExpression) != nil }
    }

    /// What people say they do or what the weather did, by its first letters: too many nouns end like a verb ("nöbeti",
    /// "feribotu").
    private static let verbs = "yag|ol|git|gid|gel|cik|basla|dur|din|kesil|bit|in|dus|es|gec|kal|don|gor|kalk|uyan|islan|yuru|kos|art|azal|acil|sur|gurle|cak|bastir|al|ayril|unut|giy|usu|var"
    private static let pastVerb = WordPattern("((\(verbs)|yok)[aeiu]?|(\(verbs))[aeiu]?m[ae])[dt][iu](m|n|k|niz|nuz|lar|ler)?"
        + "|(\(verbs))[aeiu]?(m[ae])?m[iu]s(lar|ler)?|.+([iu]yordu|misti|mustu|acakti|ecekti).*"
        + "|(nasil|kac|ney|m[iu]y|soguk|sicak|ilik|serin|guzel|acik|.{3,}y)[dt][iu]")
    private static let firstPersonVerb = WordPattern(".+(acagi|ecegi|[iu]yoru)[mz]|(\(verbs))[aeiu]?r[iu][mz]")
    private static let clauseEnd = WordPattern("var|yok|.+(acak|ecek|acag|eceg|iyor|uyor).*|(\(verbs))y?[iu]p|(\(verbs))[aeiu]?r[iu][mz]")
    private static let askingWords: Set<String> = ["nasil", "kac", "kacta", "ne"]
    private static let questionWord = WordPattern("m[iu](y[iu]m|y[iu]z|s[iu]n|s[iu]n[iu]z|d[iu]r)?")
}
