import Foundation

/// One spoken word: its place in `SpokenWordsText.text` and the piece of the subtitle it stands for.
public struct SpokenWord: Equatable, Sendable {
    public let text: String
    public let spoken: TextRange
    public let subtitle: TextRange
}

/// A sentence spelled out for the on-device voice: small letters and . , ! ? : ; ( ) " ' only, single spaces, every word with a
/// letter in it, and . ! ? at the end. Empty when there is nothing to say. Ranges are UTF-16 offsets.
public struct SpokenWordsText: Equatable, Sendable {
    public let subtitle: String
    public let text: String
    public let words: [SpokenWord]
}

/// Second step after `SpeechTextNormalizer`, for the on-device voice only: that voice knows letters, not digits, units,
/// abbreviations or foreign letters. The scanner follows `tools/voice/spoken_words.py` line by line (and so does the Kotlin
/// twin): change the three together, `spoken-cases.json` holds them to the same answers. No regular expressions, because the two
/// platforms' engines disagree about word borders.
public enum SpokenWords {
    public static func spoken(_ sentence: String) -> SpokenWordsText {
        let first = SpeechTextNormalizer.spoken(sentence)
        var scanner = Scanner(first.text)
        scanner.run()
        var words: [SpokenWord] = []
        var text = ""
        var length = 0
        for piece in scanner.pieces {
            let a = first.subtitleRange(for: TextRange(location: piece.start, length: 1))
            let b = first.subtitleRange(for: TextRange(location: piece.end - 1, length: 1))
            let from = min(a.location, b.location)
            let subtitle = TextRange(location: from, length: max(a.location + a.length, b.location + b.length) - from)
            for word in piece.text.split(separator: " ", omittingEmptySubsequences: false) {
                if !words.isEmpty { text += " "; length += 1 }
                let spoken = TextRange(location: length, length: word.utf16.count)
                words.append(SpokenWord(text: String(word), spoken: spoken, subtitle: subtitle))
                text += word
                length += spoken.length
            }
        }
        return SpokenWordsText(subtitle: sentence, text: text, words: words)
    }
}

/// Turkish number words. Works on digit strings, never on `Int`: the watch's `Int` has 32 bits.
enum TurkishNumbers {
    private static let ones = ["sıfır", "bir", "iki", "üç", "dört", "beş", "altı", "yedi", "sekiz", "dokuz"]
    private static let tens = ["", "on", "yirmi", "otuz", "kırk", "elli", "altmış", "yetmiş", "seksen", "doksan"]
    private static let scale = ["", "bin", "milyon", "milyar"]
    private static let ordinals = [
        "sıfır": "sıfırıncı", "bir": "birinci", "iki": "ikinci", "üç": "üçüncü", "dört": "dördüncü", "beş": "beşinci",
        "altı": "altıncı", "yedi": "yedinci", "sekiz": "sekizinci", "dokuz": "dokuzuncu", "on": "onuncu", "yirmi": "yirminci",
        "otuz": "otuzuncu", "kırk": "kırkıncı", "elli": "ellinci", "altmış": "altmışıncı", "yetmiş": "yetmişinci",
        "seksen": "sekseninci", "doksan": "doksanıncı", "yüz": "yüzüncü", "bin": "bininci", "milyon": "milyonuncu",
        "milyar": "milyarıncı",
    ]

    /// Leading zeros are spoken ("04" → "sıfır dört"); a number too long to name is read digit by digit.
    static func cardinal(_ digits: String) -> String {
        let all = digits.unicodeScalars.map { Int($0.value) - 48 }
        let zeros = all.prefix { $0 == 0 }.count
        if zeros == all.count || all.count - zeros > 12 { return all.map { ones[$0] }.joined(separator: " ") }
        var out = [String](repeating: ones[0], count: zeros)
        var d = Array(all.dropFirst(zeros))
        d = [Int](repeating: 0, count: (3 - d.count % 3) % 3) + d
        let groups = d.count / 3
        for g in 0..<groups {
            let (h, t, o) = (d[3 * g], d[3 * g + 1], d[3 * g + 2])
            let name = scale[groups - 1 - g]
            if h == 0 && t == 0 && o == 0 { continue }
            if h > 0 { out += (h > 1 ? [ones[h]] : []) + ["yüz"] }
            if t > 0 { out.append(tens[t]) }
            if o > 0 && !(name == "bin" && o == 1 && h == 0 && t == 0) { out.append(ones[o]) }
            if !name.isEmpty { out.append(name) }
        }
        return out.joined(separator: " ")
    }

    static func ordinal(_ digits: String) -> String {
        var words = cardinal(digits).components(separatedBy: " ")
        words[words.count - 1] = ordinals[words[words.count - 1]] ?? words[words.count - 1]
        return words.joined(separator: " ")
    }
}

private struct Scanner {
    struct Piece { var text: String; let start: Int; var end: Int }
    private(set) var pieces: [Piece] = []

    /// One entry per UTF-16 unit. Half of a surrogate pair becomes U+FFFD, which is neither a letter nor a digit, so emoji go.
    private let raw: [Unicode.Scalar]
    private let c: [Unicode.Scalar]
    private var pre = ""

    init(_ text: String) {
        raw = text.utf16.map { Unicode.Scalar($0) ?? "\u{FFFD}" }
        c = raw.map { Self.clean[$0] ?? $0 }
    }

    // MARK: Words the voice would read wrongly

    private static let names: [Unicode.Scalar: String] = [
        "a": "a", "b": "be", "c": "ce", "ç": "çe", "d": "de", "e": "e", "f": "fe", "g": "ge", "ğ": "ğe", "h": "he", "ı": "ı",
        "i": "i", "j": "je", "k": "ke", "l": "le", "m": "me", "n": "ne", "o": "o", "ö": "ö", "p": "pe", "r": "re", "s": "se",
        "ş": "şe", "t": "te", "u": "u", "ü": "ü", "v": "ve", "y": "ye", "z": "ze", "q": "kü", "w": "ve", "x": "iks",
    ]
    private static let phraseList: [(String, String)] = [
        ("Paris Saint-Germain", "pari sen jermen"), ("Bayern Munich", "bayern münih"), ("Los Angeles", "los anceles"),
        ("Omonia 29M", "omonia yirmi dokuz mayıs"), ("MAC³PARK", "mak park"), ("Manchester", "mançester"),
        ("Washington", "vaşington"), ("Liverpool", "liverpul"), ("sweatshirt", "svetşört"), ("Sweatshirt", "svetşört"),
        ("Naxçıvan", "nahçıvan"), ("New York", "niv york"), ("Chelsea", "çelsi"), ("Leipzig", "laypzig"), ("Schalke", "şalke"),
        ("Chicago", "şikago"), ("St Joseph", "sent cozef"), ("Dr.", "doktor"), ("St.", "sankt"), ("St", "sent"), ("D.", "dom"),
    ]
    private static let phrases: [(key: [Unicode.Scalar], spoken: String)] = phraseList
        .map { (key: Array($0.0.unicodeScalars), spoken: $0.1) }.sorted { $0.key.count > $1.key.count }
    /// Phrases that mean something else at the end of the text.
    private static let notLast: Set<String> = ["sent", "dom", "sankt"]
    private static let capitals = [
        "FC": "fe ce", "FK": "fe ke", "SK": "se ke", "SFK": "se fe ke", "UEFA": "uefa", "NOAA": "noa", "ICON": "ikon", "GEM": "gem",
        "CAPE": "keyp", "CIN": "sin", "CSKA": "ceska", "ETO": "eto", "UNA": "una", "UTA": "uta", "ADO": "ado", "OFI": "ofi",
        "NEC": "nek", "PEC": "pek", "DAC": "dats", "MOL": "mol", "JYSK": "yusk", "GAIS": "gais", "II": "iki", "III": "üç",
        "ENSO": "enso",
    ]
    /// Names whose first letter is a foreign I (dotted), not the Turkish ı.
    private static let foreign = ["istra", "ivan", "ibrox", "iduna", "ion", "iraklis", "idrottsparken", "illovszky", "imps", "innsbruck"]
    /// Longest first.
    private static let units: [(key: [Unicode.Scalar], spoken: String)] = [
        ("°C/km", "derece bölü kilometre"), ("°C", "derece"), ("°", "derece"), ("mm", "milimetre"), ("cm", "santimetre"),
        ("km", "kilometre"), ("m", "metre"), ("K", "kelvin"),
    ].map { (Array($0.0.unicodeScalars), $0.1) }
    private static let hourly: [[Unicode.Scalar]] = ["km/saat", "km/sa"].map { Array($0.unicodeScalars) }
    private static let perUnits: [(key: [Unicode.Scalar], spoken: String)] = [
        ("km/saat", "kilometre bölü saat"), ("km/sa", "kilometre bölü saat"), ("kilometre/saat", "kilometre bölü saat"),
        ("metre/saniye", "metre bölü saniye"),
    ].map { (Array($0.0.unicodeScalars), $0.1) }
    /// Words written out from a sign: their suffix joins them ("°C'de" → "derecede"), a name keeps its apostrophe.
    private static let glued: Set<String> = [
        "hektopaskal", "kilogram", "saniye", "derece", "metre", "kilometre", "milimetre", "santimetre", "kelvin", "sıfır", "delta",
    ]
    private static let folds: [Unicode.Scalar: String] = [
        "â": "a", "î": "i", "û": "u", "ø": "ö", "ő": "ö", "œ": "ö", "ű": "ü", "ä": "e", "æ": "e", "å": "o", "š": "ş", "ș": "ş",
        "ś": "s", "č": "ç", "ć": "ç", "ž": "j", "ż": "j", "ź": "z", "ñ": "ny", "ț": "ts", "ţ": "ts", "ł": "l", "đ": "c", "ð": "d",
        "þ": "t", "ß": "ss", "ə": "e", "ħ": "h", "ŋ": "n", "w": "v", "q": "k", "x": "ks",
    ]
    private static let clean: [Unicode.Scalar: Unicode.Scalar] = [
        "’": "'", "‘": "'", "ʼ": "'", "´": "'", "`": "'", "“": "\"", "”": "\"", "„": "\"", "«": "\"", "»": "\"", "–": "-",
        "—": "-", "−": "-", "…": ".", "\u{00A0}": " ", "\t": " ", "\n": " ", "\r": " ",
    ]
    private static let vowels: Set<Unicode.Scalar> = ["a", "e", "ı", "i", "o", "ö", "u", "ü"]
    private static let carpi = Array("çarpı".unicodeScalars)

    // MARK: Letters

    private static func isDigit(_ s: Unicode.Scalar) -> Bool { s >= "0" && s <= "9" }
    private static func isLetter(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }
    private static func isCapital(_ s: Unicode.Scalar) -> Bool { s.properties.generalCategory == .uppercaseLetter }
    private static func isSmall(_ s: Unicode.Scalar) -> Bool { s.properties.generalCategory == .lowercaseLetter }
    private static func isAlnum(_ s: Unicode.Scalar) -> Bool { isDigit(s) || isLetter(s) }

    private static func low(_ s: Unicode.Scalar) -> Unicode.Scalar {
        if s == "İ" { return "i" }
        if s == "I" { return "ı" }
        return plainLow(s)
    }
    /// Lower case without the Turkish i/ı rule.
    private static func plainLow(_ s: Unicode.Scalar) -> Unicode.Scalar { s.properties.lowercaseMapping.unicodeScalars.first ?? s }

    /// One letter in the voice's alphabet; "" when it has no counterpart there.
    private static func fold(_ letter: Unicode.Scalar) -> String {
        let s = low(letter)
        if "çğıöşü".unicodeScalars.contains(s) { return String(s) }
        if s >= "a" && s <= "z" && s != "w" && s != "q" && s != "x" { return String(s) }
        if let known = folds[s] { return known }
        return String(s).decomposedStringWithCompatibilityMapping.unicodeScalars
            .filter { $0 >= "a" && $0 <= "z" }.map { folds[$0] ?? String($0) }.joined()
    }

    private static func glue(_ word: String, _ suffix: String) -> String {
        guard let first = suffix.unicodeScalars.first else { return word }
        return (word.hasSuffix("dört") && vowels.contains(first) ? word.dropLast() + "d" : word) + suffix
    }

    /// One run of letters as spoken words. `alone`: no suffix follows.
    private static func word(_ w: [Unicode.Scalar], alone: Bool = true) -> String {
        if let known = capitals[string(w)] { return known }
        if w.allSatisfy(isCapital) {
            if w.count == 1 {
                let dotless = ["I": "ı", "Q": "q", "W": "w", "X": "x"] as [Unicode.Scalar: Unicode.Scalar]
                let letter = dotless[w[0]].map { String($0) } ?? fold(w[0])
                return letter.unicodeScalars.count == 1 ? names[letter.unicodeScalars.first!] ?? fold(w[0]) : fold(w[0])
            }
            if w.count <= 5 {
                let base: [Unicode.Scalar] = w.map { capital in
                    let s = capital == "I" ? "i" : low(capital)
                    return s == "w" || s == "q" || s == "x" ? s : fold(s).unicodeScalars.first ?? "x"
                }
                let v = base.map { vowels.contains($0) }
                var run = 0, longest = 0
                for isVowel in v { run = isVowel ? 0 : run + 1; longest = max(longest, run) }
                if w.count <= 3 || !v.contains(true) || !(v[0] || v[1]) || longest >= 3 {
                    return base.map { names[$0] ?? String($0) }.joined(separator: " ")
                }
            }
        }
        if alone, w.count == 1, let name = names[low(w[0])], !vowels.contains(low(w[0])) { return name }
        var out = ""
        for (i, s) in w.enumerated() {
            guard s == "I" else { out += fold(s); continue }
            // A capital I is Turkish ı ("ISPARTA"), except inside a mixed word ("TransINVEST") or at the start of a foreign name.
            let next = string(Array(w[(i + 1)...])).decomposedStringWithCanonicalMapping.unicodeScalars.map(low).first(where: vowels.contains)
            let inner = i > 0 && w.contains(where: isSmall)
            let soft = next.map { "eiöü".unicodeScalars.contains($0) } ?? false
            let small = string(w.map(plainLow))
            let start = i == 0 && (soft && !(w.count > 1 && isCapital(w[1])) || foreign.contains(where: small.hasPrefix))
            out += inner || start ? "i" : "ı"
        }
        return out
    }

    private static func string(_ scalars: [Unicode.Scalar]) -> String {
        var s = String.UnicodeScalarView()
        s.append(contentsOf: scalars)
        return String(s)
    }

    // MARK: Looking ahead

    private func at(_ i: Int) -> Unicode.Scalar { i >= 0 && i < c.count ? c[i] : " " }
    private func digit(_ i: Int) -> Bool { Self.isDigit(at(i)) }
    private func letter(_ i: Int) -> Bool { Self.isLetter(at(i)) }
    private func capital(_ i: Int) -> Bool { Self.isCapital(at(i)) }
    private func alnum(_ i: Int) -> Bool { Self.isAlnum(at(i)) }
    private static func matches(_ key: [Unicode.Scalar], _ text: [Unicode.Scalar], _ i: Int) -> Bool {
        i >= 0 && i + key.count <= text.count && !key.indices.contains { text[i + $0] != key[$0] }
    }
    private func starts(_ key: [Unicode.Scalar], _ i: Int) -> Bool { Self.matches(key, c, i) }

    private mutating func put(_ text: String, _ start: Int, _ end: Int) {
        guard text.unicodeScalars.contains(where: Self.isLetter) else { return }
        pieces.append(Piece(text: pre + text, start: start, end: end))
        pre = ""
    }
    private mutating func tail(_ mark: Unicode.Scalar) {
        guard let last = pieces.last?.text.unicodeScalars.last else { return }
        if mark == "." || mark == "!" || mark == "?", last == "," || last == ";" || last == ":" {
            pieces[pieces.count - 1].text.removeLast()
        }
        pieces[pieces.count - 1].text += String(mark)
    }

    /// Digits with Turkish thousand points: "7.100" → "7100".
    private func digits(_ i: Int) -> (String, Int) {
        var j = i
        while digit(j) { j += 1 }
        if (1...3).contains(j - i) {
            while at(j) == ".", digit(j + 1), digit(j + 2), digit(j + 3), !digit(j + 4) { j += 4 }
        }
        return (Self.string(c[i..<j].filter { $0 != "." }), j)
    }
    /// "'ye" → ("ye", end)
    private func ending(_ i: Int) -> (String, Int) {
        guard at(i) == "'", letter(i + 1) else { return ("", i) }
        var j = i + 1
        while letter(j) { j += 1 }
        return (c[(i + 1)..<j].map(Self.fold).joined(), j)
    }
    private func number(_ i: Int) -> (whole: String, part: String?, end: Int) {
        let (whole, j) = digits(i)
        guard at(j) == ",", digit(j + 1) else { return (whole, nil, j) }
        var k = j + 1
        while digit(k) { k += 1 }
        return (whole, Self.string(Array(c[(j + 1)..<k])), k)
    }
    private func say(_ whole: String, _ part: String?, _ suffix: String, percent: Bool) -> String {
        guard let part, part.contains(where: { $0 != "0" }) else { return Self.glue(TurkishNumbers.cardinal(whole), suffix) }
        if part == "5", suffix.isEmpty, !percent {
            return whole.contains { $0 != "0" } ? TurkishNumbers.cardinal(whole) + " buçuk" : "yarım"
        }
        return Self.glue(TurkishNumbers.cardinal(whole) + " virgül " + TurkishNumbers.cardinal(part), suffix)
    }
    /// The full stop of "5. gün" and "1. FC".
    private func isOrdinalDot(_ j: Int) -> Bool {
        guard at(j) == ".", at(j + 1) == " " else { return false }
        var k = j + 1
        while k < c.count, at(k) == " " { k += 1 }
        guard k < c.count, letter(k) else { return false }
        return !capital(k) || at(k) == "F" && at(k + 1) == "C" && !alnum(k + 2)
    }
    /// The dash of a range between two numbers, spaces allowed: the place of the second number.
    private func rangeDash(_ j: Int) -> Int? {
        var k = at(j) == " " ? j + 1 : j
        guard at(k) == "-" else { return nil }
        k += at(k + 1) == " " ? 2 : 1
        return digit(k) ? k : nil
    }
    private func unit(_ i: Int) -> (String, Int)? {
        for (key, spoken) in Self.units where starts(key, i) && !alnum(i + key.count) && at(i + key.count) != "/" {
            return (spoken, i + key.count)
        }
        return nil
    }

    // MARK: The scan

    mutating func run() {
        var i = 0
        while i < c.count {
            if at(i) == " " {
                if at(i + 1) == "-", at(i + 2) == " " {
                    if let last = pieces.last?.text.unicodeScalars.last, !",.;:!?".unicodeScalars.contains(last) { tail(",") }
                    i += 2
                } else {
                    i += 1
                }
                continue
            }
            if let next = phrase(i) ?? signedNumber(i) ?? sign(i) ?? letters(i) { i = next; continue }
            mark(i)
            i += 1
        }
        guard let last = pieces.last?.text else { return }
        let closed = last.unicodeScalars.reversed().first { !"\"')".unicodeScalars.contains($0) }
        if closed != ".", closed != "!", closed != "?" {
            var text = last
            while let end = text.unicodeScalars.last, ",;:- ".unicodeScalars.contains(end) { text.removeLast() }
            pieces[pieces.count - 1].text = text + "."
        }
    }

    private mutating func phrase(_ i: Int) -> Int? {
        guard !alnum(i - 1), let hit = Self.phrases.first(where: {
            Self.matches($0.key, raw, i) && !(Self.isAlnum($0.key[$0.key.count - 1]) && alnum(i + $0.key.count))
        }) else { return nil }
        let end = i + hit.key.count
        if Self.notLast.contains(hit.spoken), end >= c.count { return nil }
        put(hit.spoken, i, end)
        let (suffix, j) = ending(end)
        if !suffix.isEmpty {
            pieces[pieces.count - 1].text += "'" + suffix
            pieces[pieces.count - 1].end = j
        }
        return j
    }

    /// A number with everything that belongs to it: sign, percent, range, ordinal point, suffix and unit.
    private mutating func signedNumber(_ start: Int) -> Int? {
        var i = start
        var head = ""
        if at(i) == "+" || at(i) == "-", !alnum(i - 1), at(i - 1) != ")", digit(i + 1) || at(i + 1) == "%" && digit(i + 2) {
            head = at(i) == "+" ? "artı " : "eksi "
            i += 1
        }
        let percent = at(i) == "%" && digit(i + 1)
        if percent { head += "yüzde "; i += 1 }
        guard digit(i) else { return nil }
        var (whole, part, j) = number(i)
        if let k = rangeDash(j) {
            let second = number(k)
            if part == nil, second.part == nil, isOrdinalDot(second.end) {
                put(head + TurkishNumbers.ordinal(whole) + " ila " + TurkishNumbers.ordinal(second.whole), start, second.end + 1)
                return second.end + 1
            }
            head += say(whole, part, "", percent: percent) + " ila "
            (whole, part, j) = second
        } else if part == nil, isOrdinalDot(j) {
            put(head + TurkishNumbers.ordinal(whole), start, j + 1)
            return j + 1
        }
        let e = at(j) == " " ? j + 1 : j
        for key in Self.hourly where starts(key, e) && !alnum(e + key.count) {     // 12 km/sa → saatte on iki kilometre
            let (suffix, end) = ending(e + key.count)
            put("saatte " + head + say(whole, part, "", percent: percent) + " " + Self.glue("kilometre", suffix), start, end)
            return end
        }
        let (own, end) = ending(j)
        put(head + say(whole, part, own, percent: percent), start, end)
        let u = at(end) == " " ? end + 1 : end
        guard own.isEmpty, let (name, after) = unit(u) else { return end }
        let (suffix, last) = ending(after)
        put(Self.glue(name, suffix), u, last)
        return last
    }

    /// A unit without a number: "°C'de", "(km)".
    private mutating func sign(_ i: Int) -> Int? {
        let found = unit(i)
        let inBrackets = at(i - 1) == "(" && found.map { at($0.1) == ")" } ?? false
        guard at(i) == "°" || inBrackets else { return nil }
        let (name, after) = found ?? ("derece", i + 1)
        let (suffix, end) = ending(after)
        put(Self.glue(name, suffix), i, end)
        return end
    }

    private mutating func letters(_ i: Int) -> Int? {
        guard letter(i) else { return nil }
        if capital(i), at(i + 1) == ".", capital(i + 2), at(i + 3) == "." {         // A.Ş.  J.K.
            var j = i
            var out: [String] = []
            while capital(j), at(j + 1) == "." { out.append(Self.word([c[j]])); j += 2 }
            put(out.joined(separator: " "), i, j)
            return j
        }
        var j = i
        while letter(j) { j += 1 }
        if Array(c[i..<j]) != Self.carpi {                                          // step 1 glues it: 2çarpıCAPE
            if starts(Self.carpi, i), capital(i + 5) {
                j = i + 5
            } else if let k = (i + 1..<max(j, i + 1)).first(where: { $0 + 5 <= j && starts(Self.carpi, $0) }), capital(k - 1) {
                j = k
            }
        }
        for (key, spoken) in Self.perUnits where i + key.count <= c.count && !alnum(i + key.count)
            && Self.matches(key, c[i..<(i + key.count)].map(Self.plainLow), 0) {
            let (suffix, end) = ending(i + key.count)
            put(Self.glue(spoken, suffix), i, end)
            return end
        }
        let (suffix, after) = ending(j)
        var spoken = Self.word(Array(raw[i..<j]), alone: suffix.isEmpty)
        if !suffix.isEmpty { spoken = Self.glued.contains(spoken) ? Self.glue(spoken, suffix) : spoken + "'" + suffix }
        let initial = j - i == 1 && capital(i) && at(j) == "." && suffix.isEmpty && j + 1 < c.count   // "J. Name" ends no sentence
        let end = initial ? j + 1 : after
        put(spoken, i, end)
        return end
    }

    private mutating func mark(_ i: Int) {
        let ch = at(i)
        switch ch {
        case "=": put("eşittir", i, i + 1)
        case "+": put("artı", i, i + 1)
        case "&": put("ve", i, i + 1)
        case "%": put("yüzde", i, i + 1)
        case "." where digit(i - 1) && digit(i + 1) || letter(i - 1) && Self.isSmall(at(i + 1)): put("nokta", i, i + 1)
        case ":" where digit(i - 1) && digit(i + 1): break
        case "(": pre += "("
        case "\"" where (at(i - 1) == " " || at(i - 1) == "(") && at(i + 1) != " ": pre += "\""
        case ",", ".", "!", "?", ":", ";", ")", "\"": tail(ch)
        default: break
        }
    }
}
