import Foundation

/// The time of day in a question. `fromNow`: "yarın sabaha kadar" starts now, so the day asked about is today.
struct AskedTime {
    var part: DayPart?
    var fromNow = false
    /// What is meant once it is over; nil when it is tied to today ("bu sabah") or asks about the past.
    var later: LaterTime?
    /// "3 saat boyunca dışarıdayız": it says how long, not when.
    var isLength = false
}

/// Reads the part of the day, the clock hour or the hours a question asks about, from its normalized words. A part word
/// moves the hour it belongs to ("akşam saat 8de" is 20.00, "saat 6da sabah koşusu" 06.00) and no other one ("bu akşam
/// yola çıkıyorum, yarın saat 9da"). Greetings and since when it has been raining name no time asked about. From when,
/// until when and between when are hours of their own ("saat 14ten sonra"), and so is a trip: "sabah 8de çıkacağım,
/// akşam 6da döneceğim" asks about everything in between.
struct TimeOfDayReader {
    private enum Part {
        case morning, noon, afternoon, midAfternoon, lateAfternoon, evening, night, dawn

        var isLate: Bool { self == .evening || self == .night }

        var dayPart: DayPart {
            switch self {
            case .morning: return .morning
            case .noon: return .noon
            case .afternoon, .midAfternoon: return .afternoon
            case .lateAfternoon: return .span(16, 19)
            case .evening: return .evening
            case .night, .dawn: return .night
            }
        }

        /// "ikindiden sonra", "akşam çıkıp …": it begins where that part does.
        var from: Int { self == .midAfternoon ? 16 : dayPart.span.lowerBound }

        /// "akşama kadar": it ends where that part begins. Small hours count on from 24.
        var until: Int {
            switch self {
            case .morning: return 6
            case .noon, .afternoon: return 12
            case .midAfternoon: return 16
            case .lateAfternoon: return 17
            case .evening: return 18
            case .night: return 24
            case .dawn: return 27
            }
        }
    }

    /// One time that was said: a part of the day, an hour, or both ("akşam saat 8den").
    private struct Moment {
        var words: ClosedRange<Int>
        /// Its own part, said right before the hour.
        var part: Part?
        /// The word with the hour.
        var hour: Int?
        /// "7.30", "7 buçuk"
        var isHalfPast = false
        /// "gece yarısı"
        var isMidnight = false
    }

    /// From when ("saat 14ten sonra"), until when ("akşama kadar"), or both ("13 ile 16 arası").
    private struct Window {
        var start: Moment?
        var end: Moment?
        var words: ClosedRange<Int>
        /// "Akşam 8den yarın sabaha kadar": it starts the day before.
        var startsTheDayBefore = false
        var isIgnored = false
    }

    private let words: QuestionWords
    private var tokens: [String] { words.tokens }
    private let date: DateReference?
    private let isDateWord: (String) -> Bool
    /// Words that name no time asked about.
    private var ignored: [Bool]
    /// "8'i 10 geçe" without "saat": the 8 is an hour.
    private var hoursPast: Set<Int> = []
    private var windows: [Window] = []
    /// "sabaha karşı"
    private var towardsMorning = false
    /// The evening or the night of the named day was said with it: "yarın gece sabaha karşı".
    private var nightOfTheDay = false
    /// The word of the time that was chosen.
    private var chosen: Int?
    /// Neither a part of the day nor the way it is written tells which of the two eights it is.
    private var isBareHour = false

    init(words: QuestionWords, date: DateReference?, isDateWord: @escaping (String) -> Bool) {
        self.words = words.withEndingsJoined()
        self.date = date
        self.isDateWord = isDateWord
        ignored = Array(repeating: false, count: self.words.tokens.count)
    }

    mutating func read() -> AskedTime {
        greetings()
        minutesPast()
        readWindows()
        let leaving = earlierClauses()
        if let window = windows.last(where: { !$0.isIgnored }) { return hours(of: window, leaving: leaving) }
        let moments = self.moments
        if let first = moments.first, let last = moments.last, moments.count > 1, let time = hours(from: first, to: last, of: moments) { return time }
        if let hour = moments.lazy.compactMap(\.hour).first {
            chosen = hour
            let part = clockHour(hour)
            if isWayBack(moments) { return untilTheWayBack(part) }
            return AskedTime(part: part, later: later(part))
        }
        if towardsMorning {
            if nightOfTheDay || date == nil || date == .today { return AskedTime(part: .night) }
            return date == .tomorrow ? AskedTime(part: .night, fromNow: true) : AskedTime(part: nil)
        }
        guard let last = moments.last, let part = last.part else {
            // The hour then is the engine's to tell: it knows the clock.
            guard date == nil || date == .today else { return AskedTime(part: nil) }
            if let (minutes, isLength) = minutesToCome {
                return AskedTime(part: .span(0, 24), fromNow: true, later: .fromNow(minutes: minutes), isLength: isLength)
            }
            guard let minutes = minutesFromNow else { return AskedTime(part: nil) }
            return AskedTime(part: .hour(0), fromNow: true, later: .fromNow(minutes: minutes))
        }
        chosen = last.words.upperBound
        if last.isMidnight { return AskedTime(part: .span(23, 26)) }
        if isWayBack(moments) { return untilTheWayBack(part.dayPart) }
        return AskedTime(part: part.dayPart, later: later(part.dayPart))
    }

    private func token(_ i: Int) -> String? { words.token(i) }

    /// "Şimdi çıkıyorum, 13te dönerim": one sets out now, and only when one is back is said.
    private func isWayBack(_ moments: [Moment]) -> Bool {
        guard moments.count == 1, date == nil || date == .today else { return false }
        let time = moments[0].words
        guard (0..<time.lowerBound).contains(where: { words.endsClause($0) && words.isFirstPerson($0) }),
              let verb = tokens.indices.first(where: { $0 > time.upperBound && words.isFirstPerson($0) }) else { return false }
        return tokens[(time.upperBound + 1)...verb].contains { $0 == "evde" || $0.hasPrefix("don") || $0.hasPrefix("gel") }
    }

    private func untilTheWayBack(_ part: DayPart) -> AskedTime {
        let until = DayPart.span(0, part.span.upperBound)
        return AskedTime(part: until, later: later(until, isUntil: true))
    }

    /// "3 saat sonra", "yarım saat sonra", "bir buçuk saat sonra", "20 dakika sonra", "48 saat sonra"
    private var minutesFromNow: Int? {
        let found = tokens.indices.filter { token($0 + 1)?.hasPrefix("sonra") == true }.compactMap(minutes)
        // "Bir saat sonra çıkıp üç saat sonra döneceğim": what is left of the day.
        return found.count == 1 ? found[0] : nil
    }

    /// "3 saat içinde", "önümüzdeki 12 saatte", "yarım saat boyunca": up to a day; longer ones are told by their days.
    private var minutesToCome: (minutes: Int, isLength: Bool)? {
        let found = tokens.indices.filter { words.isToCome($0, "saat", "dakika", "dk") }
        // "1 saat içinde çıkacağım": what comes after it is asked about. "24 saat içinde ne kadar yağdı?" is over.
        guard found.count == 1, let i = found.first, !tokens.indices.contains(where: { words.isPast($0) }),
              !words.isWithin(i) || !tokens.indices.contains(where: { words.isGoing($0) || words.isAppointment($0) }),
              !["saatte", "dakikada"].contains(tokens[i]) || !tokens.indices.contains(where: words.isSettingOut),
              !words.isLength(i) || !words.beginsLater,
              // "3 saat sonra maç var, 2 saat boyunca yağar mı?": not the hours from now on.
              minutesFromNow == nil,
              let minutes = minutes(endingAt: i), minutes <= 24 * 60 else { return nil }
        return (minutes, words.isLength(i))
    }

    /// "3 saat", "yarım saat", "bir buçuk saat", "20 dakika", "1 saat 15 dakika": the word at `i` ends it.
    private func minutes(endingAt i: Int) -> Int? {
        guard i > 0 else { return nil }
        let isHalfMore = tokens[i - 1].hasPrefix("bucuk"), isHours = tokens[i].hasPrefix("saat")
        if isHours, tokens[i - 1] == "yarim" { return 30 }
        guard let count = QuestionWords.count(tokens, endingAt: isHalfMore ? i - 2 : i - 1) else { return nil }
        if isHours { return (1...1000).contains(count) ? count * 60 + (isHalfMore ? 30 : 0) : nil }
        guard ["dakika", "dk"].contains(where: tokens[i].hasPrefix), (1...1440).contains(count) else { return nil }
        var first = i - 1
        while first > 0, QuestionWords.isNumber(tokens[first - 1]) { first -= 1 }
        let hours = token(first - 1) == "saat" ? QuestionWords.count(tokens, endingAt: first - 2) ?? 0 : 0
        return (0...1000).contains(hours) ? hours * 60 + count : nil
    }

    // MARK: - Once it is over

    /// `over`: from this hour on a trip that would have begun is tomorrow's.
    private func later(_ part: DayPart, isUntil: Bool = false, over: Int? = nil) -> LaterTime? {
        // "Sabah yağmur yağdı mı?", "Yağmur yağdı mı sabah?", but not "Dün yağdı, sabah da yağar mı?" or "Sabah yağar mı,
        // dün çok ıslandım".
        let asksAboutPast = tokens.indices.contains { i in
            guard words.isPast(i) else { return false }
            guard !words.isQuestion(i + 1), let chosen, chosen < tokens.count - 1 else { return true }
            return i > chosen && !(chosen..<i).contains { words.isQuestion($0) || tokens[$0] == "dun" || isToldAfterTheQuestion(today: $0) }
        }
        guard !asksAboutPast else { return nil }
        // "Bugün çok ıslandık, sabah yağmur var mı?" is not about today.
        let isTiedToToday = tokens.indices.contains { i in
            if tokens[i].hasPrefix("bugun") { return !(i..<max(i, chosen ?? i)).contains(where: words.isPast) && !isToldAfterTheQuestion(today: i) }
            return i > 0 && tokens[i - 1] == "bu" && self.part(i) != nil
        }
        if isBareHour {
            let next = chosen.flatMap { token($0 + 1) } ?? ""
            let minute = next.hasPrefix("bucu") ? 30 : isMinutes(next) ? Int(next.prefix(2))! : 0
            return isTiedToToday ? .evening(minute: minute) : .next(every: 12, minute: minute)
        }
        guard !isTiedToToday else { return nil }
        if isUntil { return .next(every: 24) }
        if let over { return .tomorrow(from: over) }
        // "Sabah 5te yola çıkacağım" and "sabaha kar yağar mı?" at three in the afternoon are about tomorrow.
        let isAhead = chosen.map { tokens[$0] == "sabaha" } ?? false || tokens.indices.contains(where: words.isAhead)
        let hours = part.span
        if hours.upperBound > 24 { return nil }
        if hours.lowerBound < LaterTime.eveningHour {
            let end = part == Part.lateAfternoon.dayPart ? hours.upperBound : LaterTime.eveningHour
            return .tomorrow(from: isAhead ? min(hours.upperBound, end) : end)
        }
        return isAhead && hours.upperBound < 24 ? .tomorrow(from: hours.upperBound) : nil
    }

    /// "Sabah ne giyeyim, bugün çok üşüdüm": the day of the remark, not of the question.
    private func isToldAfterTheQuestion(today: Int) -> Bool {
        guard let chosen, chosen < today, tokens[today].hasPrefix("bugun") else { return false }
        return (chosen..<today).contains(where: words.asksAt) && (today..<tokens.count).contains { words.isPast($0) && !words.isQuestion($0 + 1) }
    }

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

    /// The time of an earlier clause is not asked about: "Sabah 8de yağmur yağdı, akşam da yağar mı?" and "Saat 8de maç
    /// var, akşam yağmur yağar mı?" ask about the evening, "Bu akşam yola çıkıyorum, yarın hava nasıl?" about all of
    /// tomorrow. "Sabah 9da çıkıyorum, akşama kadar yağmur yağar mı?" asks about the hours in between: when one leaves is
    /// returned.
    private mutating func earlierClauses() -> Moment? {
        var leaving: Moment?
        let moments = self.moments
        // Each time by its first word; hours without a part of their own may still belong to the part said before them.
        var said = moments.map { (words: $0.words, hasPart: $0.part != nil, window: Int?.none) }
        for (n, window) in windows.enumerated() {
            said.append((window.words, window.start?.part != nil || window.end?.part != nil || window.end?.isMidnight == true, n))
        }
        said.sort { $0.words.lowerBound < $1.words.lowerBound }
        func ignore(_ time: (words: ClosedRange<Int>, hasPart: Bool, window: Int?), keepsPart: Bool = false) {
            if let window = time.window { windows[window].isIgnored = true }
            for i in time.words where !(keepsPart && part(i) != nil) { ignored[i] = true }
        }
        for n in said.indices.dropFirst() {
            let next = said[n], between = Self.gap(after: said[n - 1].words, before: next.words)
            let end = said[(n + 1)...].first(where: \.hasPart)?.words.lowerBound ?? tokens.count
            // "… akşam döneceğim": a plan too, not the question.
            let isPlan = next.window == nil && (next.words.upperBound + 1..<max(end, next.words.upperBound + 1)).contains { words.endsClause($0) || words.isDuty($0) }
            let asksInNext = between.contains(where: words.endsClause) && !isPlan
            // "Yarın akşam değil, sabah yağmur var mı?"
            let isPast = between.contains(where: words.isPast) || token(said[n - 1].words.upperBound + 1) == "degil"
            if !isPast, asksInNext, let window = next.window, windows[window].start == nil, between.contains(where: words.isFirstPerson) {
                leaving = moments.last { $0.words.upperBound < next.words.lowerBound }
            }
            if isPast || (next.hasPart && asksInNext) {
                for m in 0..<n { ignore(said[m]) }
            } else if asksInNext {
                // An hour without its own part may still belong to the one before: "Akşam maç var, saat 8de …".
                for m in 0..<n { ignore(said[m], keepsPart: true) }
            }
        }
        if said.count > 1, let last = said.last, let asked = Self.gap(after: said[said.count - 2].words, before: last.words).first(where: words.asksAt) {
            let rest = last.words.upperBound + 1..<tokens.count
            // "Akşam ne giyeyim, sabah çok üşüdüm": told after the question.
            let isTold = rest.contains { words.isPast($0) && !words.isQuestion($0 + 1) }
            // "Bu akşam yağmur var mı, yarın sabah uçağım var": a plan of another day than the question's.
            let isAnotherDays = !rest.contains(where: words.asksAt) && (asked..<last.words.lowerBound).contains { isDateWord(tokens[$0]) }
                && (0..<asked).contains { isDateWord(tokens[$0]) || (tokens[$0] == "bu" && part($0 + 1) != nil) }
            if isTold || isAnotherDays { ignore(last) }
        }
        for time in said where !time.words.allSatisfy({ ignored[$0] }) {
            let first = time.words.lowerBound
            guard let day = tokens.indices.first(where: { $0 > time.words.upperBound && (isDateWord(tokens[$0]) || Self.otherDayWords.contains(tokens[$0])) }) else { continue }
            let between = (time.words.upperBound + 1)..<day
            // "Akşam 7de maçım var yarın, yağmur yağar mı?": the day is said last in the same clause.
            let isSaidLast = words.endsClause(day - 1) && !words.isPast(day - 1) && !words.pauses.contains(day) && token(first - 1) != "bu"
                && token(first - 1).map(isDateWord) != true
                && !between.dropLast().contains(where: words.endsClause)
            // "Bu akşam 8de çıkıyorum, yarın sabah 6da döneceğim": a trip through the night.
            let isTrip = date == .tomorrow && said.contains { next in
                next.words.lowerBound > day && next.window == nil && (next.words.upperBound + 1..<tokens.count).contains(where: words.endsClause)
            }
            if between.contains(where: words.isPast) || (between.contains(where: words.endsClause) && !isSaidLast && !isTrip) { ignore(time) }
        }
        return leaving
    }

    /// The words between two times; none when they share some.
    private static func gap(after first: ClosedRange<Int>, before second: ClosedRange<Int>) -> Range<Int> {
        (first.upperBound + 1)..<max(second.lowerBound, first.upperBound + 1)
    }

    // MARK: - Moments

    /// The times left that are no window, in their order.
    private var moments: [Moment] {
        var result: [Moment] = []
        for i in tokens.indices where !windows.contains(where: { $0.words.contains(i) }) {
            if isClockHour(i) {
                let place = token(i - 1) == "saat" ? i - 2 : i - 1
                let own = partEnding(at: place)
                // The part said with it was the last moment found.
                if own != nil, let last = result.last, last.hour == nil, last.words.upperBound == place { result.removeLast() }
                result.append(Moment(words: (own == nil ? i : start(ofPartEndingAt: place))...i, part: own, hour: i))
            } else if part(i) != nil, isMidnight(i) || (token(i + 1) != nil && part(i + 1) == nil && isMidnight(i + 1)) {
                // "Bu akşam gece yarısı"
                let isSaidBefore = result.last.map { $0.hour == nil && !$0.isMidnight && $0.words.upperBound == i - 1 && $0.part!.isLate } ?? false
                let start = isSaidBefore ? result.removeLast().words.lowerBound : i
                result.append(Moment(words: start...(isMidnight(i) ? i : i + 1), part: .night, isMidnight: true))
            } else if part(i) != nil {
                let isTwoWords = part(i + 1) == nil && partEnding(at: i + 1) != nil
                result.append(Moment(words: i...(isTwoWords ? i + 1 : i), part: part(i)))
            }
        }
        return result
    }

    /// The time whose last word is at `end`: "akşam saat 8den", "gece yarısına", "7 buçuğa".
    private func moment(endingAt end: Int) -> Moment? {
        guard tokens.indices.contains(end), !ignored[end] else { return nil }
        if isMidnight(end) { return Moment(words: (tokens[end].hasPrefix("yarisi") ? end - 1 : end)...end, isMidnight: true) }
        var i = tokens[end].hasPrefix("saatler") ? end - 1 : end
        var isHalfPast = false
        guard i >= 0 else { return nil }
        if tokens[i].hasPrefix("bucu"), startsWithDigit(token(i - 1)) {
            (i, isHalfPast) = (i - 1, true)
        } else if isMinutes(tokens[i]), let hour = number(token(i - 1)), hour.ending.isEmpty, hour.value <= 24 {
            (i, isHalfPast) = (i - 1, !tokens[i].hasPrefix("00"))
        }
        if let hour = number(tokens[i]) {
            // "15'inden 18'ine kadar": days of the month.
            guard hour.value <= 24, !QuestionWords.possessiveEndings.contains(hour.ending) || isHourOfPart(i) else { return nil }
            var first = token(i - 1) == "saat" ? i - 1 : i
            let part = partEnding(at: first - 1)
            if part != nil { first = start(ofPartEndingAt: first - 1) }
            return Moment(words: first...end, part: part, hour: i, isHalfPast: isHalfPast)
        }
        return partEnding(at: i).map { Moment(words: start(ofPartEndingAt: i)...end, part: $0) }
    }

    /// "gece yarısına", "geceyarısından"
    private func isMidnight(_ i: Int) -> Bool {
        tokens[i].hasPrefix("geceyarisi") || (tokens[i].hasPrefix("yarisi") && token(i - 1).map(Self.isNightWord) == true)
    }

    // MARK: - From when, until when

    private mutating func readWindows() {
        for i in tokens.indices.dropFirst() {
            let token = tokens[i], before = tokens[i - 1]
            if token == "beri" || token == "beridir" {
                ignoreTime(endingAt: i - 1)
            } else if token == "yana" && before == "bu" {
                ignoreTime(endingAt: i - 2)
            } else if (token == "karsi" || token == "dogru") && before == "sabaha" {
                towardsMorning = true
                nightOfTheDay = nightOfTheDay || isNightNamed(before: i - 1)
                ignored[i - 1] = true
            } else if token == "kadar", startsWithDigit(before), isTemperatureVerb(self.token(i + 1)) {
                // "Sıcaklık gece 5e kadar düşer mi?": the 5 is no hour.
                ignored[i - 1] = true
            } else if token == "kadar" || token == "dek" {
                addWindow(until: ["olana", "oluncaya"].contains(before) ? i - 2 : i - 1, at: i)
            } else if token == "olmadan", Self.isPartWord(before) {
                addWindow(until: i - 1, at: i)
            } else if token.hasPrefix("once"), isAblative(before), !before.hasPrefix("ogle") {
                addWindow(until: i - 1, at: i)
            } else if (token.hasPrefix("sonra") && !before.hasPrefix("ogle")) || token == "itibaren", isAblative(before) {
                guard let start = moment(endingAt: i - 1) else { continue }
                windows.append(Window(start: start, words: start.words.lowerBound...i))
            } else if token == "arasi" || token.hasPrefix("arasin") {
                addWindow(between: before.hasPrefix("saat") ? i - 2 : i - 1, at: i)
            } else if let end = number(token), Self.dativeEndings.contains(end.ending), startsWithDigit(before), isAblative(before),
                      !(self.token(i + 1).map { ["kadar", "dek", "olana", "oluncaya"].contains($0) || $0.hasPrefix("aras") } ?? false), !isAboutDegrees, !isTemperatureVerb(self.token(i + 1)) {
                // "9dan 5e çalışıyorum"
                addWindow(until: i, at: i)
            }
        }
    }

    /// "akşama kadar", "akşam 8den gece 2ye kadar"
    private mutating func addWindow(until last: Int, at keyword: Int) {
        guard let end = moment(endingAt: last) else { return }
        let first = end.words.lowerBound
        var window = Window(end: end, words: first...keyword)
        // "Yarın gece sabaha kadar", "sabahtan akşama kadar", "akşam 8den yarın sabaha kadar", "… öbür gün sabaha kadar".
        for dayWords in 0...2 {
            let isDayBetween = dayWords > 0, before = first - 1 - dayWords
            guard !isDayBetween || isDay(at: before + 1, words: dayWords), let start = moment(endingAt: before),
                  isAblative(tokens[before]) || (!isDayBetween && start.hour == nil) else { continue }
            window = Window(start: start, end: end, words: start.words.lowerBound...keyword, startsTheDayBefore: isDayBetween)
            break
        }
        windows.append(window)
    }

    /// "yarın", "cuma günü", "öbür gün"
    private func isDay(at i: Int, words count: Int) -> Bool {
        guard let first = token(i) else { return false }
        if count == 1 { return isDateWord(first) }
        return token(i + 1)?.hasPrefix("gun") == true && (isDateWord(first) || Self.nextDayWords.contains(first))
    }

    /// "saat 13 ile 16 arası", "9-18 arasında"
    private mutating func addWindow(between last: Int, at keyword: Int) {
        guard var end = moment(endingAt: last), !(end.hour != nil && isAboutDegrees) else { return }
        // "9-15 arası": two hours, not a quarter past nine.
        if end.isHalfPast || (end.hour ?? last) < last, tokens[last].allSatisfy(\.isNumber), !startsWithDigit(token((end.hour ?? 0) - 1)),
           !["ile", "ve"].contains(token(end.words.lowerBound - 1) ?? "") {
            end = Moment(words: last...last, hour: last)
        }
        let isJoined = ["ile", "ve", "la", "le"].contains(token(end.words.lowerBound - 1) ?? "")
        guard let start = moment(endingAt: end.words.lowerBound - (isJoined ? 2 : 1)) else { return }
        windows.append(Window(start: start, end: end, words: start.words.lowerBound...keyword))
    }

    /// `leaving`: when somebody sets out, for a window that only has an end.
    private mutating func hours(of window: Window, leaving: Moment?) -> AskedTime {
        chosen = window.words.upperBound
        guard let end = window.end else {
            let from = hour(of: window.start!)
            let part = DayPart.span(from, from >= DayPart.night.span.lowerBound ? DayPart.night.span.upperBound : 24)
            return AskedTime(part: part, later: later(part))
        }
        if let start = window.start ?? leaving {
            var part = hours(from: start, to: end, endsAfterIt: false)
            // "Cuma sabah 9dan cumartesi akşam 6ya kadar"
            if window.startsTheDayBefore, part.span.upperBound <= 24 { part = .span(part.span.lowerBound, part.span.upperBound + 24) }
            // "Bu akşam yola çıkıyorum, yarın sabaha kadar …", not "yarın akşam yola çıkıyorum, sabaha kadar …".
            let isTheDayBefore = (window.startsTheDayBefore || (window.start == nil && isMorning(end))) && isTomorrowSaid(between: start, end)
            let over = window.start != nil ? nil : start.hour == nil ? start.part!.dayPart.span.upperBound : part.span.lowerBound + 1
            return AskedTime(part: part, fromNow: isTheDayBefore, later: isTheDayBefore ? nil : later(part, over: isBareHour ? nil : over))
        }
        var to = end.hour == nil ? (end.isMidnight ? 24 : end.part!.until) : hour(of: end)
        if end.isHalfPast { to += 1 }
        // "Yarın 00.00'a kadar": when it ends.
        if to == 0 { to = 24 }
        if isMorning(end), let date, date != .today {
            // "Yarın gece kar yağar mı, sabaha kadar sürer mi?"
            if isNightNamed(before: end.words.lowerBound) { return AskedTime(part: .hours(DayPart.night.span.lowerBound, to + 24)) }
            // "Yarın sabaha kadar" starts now; the morning of a later day is not enough to go by.
            return date == .tomorrow ? AskedTime(part: .span(0, to + 24), fromNow: true) : AskedTime(part: nil)
        }
        // "Yarın akşama kadar yağar mı?" starts now too; who is out until then asks about that day.
        if end.hour == nil, !end.isMidnight, date == .tomorrow, token(end.words.lowerBound - 1)?.hasPrefix("yarin") == true,
           !tokens.indices.contains(where: { $0 > window.words.upperBound && words.isAway($0) }) {
            return AskedTime(part: .span(0, to + 24), fromNow: true)
        }
        return AskedTime(part: .span(0, to), later: later(.span(0, to), isUntil: true))
    }

    private func isMorning(_ moment: Moment) -> Bool { moment.part == .morning }

    /// The first of two times is today's: "bu akşam ya da yarın sabah".
    private func isTomorrowSaid(between first: Moment, _ last: Moment) -> Bool {
        date == .tomorrow && Self.gap(after: first.words, before: last.words).contains { tokens[$0].hasPrefix("yarin") }
    }

    /// Two times of one question: a trip ("sabah 8de çıkacağım, akşam 6da döneceğim"), or both asked about ("sabah ve
    /// akşam"). Nil when the second one only tells more about the first.
    private mutating func hours(from first: Moment, to last: Moment, of moments: [Moment]) -> AskedTime? {
        let between = Self.gap(after: first.words, before: last.words)
        // "Yarın akşam 8de mi, cuma akşam 8de mi?": a time of each day.
        if case .both? = date, between.contains(where: { isDateWord(tokens[$0]) }) { return nil }
        let isTrip = between.contains(where: words.endsClause)
        let startsToday = (first.part?.isLate ?? false) && isTomorrowSaid(between: first, last)
        chosen = last.words.upperBound
        let partsEnd = first.hour == nil ? first.part!.dayPart.span.upperBound : nil
        // "Akşam çıkıp gece yarısı döneceğim"
        if first.isMidnight || last.isMidnight, isTrip || (last.words.upperBound + 1..<tokens.count).contains(where: words.isFirstPerson) {
            let part = hours(from: first, to: last, endsAfterIt: true)
            return AskedTime(part: part, later: later(part, over: isBareHour ? nil : partsEnd ?? part.span.lowerBound + 1))
        }
        if first.hour == nil, last.hour == nil, moments.allSatisfy({ $0.hour == nil }) {
            guard Set(moments.compactMap(\.part)).count > 1 else { return nil }
            // "Bu akşam ve yarın öğlen", "yarın akşam ve cuma sabah"
            let goesOn = startsToday || between.contains { isDateWord(tokens[$0]) || Self.nextDayWords.contains(tokens[$0]) }
            // "Bu gece çok soğuk, yarın sabah ne giyeyim?": what is said about the first is not asked.
            if goesOn, !isTrip, !(startsToday && between.contains(where: words.asksAt)), !between.allSatisfy({ isDateWord(tokens[$0]) || Self.wordsBetweenDays.contains(tokens[$0]) }) { return nil }
            let part = hours(ofParts: moments.compactMap(\.part), goesOn: goesOn)
            if startsToday { return AskedTime(part: part, fromNow: true) }
            return AskedTime(part: part, later: later(part, over: isTrip ? partsEnd : nil))
        }
        // "Sabah okula gidiyor, saat 3te çıkıyor" asks about three o'clock.
        let isBothAsked = isTrip ? last.part != nil || first.hour != nil
            : first.hour != nil && last.hour != nil && (first.part != nil && last.part != nil || between.allSatisfy { Self.joiningWords.contains(tokens[$0]) || isMinutes(tokens[$0]) })
        guard isBothAsked else { return nil }
        let part = (isTrip ? leaving(for: first, at: last, between: between) : nil) ?? hours(from: first, to: last, endsAfterIt: true)
        if startsToday { return AskedTime(part: part, fromNow: true) }
        let over = partsEnd ?? part.span.lowerBound + 1
        return AskedTime(part: part, later: later(part, over: isTrip && !isBareHour ? over : nil))
    }

    /// "Sabah 9da toplantım var, 7de çıkacağım": the second hour is when one sets out for the first.
    private mutating func leaving(for appointment: Moment, at time: Moment, between: Range<Int>) -> DayPart? {
        guard let hour = time.hour, appointment.hour != nil else { return nil }
        func isLeaving(_ i: Int) -> Bool {
            ["cik", "yola", "ayril", "hareket", "hazir"].contains { tokens[i].hasPrefix($0) } || (words.isSomewhere(i) && !tokens[i].hasPrefix("evde"))
        }
        let after = time.words.upperBound + 1..<tokens.count
        let end = after.first { words.endsClause($0) || words.isDuty($0) }.map { $0 + 1 } ?? tokens.count
        guard (after.lowerBound..<end).contains(where: isLeaving), !between.contains(where: isLeaving) else { return nil }
        var time = time
        if time.part == nil, !isWrittenOn24Hours(hour) { time.part = appointment.part }
        var from = self.hour(of: time)
        let to = self.hour(of: appointment)
        // "Sabah 6da uçağım var, gece 3te evden çıkacağım", "akşam 7de düğün var, 3te kuafördeyim"
        if from >= 24, from - 24 < to { from -= from - 12 < to ? 12 : 24 }
        // "Sabah 9da işe başlıyorum, 5te çıkıyorum" and "akşam 10da vardiyam var, 6da çıkıyorum" are no way there.
        let isShift = tokens.contains { word in ["vardiya", "nobet", "mesai"].contains { word.hasPrefix($0) } }
        let isFar = (to >= 15 && !isShift) || tokens.contains { $0 == "evden" || $0.hasPrefix("ucag") || $0.hasPrefix("ucus") }
        return (1...(isFar ? 5 : 2)).contains(to - from) ? .hours(from, to + 1) : nil
    }

    /// "Sabah ve akşam", "bu akşam ve gece", "akşam çıkıp sabah döneceğim". `goesOn`: the last one is the next day's.
    private func hours(ofParts parts: [Part], goesOn: Bool) -> DayPart {
        let first = parts[0].dayPart.span, last = parts[parts.count - 1].dayPart.span
        if goesOn, parts[0].isLate, parts[parts.count - 1] != .morning, last.upperBound <= 24 { return .hours(first.lowerBound, last.upperBound + 24) }
        if parts[0].isLate, last.upperBound <= first.lowerBound, goesOn || date == nil || date == .today {
            return .hours(first.lowerBound, DayPart.night.span.upperBound + 3)
        }
        return .hours(parts.map { $0.dayPart.span.lowerBound }.min()!, parts.map { $0.dayPart.span.upperBound }.max()!)
    }

    /// `endsAfterIt`: the hour, or the part, of the end belongs to it ("akşam 6da döneceğim"), not so "akşam 6ya kadar".
    private mutating func hours(from start: Moment, to end: Moment, endsAfterIt: Bool) -> DayPart {
        var from = hour(of: start)
        let isBareStart = isBareHour
        var to: Int
        var isExact = true
        if end.isMidnight {
            to = 24
        } else if let word = end.hour {
            isExact = end.part != nil || isWrittenOn24Hours(word)
            // "akşam 8 ile 11 arası": the first eleven after it.
            to = isExact ? hour(of: end) : number(tokens[word])!.value
        } else {
            to = endsAfterIt ? end.part!.dayPart.span.upperBound : end.part!.until
        }
        while to <= from { to += isExact ? 24 : 12 }
        // "Saat 10dan gece 2ye kadar" starts at ten in the evening.
        if isBareStart, isExact, end.hour != nil || end.part == .morning, to - from > 12 { from += 12 }
        isBareHour = isBareStart && !isExact
        if end.hour != nil, endsAfterIt || end.isHalfPast { to += 1 }
        return .hours(from, to)
    }

    /// Small hours of the coming night count on from 24.
    private mutating func hour(of moment: Moment) -> Int {
        isBareHour = false
        guard let i = moment.hour else { return moment.isMidnight ? 24 : moment.part!.from }
        return clockHour(i, own: moment.part, looksAfter: false).span.lowerBound
    }

    // MARK: - What is not asked about

    /// Between the day and "sabaha": "yarın gece sabaha karşı".
    private func isNightNamed(before morning: Int) -> Bool {
        for k in stride(from: morning - 1, through: 0, by: -1) {
            if Self.isLateWord(tokens[k]), !ignored[k] { return true }
            if isDateWord(tokens[k]) { return false }
        }
        return false
    }

    private var isAboutDegrees: Bool {
        !tokens.contains("saat") && (tokens.contains { $0.hasPrefix("sicakl") || $0.hasPrefix("derece") } || asksHowWarm)
    }

    /// "Yarın hava 5 ile 10 arasında mı?", not "Hava 8 gibi mi açacak?".
    private var asksHowWarm: Bool {
        tokens.contains("hava") && tokens.indices.contains { i in
            ["arasi", "arasinda", "civari", "civarinda", "gibi"].contains(tokens[i]) && words.isQuestion(i + 1) && token(i + 2)?.hasPrefix("ol") != false
        }
    }

    private func isTemperatureVerb(_ token: String?) -> Bool {
        guard let token else { return false }
        // "Yarın hava 10a kadar çıkar mı?"
        return Self.temperatureVerbs.contains { token.hasPrefix($0) }
            || (token.hasPrefix("cik") && (isAboutDegrees || (tokens.contains("hava") && !words.isFirstPersonVerb(token))))
    }

    /// The time that ends at `end`, with what belongs to it: "sabah saat 8den" beri.
    private mutating func ignoreTime(endingAt end: Int) {
        guard let last = token(end), Self.isPartWord(last) || startsWithDigit(last) else { return }
        var start = end
        while start > 0, tokens[start - 1] == "saat" || Self.isPartWord(tokens[start - 1]) || startsWithDigit(tokens[start - 1]) {
            start -= 1
        }
        for i in start...end { ignored[i] = true }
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
        if token.hasPrefix("ikindi") { return .midAfternoon }
        if token.hasPrefix("aksam") {
            let isEarly = ["aksamustu", "aksamuzeri"].contains { token.hasPrefix($0) } || next.hasPrefix("ustu") || next.hasPrefix("uzeri")
            return isEarly ? .lateAfternoon : .evening
        }
        return Self.isNightWord(token) ? .night : nil
    }

    /// The part word that ends at `i`: one word, or two ("öğleden sonra", "akşam üstü").
    private func partEnding(at i: Int) -> Part? {
        if let part = part(i) { return part }
        guard let token = token(i), let before = self.token(i - 1) else { return nil }
        if token == "karsi" || token == "dogru" { return before == "sabaha" ? .dawn : nil }
        if token.hasPrefix("sonra") || token.hasPrefix("once") { return before.hasPrefix("ogle") ? part(i - 1) : nil }
        if token.hasPrefix("ustu") || token.hasPrefix("uzeri") { return part(i - 1) }
        return nil
    }

    private func start(ofPartEndingAt i: Int) -> Int { part(i) == nil ? i - 1 : i }

    // MARK: - Clock hours

    private func isClockHour(_ i: Int) -> Bool {
        guard let (value, ending) = number(tokens[i]), !ignored[i], value <= 24, !isMeasure(i) else { return false }
        if hoursPast.contains(i) || token(i - 1) == "saat" { return true }
        // The minutes of "8.15te".
        if isMinutes(tokens[i]), let hour = number(token(i - 1)), hour.ending.isEmpty, hour.value <= 24 { return false }
        let next = token(i + 1) ?? ""
        if isMinutes(next) { return !asksHowWarm }
        // "7 veya 8 gibi", "7 ya da 8de", "7-8 gibi"
        if ending.isEmpty {
            let other = next == "veya" ? i + 2 : next == "ya" && token(i + 2) == "da" ? i + 3 : number(next)?.value == value + 1 ? i + 1 : nil
            if let other, token(other) != nil, isClockHour(other) { return true }
        }
        if isHourOfPart(i), Self.accusativeEndings.union(QuestionWords.possessiveEndings).union(["si"]).contains(ending) { return true }
        // "3te", "8 gibi"; "ayın 3te", "sıcaklık 10 gibi" are no hours.
        if Self.hourEndings.contains(ending) || (["a", "e", "ya", "ye"].contains(ending) && next == "dogru") { return token(i - 1) != "ayin" }
        return ending.isEmpty && Self.hourFollowers.contains(next) && !isAboutDegrees
    }

    /// "sabahın 3'ünde", "gecenin 2'si"
    private func isHourOfPart(_ i: Int) -> Bool { token(i - 1).map(Self.genitiveParts.contains) ?? false }

    /// "10-15 dakikaya", "10-15 derece", "3 gün sonra", "2 saat sonra", "2 buçuk yaşında"
    private func isMeasure(_ i: Int) -> Bool {
        if token(i + 1) == "bucuk", token(i - 1) != "saat", let unit = token(i + 2) { return Self.isUnit(unit) }
        var last = i
        // Not "5'te 2 saat".
        if tokens[i].allSatisfy(\.isNumber), let next = token(i + 1), next.allSatisfy(\.isNumber) { last += 1 }
        guard tokens[last].allSatisfy(\.isNumber), let unit = token(last + 1) else { return false }
        return Self.isUnit(unit)
    }

    private static func isUnit(_ word: String) -> Bool { word == "saat" || word == "ay" || units.contains { word.hasPrefix($0) } }

    private func isMinutes(_ token: String) -> Bool {
        guard let minutes = number(token) else { return false }
        return Self.minutes.contains(token.prefix(2)) && Self.minuteEndings.contains(minutes.ending)
    }

    /// "14", "09.30" and "10.00"
    private func isWrittenOn24Hours(_ i: Int) -> Bool {
        let value = number(tokens[i])!.value
        return value > 12 || value == 0 || tokens[i].hasPrefix("0") || (value > 9 && isMinutes(token(i + 1) ?? ""))
    }

    private mutating func clockHour(_ i: Int, own: Part? = nil, looksAfter: Bool = true) -> DayPart {
        let value = number(tokens[i])!.value
        isBareHour = false
        if value == 24 { return .nightHour(0) }
        if value > 12 { return .hour(value) }
        let part = own ?? partOfHour(i, value: value, looksAfter: looksAfter)
        isBareHour = part == nil && !isWrittenOn24Hours(i)
        switch part {
        case .morning?: return .hour(value)
        case .noon?, .afternoon?, .midAfternoon?: return .hour((1...6).contains(value) ? value + 12 : value)
        case .lateAfternoon?: return .hour(value < 12 ? value + 12 : value)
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
    private func partOfHour(_ i: Int, value: Int, looksAfter: Bool) -> Part? {
        let after = looksAfter ? partAfterHour(i) : nil
        var isOtherClause = false, isAfterQuestion = false
        for k in stride(from: i - 1, through: 0, by: -1) {
            if let part = partEnding(at: k) {
                let isRightBefore = k == i - 1 || (k == i - 2 && tokens[i - 1] == "saat")
                // "Sabah yağmur yağar mı, 3te döneceğim"
                if isAfterQuestion, part == .morning, (1...5).contains(value) { return after }
                if isOtherClause {
                    if after != nil { return after }
                    // "Sabah okula gidiyor, saat 3te çıkıyor"; but who has a match in the evening leaves for it at 19.00.
                    if part == .morning, (1...5).contains(value) { return nil }
                    let isEveningHour = part == .evening && (7...9).contains(value)
                    if part != .night, !isEveningHour, tokens.indices[(i + 1)...].contains(where: words.isFirstPerson) { return nil }
                }
                // Nobody calls these the evening, unless they are said together.
                if part == .evening, (1...3).contains(value), !isRightBefore { return after }
                return part
            }
            if startsWithDigit(tokens[k]) {
                if isMinutes(tokens[k]), startsWithDigit(token(k - 1)) { continue }
                return after ?? part(goingOnFrom: k, until: value) ?? laterPart(i, value: value, looksAfter: looksAfter)
            }
            if isDateWord(tokens[k]) || Self.otherDayWords.contains(tokens[k]) || words.isPast(k) { break }
            if words.endsClause(k) { isOtherClause = true }
            if words.asksAt(k) { isAfterQuestion = true }
        }
        if after == .evening, (1...3).contains(value) { return nil }
        return after ?? laterPart(i, value: value, looksAfter: looksAfter)
    }

    /// "Akşam 7de maç var, saat 9da yağmur yağar mı?": still the evening, and one o'clock is the night after it.
    private func part(goingOnFrom earlier: Int, until value: Int) -> Part? {
        let place = token(earlier - 1) == "saat" ? earlier - 2 : earlier - 1
        guard let hour = number(tokens[earlier])?.value, (1...12).contains(hour), let word = token(place), Self.isLateWord(word) else { return nil }
        if (7...12).contains(value), hour < value { return Self.isNightWord(word) ? .night : .evening }
        return (Self.isNightWord(word) ? 1...5 : 1...3).contains(value) && hour >= 7 ? .night : nil
    }

    /// "Saat 8de yağmur var mı akşam?"; not "saat 10da çıkıp akşam döneceğim".
    private func laterPart(_ i: Int, value: Int, looksAfter: Bool) -> Part? {
        guard looksAfter, let k = tokens.indices.first(where: { $0 > i + 1 && part($0) != nil }), let part = part(k),
              !["da", "de", "mi", "mu"].contains(token(k + 1) ?? ""), !(i..<tokens.count).contains(where: words.endsClause) else { return nil }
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

    private func number(_ token: String?) -> (value: Int, ending: String)? {
        guard let token else { return nil }
        let digits = token.prefix { $0.isNumber }
        guard (1...2).contains(digits.count), let value = Int(digits) else { return nil }
        return (value, String(token.dropFirst(digits.count)))
    }

    private func startsWithDigit(_ token: String?) -> Bool { token?.first?.isNumber == true }

    private func isAblative(_ token: String) -> Bool { ["dan", "den", "tan", "ten"].contains { token.hasSuffix($0) } }

    // MARK: - Words

    /// Starts like a part of the day, whatever the word is ("geçecek" too): never a name of a place.
    static func isPartWord(_ token: String) -> Bool { stem(ofPart: token) != nil }

    /// Which part of the day a word starts like: the same one for "akşam" and "akşamı".
    static func stem(ofPart token: String) -> String? { ["ogle", "sabah", "ikindi", "aksam", "gece"].first { token.hasPrefix($0) } }

    /// "gece" in any form; not "geçer", "geçecek", "geçen", "geçemez".
    private static func isNightWord(_ token: String) -> Bool {
        token.hasPrefix("gece") && (token == "gecenin" || !passingStems.contains { token.hasPrefix($0) })
    }

    static func isLateWord(_ token: String) -> Bool { token.hasPrefix("aksam") || isNightWord(token) }

    private static let passingStems = ["gecer", "gecec", "gecen", "geceb", "gecemez", "gecemiyor", "gecemey"]
    private static let greetingWords: Set<String> = ["iyi", "hayirli"]
    private static let minuteWords: Set<String> = ["bes", "on", "yirmi", "yirmibes", "ceyrek"]
    private static let accusativeEndings: Set<String> = ["i", "u", "yi", "yu"]
    private static let dativeEndings: Set<String> = ["a", "e", "ya", "ye"]
    private static let minutes: Set<Substring> = ["00", "15", "30", "45"]
    private static let minuteEndings: Set<String> = ["", "da", "de", "ta", "te", "dan", "den", "tan", "ten", "a", "e", "ya", "ye",
                                                     "daki", "deki", "taki", "teki"]
    private static let hourEndings: Set<String> = ["da", "de", "ta", "te", "daki", "deki", "taki", "teki"]
    private static let genitiveParts: Set<String> = ["sabahin", "oglenin", "ogleninin", "ikindinin", "aksamin", "gecenin"]
    private static let hourFollowers: Set<String> = [
        "gibi", "civari", "civarinda", "civarlari", "civarlarinda", "sulari", "sularinda", "bucuk", "bucukta", "de", "da", "te", "ta"]
    /// "saat 8 ve 10da"
    private static let joiningWords: Set<String> = ["ve", "veya", "ya", "da", "de", "ile", "saat", "mi", "mu"]
    private static let units = ["dakika", "dk", "derece", "gun", "hafta", "saniye", "kilo", "km", "metre", "mm", "mili", "cm", "santi", "kisi", "yas", "saatlik", "saate", "saatte"]
    /// What may stand between the times of two days that are one stretch: "bu akşam ve yarın sabah".
    private static let wordsBetweenDays: Set<String> = joiningWords.union(nextDayWords).union(["yada", "bu", "gun", "gunu"])
    /// "öbür gün", "ertesi gün"
    private static let nextDayWords: Set<String> = ["obur", "ertesi"]
    private static let otherDayWords: Set<String> = ["hafta", "haftaya", "haftasonu", "ertesi", "obur"]
    private static let temperatureVerbs = ["dus", "gerile", "yuksel", "ulas", "iner", "inec", "inebil", "inmez"]
}
