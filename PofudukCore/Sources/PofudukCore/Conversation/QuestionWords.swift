import Foundation

/// The normalized words of a question and where its clauses end: what somebody says they do, or what the weather did, is
/// not what is asked about.
struct QuestionWords {
    private(set) var tokens: [String]
    /// The words right after a comma or a full stop. Speech has none.
    private(set) var pauses: Set<Int>

    /// `normalized`: small letters, without Turkish ones and without apostrophes.
    init(_ normalized: String) {
        var tokens: [String] = [], pauses: Set<Int> = [], word = "", isPause = false
        func close() {
            guard !word.isEmpty else { return }
            tokens.append(word)
            word = ""
        }
        var before: Character = " "
        for character in normalized {
            if character.isLetter || character.isNumber {
                if word.isEmpty, isPause { pauses.insert(tokens.count) }
                word.append(character)
                isPause = false
            } else {
                close()
                // Not the point of "10.00".
                if character.isWhitespace, ",.;:!?".contains(before) { isPause = true }
            }
            before = character
        }
        close()
        self.tokens = tokens
        self.pauses = pauses
    }

    func token(_ i: Int) -> String? { tokens.indices.contains(i) ? tokens[i] : nil }

    /// "4 ten 8 e kadar": the ending written apart from its number, as speech is written down, goes back to it.
    func withEndingsJoined() -> QuestionWords {
        var joined = self
        joined.tokens = []
        joined.pauses = []
        var i = 0
        while i < tokens.count {
            if pauses.contains(i) { joined.pauses.insert(joined.tokens.count) }
            if tokens[i].count <= 2, tokens[i].allSatisfy(\.isNumber), let ending = token(i + 1), Self.numberEndings.contains(ending),
               !(ending == "ya" && ["da", "de"].contains(token(i + 2) ?? "")) {
                joined.tokens.append(tokens[i] + ending)
                i += 2
            } else {
                joined.tokens.append(tokens[i])
                i += 1
            }
        }
        return joined
    }

    // MARK: - Clauses

    /// "Bu akşam maç var, …", "çıkıyorum, …", "çıkıp …", "evdeyiz, …"; not "var mı".
    func endsClause(_ i: Int) -> Bool {
        guard Self.clauseEnd.matches(tokens[i]), !isQuestion(i + 1), !isNextWeek(i) else { return false }
        // The verb of the question itself: "Akşam hava nasıl olacak yarın?", "Sabah mı yağacak akşam mı?".
        for k in stride(from: i - 1, through: 0, by: -1) {
            if asksAt(k) { return false }
            if Self.clauseEnd.matches(tokens[k]) || isPast(k) { break }
        }
        return true
    }

    /// "mı", "miyim"
    func isQuestion(_ i: Int) -> Bool { token(i).map { Self.questionWord.matches($0) } ?? false }

    /// "mı", "ne", "nasıl"
    func asksAt(_ i: Int) -> Bool { isQuestion(i) || Self.askingWords.contains(tokens[i]) }

    /// "yağdı", "yağmış", "soğuktu"
    func isPast(_ i: Int) -> Bool { !Self.notVerbs.contains(tokens[i]) && Self.pastVerb.matches(tokens[i]) }

    /// "çıkacağım", "gidiyoruz", "dönerim"
    func isFirstPerson(_ i: Int) -> Bool { isFirstPersonVerb(tokens[i]) }
    func isFirstPersonVerb(_ word: String) -> Bool { Self.firstPersonVerb.matches(word) }

    /// The verb of something people are going to do: "cuma gidiyorum", "cuma gidip", "pazar dönecekler", "pazar evdeyiz".
    func isPlan(_ i: Int) -> Bool {
        isFirstPerson(i) || Self.converb.matches(tokens[i]) || isSomewhere(i) || isPlanOfOthers(i)
    }

    /// "Arkadaşlar geliyor", "annemler dönecek": the plan of others.
    func isPlanOfOthers(_ i: Int) -> Bool { Self.travelling.matches(tokens[i]) && !isNextWeek(i) }

    /// "yağacak", "çıkacağım", "alayım", "giysem": about what is still to come.
    func isAhead(_ i: Int) -> Bool { (Self.futureVerb.matches(tokens[i]) || isFirstPerson(i)) && !isNextWeek(i) }

    /// "gelecek hafta", "gelecek cuma": no verb.
    private func isNextWeek(_ i: Int) -> Bool {
        tokens[i] == "gelecek" && Self.timesToCome.contains { (token(i + 1) ?? "").hasPrefix($0) }
    }

    /// The clauses, one after the other. A question ends one too: "Cuma yağar mı, Cumartesi pikniğe gideceğiz".
    var clauses: [Range<Int>] {
        var result: [Range<Int>] = [], start = 0
        for i in tokens.indices {
            let isQuestionsEnd = isQuestion(i) || (tokens[i] == "nasil" && !(token(i + 1) ?? "").hasPrefix("ol"))
                || (tokens[i].hasPrefix("ol") && token(i - 1) == "nasil")
            guard isQuestionsEnd || (endsClause(i) || isPast(i)) && !isQuestion(i + 1) else { continue }
            result.append(start..<(i + 1))
            start = i + 1
        }
        if start < tokens.count { result.append(start..<tokens.count) }
        return result
    }

    func asks(_ clause: Range<Int>) -> Bool { clause.contains(where: asksAt) }

    /// "dışarıdayım", "yoldayız": where the speaker is then.
    func isAway(_ i: Int) -> Bool { isFirstPerson(i) || isSomewhere(i) }
    func isSomewhere(_ i: Int) -> Bool { Self.whereabouts.matches(tokens[i]) }

    /// "Çıkmam lazım", "hazır olmamız gerek"; not "şemsiye lazım mı".
    func isDuty(_ i: Int) -> Bool {
        ["lazim", "gerek", "gerekiyor"].contains(tokens[i]) && !isQuestion(i + 1) && token(i - 1).map(Self.verbalNoun.matches) == true
    }

    /// "Çıkacağım", "çıkmam lazım", "çıkmalıyım", "çıksam", "çıkmak zorundayım", "kızım okula gidecek": somebody sets out or
    /// comes.
    func isGoing(_ i: Int) -> Bool {
        if isFirstPerson(i) || isDuty(i) || isSomewhere(i) || Self.mustGo.matches(tokens[i]) { return true }
        // "Yağmur gelecek mi?", "gelecek 3 saat"
        return isPlanOfOthers(i) && !isQuestion(i + 1) && !(tokens[i] == "gelecek" && token(i + 1).map(Self.isNumber) == true)
    }

    // MARK: - Words

    /// "3 saat içinde", "24 saat boyunca", "önümüzdeki 12 saatte": the unit of time at `i` is still to come. Not "son 24 saat içinde".
    func isToCome(_ i: Int, _ units: String...) -> Bool {
        guard i > 0, units.contains(where: tokens[i].hasPrefix) else { return false }
        // "1 saat 15 dakika": its last word says it all.
        if token(i + 1).map(Self.isNumber) == true, tokens[(i + 2)..<max(i + 2, min(i + 4, tokens.count))].contains(where: { $0.hasPrefix("dakika") || $0 == "dk" }) { return false }
        let isOver = tokens[max(0, i - 4)..<i].contains { $0 == "son" || $0 == "gecen" }
        return !isOver && (isWithin(i) || token(i + 1) == "boyunca" || isNamedToCome(i) || isStretchAlone(i))
    }

    /// "3 saat içinde"
    func isWithin(_ i: Int) -> Bool { ["icinde", "icerisinde"].contains(token(i + 1)) }

    /// "Peki 12 saat?", "Ya 24 saatte yağar mı?", "3 saat?"; not "Peki 3 saat sonra?".
    private func isStretchAlone(_ i: Int) -> Bool {
        let first = ["peki", "ya"].contains(tokens[0]) ? 1 : 0
        guard first < i, ["saat", "saatte", "saatlik", "dakika", "dakikada", "dk"].contains(tokens[i]), Self.isNumber(tokens[first]),
              tokens[first..<i].allSatisfy({ Self.isNumber($0) || $0 == "saat" }) else { return false }
        guard let next = token(i + 1) else { return true }
        return first == 1 && !Self.isNumber(next) && next != "gec" && !["sonra", "once", "evvel", "erken"].contains(where: next.hasPrefix)
    }

    /// "2 saat boyunca dışarıdayız", "Peki 2 saat yürüsem": how long something takes. When is said elsewhere, or not at all.
    func isLength(_ i: Int) -> Bool {
        guard !isWithin(i), !isNamedToCome(i) else { return false }
        return token(i + 1) == "boyunca" || (["saat", "dakika", "dk"].contains(tokens[i]) && token(i + 1) != nil)
    }

    /// "Saat beşte", "haftaya", "her gün", "işten çıkınca", "okuldan sonra", "çıkışta": what lasts "2 saat" does not begin now.
    var beginsLater: Bool {
        tokens.indices.contains { i in
            let word = tokens[i]
            return Self.hoursInWords.contains(word) || (["birde", "onda"].contains(word) && token(i - 1) == "saat")
                || word == "her" || word == "sonra" || ["hafta", "gunler", "cikis"].contains(where: word.hasPrefix)
                || (word != "boyunca" && Self.whenDone.matches(word))
        }
    }

    /// "önümüzdeki 12 saat", "gelecek bir buçuk saatte"; not "önümüzdeki hafta 3 saat", "misafir gelecek 2 saat sonra",
    /// "misafir gelecek, 2 saat".
    private func isNamedToCome(_ i: Int) -> Bool {
        var k = i - 1
        while k > 0, Self.isNumber(tokens[k]) || (k < i - 1 && tokens[k] == "saat") { k -= 1 }
        return k < i - 1 && ["onumuzdeki", "gelecek"].contains(tokens[k]) && !pauses.contains(k + 1) && token(i + 1)?.hasPrefix("sonra") != true
    }

    /// The number whose last word is at `i`: "3", "üç", "on beş", "yüz yirmi".
    static func count(_ tokens: [String], endingAt i: Int) -> Int? {
        guard tokens.indices.contains(i) else { return nil }
        guard numerals[tokens[i]] != nil else { return Int(tokens[i]) }
        var next = i, total = 0
        func value(_ range: Range<Int>) -> Int? { next >= 0 ? numerals[tokens[next]].flatMap { range.contains($0) ? $0 : nil } : nil }
        if let ones = value(1..<10) { total += ones; next -= 1 }
        if let tens = value(10..<100) { total += tens; next -= 1 }
        if value(100..<101) != nil { next -= 1; total += 100 * (value(2..<10) ?? 1) }
        return total
    }

    /// "3", "üç", "yarım", "buçuk"
    static func isNumber(_ word: String) -> Bool {
        numerals[word] != nil || Int(word) != nil || word == "yarim" || word.hasPrefix("bucuk")
    }

    /// A whole word of a pattern.
    private struct WordPattern {
        let pattern: String
        init(_ pattern: String) { self.pattern = "^(?:\(pattern))$" }
        func matches(_ word: String) -> Bool { word.range(of: pattern, options: .regularExpression) != nil }
    }

    private static let numberEndings: Set<String> = possessiveEndings.union(["da", "de", "ta", "te", "dan", "den", "tan", "ten", "a", "e", "ya", "ye", "i", "u", "yi", "yu",
                                                     "daki", "deki", "taki", "teki"])
    /// "ayın 14'ünde", "13'ünden", "sabahın 3'üne"
    static let possessiveEndings: Set<String> = ["inda", "inde", "unda", "unde", "sinda", "sinde", "ina", "ine", "una", "une", "sina", "sine",
                                                 "indan", "inden", "undan", "unden", "sindan", "sinden"]
    private static let numerals = ["bir": 1, "iki": 2, "uc": 3, "dort": 4, "bes": 5, "alti": 6, "yedi": 7, "sekiz": 8, "dokuz": 9, "on": 10,
                                   "yirmi": 20, "otuz": 30, "kirk": 40, "elli": 50, "altmis": 60, "yetmis": 70, "seksen": 80,
                                   "doksan": 90, "yuz": 100]
    /// What people say they do or what the weather did, by its first letters: too many nouns end like a verb ("nöbeti",
    /// "feribotu").
    private static let verbs = "yag|ol|git|gid|gel|cik|basla|dur|din|kesil|bit|in|dus|es|gec|kal|don|gor|kalk|uyan|islan|yuru|kos|art|azal|acil|sur|gurle|cak|bastir|al|ayril|unut|giy|usu|var|yap|gotur|as|bin|birak"
    /// Places and things that look like the past of a verb.
    private static let notVerbs: Set<String> = ["alti", "altin", "kalamis", "artemis", "almus", "oltu", "gelemis"]
    private static let pastVerb = WordPattern("((\(verbs)|yok)[aeiu]?|(\(verbs))[aeiu]?m[ae])[dt][iu](m|n|k|niz|nuz|lar|ler)?"
        + "|(\(verbs))[aeiu]?(m[ae])?m[iu]s(lar|ler)?|.+([iu]yordu|misti|mustu|acakti|ecekti).*"
        + "|(nasil|kac|ney|m[iu]y|soguk|sicak|ilik|serin|guzel|acik|.{3,}y)[dt][iu]")
    /// "çıkıcam", "gitcez" as people say and write them.
    private static let spokenFuture = ".+[iu]c[ae][mz]|(\(verbs))c[ae][mz]"
    /// "Önümüzdeki 1 saatte çıkacağım"; not "önümüzdeki 2 saatte koşacağım".
    func isSettingOut(_ i: Int) -> Bool { isGoing(i) && Self.travelVerb.matches(isDuty(i) ? tokens[i - 1] : tokens[i]) }

    /// "Maçım var", "maç başlıyor", "düğün başlayacak"; not "yağmur başlar", "yağış var".
    func isAppointment(_ i: Int) -> Bool {
        guard tokens[i] == "var" || tokens[i].hasPrefix("basl"), !isQuestion(i + 1), let what = token(i - 1) else { return false }
        return Self.appointments.contains(where: what.hasPrefix) || Self.ownThing.matches(what)
    }

    private static let firstPersonVerb = WordPattern(".+(acagi|ecegi|[iu]yoru|[iu]yo)[mz]|(\(verbs))[aeiu]?r[iu][mz]|\(spokenFuture)")
    private static let futureVerb = WordPattern(".+(acak|ecek)(lar|ler|s[iu]n.*)?|.+(acag|eceg).+|(\(verbs))[iu]?c[ae]k|(\(verbs))[aeiu]?([ae]y[iu]m|[ae]l[iu]m|s[ae][mk])")
    private static let atAPlace = ".+[dt][ae]y[iu][mz]"
    private static let whereabouts = WordPattern(atAPlace)
    private static let travelling = WordPattern("(git|gid|gel|don|cik|kal|ayril).*([iu]yor?|[aei]c[ae][kg]|[aei]rl[ae]r)(l[ae]r)?")
    private static let mustGo = WordPattern("(git|gel|don|cik|ayril|var|yetis)(m[ae]l[iu]y[iu][mz]|s[ae][mk])")
    private static let travelVerb = WordPattern("(git|gid|gel|don|cik|ayril|var|yetis).*")
    private static let ownThing = WordPattern(".+[iu]m([iu]z)?")
    private static let appointments = ["mac", "konser", "dugun", "nikah", "toplanti", "ders", "sinav", "antrenman", "randevu", "ucus", "ucag", "toren", "piknik"]
    private static let hoursInWords: Set<String> = ["ikide", "ucte", "dortte", "beste", "altida", "yedide", "sekizde", "dokuzda", "bucukta"]
    private static let whenDone = WordPattern(".+[iu]nc[ae]")
    private static let verbalNoun = WordPattern(".+m[ae]m([iu]z)?")
    private static let converb = WordPattern("(\(verbs))y?[iu]p")
    private static let clauseEnd = WordPattern("var|yok|biter|baslar|(soguk|sicak|ilik|serin|guzel|acik|kapali|yagisli|gunesli|bulutlu)m[iu]s|.+(acak|ecek|acag|eceg|iyor|uyor).*|.+[iu]yo([mnz]|nuz|lar)?|(\(verbs))y?[iu]c[ae]k(l[ae]r)?|(\(verbs))y?[iu]p|(\(verbs))[aeiu]?r[iu][mz]|\(spokenFuture)|\(atAPlace)")
    private static let askingWords: Set<String> = ["nasil", "kac", "kacta", "ne"]
    private static let timesToCome = ["hafta", "ay", "pazar", "sali", "carsamba", "persembe", "cuma"]
    private static let questionWord = WordPattern("m[iu](y[iu]m|y[iu]z|s[iu]n|s[iu]n[iu]z|d[iu]r)?")
}
