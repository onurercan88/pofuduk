import Foundation

/// A name in a clip: whom Pofuduk greets, or who sends his regards. The only words of a clip that a user writes, so they can be nothing
/// but a name: a few letters and no swear word. Only `check` makes one. Never saved and never sent anywhere.
public struct ClipName: Equatable, Sendable {
    /// "Ayşe Nur"
    public let text: String

    private init(text: String) { self.text = text }

    public enum Refusal: CaseIterable, Sendable {
        case letters, tooShort, tooLong, unfit

        /// Beside the field.
        public var message: String {
            switch self {
            case .letters: return "İsimde yalnızca harf olabilir."
            case .tooShort: return "En az iki harf yazar mısın?"
            case .tooLong: return "Bu isim bana uzun geldi, kısaltır mısın?"
            case .unfit: return "Bunu söyleyemem, başka bir isim yazar mısın?"
            }
        }
    }

    /// Both nil: nothing was typed.
    public struct Check: Equatable, Sendable {
        public let name: ClipName?
        public let refusal: Refusal?
    }

    static let mostWords = 3, mostLetters = 24, fewestLetters = 2

    public static func check(_ typed: String) -> Check {
        guard typed.unicodeScalars.count <= 200 else { return Check(name: nil, refusal: .tooLong) }
        guard let words = tidied(typed) else { return Check(name: nil, refusal: .letters) }
        guard !words.isEmpty else { return Check(name: nil, refusal: nil) }
        let text = words.joined(separator: " ")
        if text.filter({ !isMark($0) && $0 != " " }).count < fewestLetters { return Check(name: nil, refusal: .tooShort) }
        if words.count > mostWords || text.count > mostLetters { return Check(name: nil, refusal: .tooLong) }
        if isUnfit(text) { return Check(name: nil, refusal: .unfit) }
        return Check(name: ClipName(text: text), refusal: nil)
    }

    // MARK: Spaces and capitals

    private static let turkish = Locale(identifier: "tr_TR")

    private static func isMark(_ character: Character) -> Bool { character == "'" || character == "-" }

    /// nil when something else than Latin letters, spaces, hyphens and apostrophes is in it.
    private static func tidied(_ typed: String) -> [String]? {
        var clean = String.UnicodeScalarView()
        for scalar in typed.precomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar {
            case "'", "’", "‘", "ʼ", "`", "´": clean.append("'")
            case "-", "‐", "‑", "–", "—", "−": clean.append("-")
            default:
                switch scalar.properties.generalCategory {
                case .format: break   // cannot be seen
                case .spaceSeparator, .control: clean.append(" ")
                default:
                    guard plain(scalar) != nil else { return nil }
                    clean.append(scalar)
                }
            }
        }
        let words = String(clean).split(separator: " ").map { cased($0) }.filter { !$0.isEmpty }
        // "Ayşe ve Ali", though the keyboard begins every word with a capital.
        return words.enumerated().map { i, word in i > 0 && ["ve", "ile"].contains(fold(word)) ? fold(word) : word }
    }

    /// "ışıl" → "Işıl", "AYŞE'NİN" → "Ayşe'nin", "o'neill" → "O'Neill". A mark that is not between two letters goes.
    private static func cased(_ word: Substring) -> String {
        var out = ""
        var before: Substring?
        for part in word.split(whereSeparator: isMark) {
            var isSuffix = false
            if let before {
                let mark = word[word.index(before: part.startIndex)]
                out.append(mark)
                isSuffix = mark == "'" && before.count > 1
            }
            out += isSuffix ? part.lowercased(with: turkish) : capitalized(String(part))
            before = part
        }
        return out
    }

    private static func capitalized(_ part: String) -> String {
        let first = String(part.prefix(1)), rest = String(part.dropFirst())
        let isMixed = first != first.lowercased(with: turkish) && rest != rest.uppercased(with: turkish)   // "McDonald"
        let capital = first.uppercased(with: turkish)
        let made = isMixed ? part : (capital.unicodeScalars.count == 1 ? capital : first) + rest.lowercased(with: turkish)   // "ß"
        return made.hasPrefix("I") ? dotted[fold(made)] ?? made : made
    }

    /// A keyboard in another language begins these with a capital I, which is the ı of "Işıl".
    private static let dotted = Dictionary(uniqueKeysWithValues: list("""
        İbo İbrahim İclal İdil İdris İffet İhsan İkbal İkra İlayda İlda İlhami İlhan İlkay İlke İlker İlkin İlknur İlyas İmge İmran İnan
        İnayet İnci İpek İrem İrfan İsa İsfendiyar İshak İskender İslam İsmail İsmet İzzet
        """).map { (fold($0), $0) })

    // MARK: Swear words

    /// Small letters a-z: "Çağrı" → "cagri".
    static func fold(_ text: String) -> String { text.unicodeScalars.map { plain($0) ?? "" }.joined() }

    private static let special = [
        "ı": "i", "ø": "o", "đ": "d", "ð": "d", "þ": "t", "ß": "ss", "æ": "ae", "œ": "oe", "ł": "l", "ħ": "h", "ŋ": "n", "ə": "e",
    ]

    /// The letter a-z behind a Latin one; nil for everything else.
    private static func plain(_ scalar: Unicode.Scalar) -> String? {
        if ("a"..."z").contains(scalar) { return String(scalar) }
        let small = String(scalar).lowercased(with: turkish)
        if let known = special[small] { return known }
        let parts = small.decomposedStringWithCanonicalMapping.unicodeScalars
        guard let first = parts.first, first >= "a", first <= "z",
              parts.dropFirst().allSatisfy({ $0.properties.generalCategory == .nonspacingMark }) else { return nil }
        return String(first)
    }

    // The lists are the same as in the Android app: small letters a-z, and no letter twice in a row ("siiik" is "sik").

    /// Words that nobody may be called.
    private static let bare = Set(list("""
        am ami amin amina amini amq amck amci amli aminakoy aminakor aminakorum aminakoyum aminakoyam mk aq mq
        anan anani ananin anana ananizi ananizin anasini anasinin anasina bacini bacina avradini ebeni ebenin sulaleni sulalesini ecdadini
        skm sktm skrm skrim sktr siktr oc oclar cuk cuku cukum cukumu dol sokuk sic sicti sictin sicmik ibnetor pezo
        kasar kasarlar kasarli kasarsin kasarim kancik kanciklar kanciksin kancigin kancigim nonos pis pedofil subyanci veledi
        domal yala yalat yalarim atirik bosal otuzbir otuzbirci yobaz yalaka dolandirici zibidi ucube cenabet gavur sisko kiro kro
        zenci cingen cingene ebleh denyo it itler itsin itin mal malsin inek ineksin ayi ayilar ayisin maymun maymunsun sigir dingil
        herif teki gebertirim defol kahrol belani
        katil katiler katilsin hain haini alah tanri seytan iblis azrail olum pk pkli ypg kck feto fetocu isid deas daes nazi
        vajina vagina seks seksi sex sexy porn dildo orgazm orgasm
        fuk fuku fukyu fukyou fukof fuker fuking faku fakyu fakyou fakof fackyou fck fckyou fcuk fvck stfu wtf
        arse shit shits shity shithead shitface bulshit biatch cunt cunts cock cocks cockhead cocksucker dickhead dickface dicksucker mydick bigdick
        suck sucks sucker blowjob handjob whore whores slut sluts sluty bastard bastards fagot fagots fag fags retard retards retarded
        idiot idiots moron morons stupid dumb dumbas jackas wanker twat tits prick loser mofo rapist pedo pedophile satan jerk homo lesbo lezbo
        scum arschloch hurensohn scheise fotze wichser schlampe
        """))

    /// The same, but only with their double letter: "As", "Niger" and "Bob" are names.
    private static let doubled = Dictionary(uniqueKeysWithValues: list("""
        ass asses asshole assholes sikko yarra yarram yarrami yarramin sittir sittirgit dallama dallamalar mallar pissin piss
        sillik silliklar silligin silliksin nigger niggers nigga niggas boobs
        """).map { (squeezed($0), $0) })

    /// What is done to somebody's "am".
    private static let verbs = list("""
        koyim koyiyim koyayim koyacam koyacagim koyarim koydu koydum koyduk kodu kodum koduk goyim goyiyim goyayim goyarim goydu goydum goyduk
        godum goduk sokim sokiyim sokayim sokarim soktum soktuk cakayim cakarim sicayim sicarim sicam sictim koyum koycam koyucam sokam sokucam
        """)

    /// Words that nobody may be called with an `ending` or a `second` word either: "piçler", "yarrağım", "kahpeoğlu".
    private static let roots = Set((verbs + verbs.map { "amina\($0)" } + list("""
        sik sikelim skim skerim zikeyim zikerim ziktir got gotlek pic bok kic yarak tasak dasak dalyarak penis
        orospu orosbu oruspu orusbu urospu urosbu oropsu orspu orosp ibne ibine ipne gavat gavad kavat godos pust
        pezevenk pezeveng pezevek kahpe kahbe kaltak surtuk fahise kevase yavsak yosma sirfinti asufte
        salak aptal gerizekali gerzek dangalak ahmak embesil budala andaval hiyar manyak lavuk mankafa avanak enayi keriz dumbuk
        durzu deyus sapik tecavuz porno pislik osuruk igrenc hoduk kopek esek okuz domuz hayvan geber
        serefsiz haysiyetsiz cibiliyetsiz namusuz karaktersiz onursuz ahlaksiz edepsiz terbiyesiz soysuz zekasiz beyinsiz kafasiz akilsiz
        alahsiz kitapsiz dinsiz imansiz hirsiz terorist hitler
        """)).flatMap { $0.count > 3 && $0.hasSuffix("k") ? [$0, $0.dropLast() + "g"] : [$0] })   // "yarak", "yarağım"

    /// Turkish endings, any number of them.
    private static let ending = try! NSRegularExpression(pattern: "^(?:" + list("""
        lar ler li lu lik luk lig lug siz suz ca ce cik cuk cig cug im um m in un imiz umuz miz muz iniz unuz i u e a yim yum ya ye
        si su sin sun siniz sunuz ni nu nin nun na ne da de dan den ta te tan ten nda nde dir dur tir tur gil os us
        """).joined(separator: "|") + ")*$")

    /// "piçoğlu", "ibnenin evladı", "yarrakkafalı"
    private static let second = try! NSRegularExpression(pattern: "^(?:n?[iu]n)?(?:ogl|kafa|surat|kurus|cocu|evlad|dolu)")

    /// What such a word may begin with.
    private static let beginnings = Set(list("""
        sikti siker sikey sikiy sikec sikic sikis siksin siksem siksen sikik sikim sikil sikme sikmi sikem sikek sikind sikdi sigtir sihtir sictir sictig
        hasikti hastir sktir sktig skeyi skiyi skice skik amcik amcig amcuk amsalak amk aminogl ananisi ananisk ananinam
        avrad avrat gotver gotogl gotele hiyaraga itogl esog esol eseogl kopogl ayiogl kerhane kerane genelev oldur
        fuck phuck motherf bitch pusy
        """))

    /// No name has these in it.
    private static let anywhere = Set(list("""
        orospu orospo orospc orospic orosbu oruspu orusbu urospu urosbu oropsu orspu orspc
        siktir siktim siktig sikerim sikeyim sikecem sikicem sikiyim yarak yarag kahpe gavat salak aptal
        aminisik aminiski aminiskm aminako aminago aminake aminaso amnako amunako minakoyi minakoya minakodu minakoydu naziler fuck ashole bitch
        """)).union(roots.filter { $0.count >= 6 })

    /// The same for short ones, only with their Turkish letters: "Alipiç", but not "Epic" or "Götürücü".
    private static let written = try! NSRegularExpression(pattern: "piç(?!ak)|puşt|göt[lv]|götü(?![a-lo-z])|amın[aı]|n[ıi]n am[ıi](?: |$)|dölü")

    /// Names, written with their own letters, that only look like one of these words.
    private static let names: Set<String> = [
        "amina", "ami", "amin", "amini", "annan", "boka", "dol", "cuk", "çuk", "ćuk", "kasar", "kassar", "gotti", "nazı", "kiro", "sisko", "ayi",
    ]

    /// No swear word is written like this, so none begins here: "Şıklar", "Bökeoğlu", "Öçal", "Kaancığım", "Gül Taş Aksu" (the whole word "taş").
    private static let harmless = ["şık", "bök", "öç", "kaan", "taş ", "ayış", "ay ", "eşe ", "yara "]

    /// The first three letters of all these words, to be done with most names at once.
    private static let starts = Set(bare.union(doubled.keys).union(roots).union(beginnings).union(anywhere).map { String($0.prefix(3)) })

    private static let vowels: Set<Character> = ["a", "e", "i", "u"]

    private static func list(_ words: String) -> [String] { words.split(whereSeparator: \.isWhitespace).map { String($0) } }

    private static func squeezed(_ word: String) -> String {
        var last: Character?
        return word.filter { letter in
            defer { last = letter }
            return letter != last
        }
    }

    private static func matches(_ expression: NSRegularExpression, _ text: String) -> Bool {
        expression.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)) != nil
    }

    /// The words are looked at as they are written ("aq") and as they sound ("siqtir").
    private static func isUnfit(_ text: String) -> Bool {
        let small = text.lowercased(with: turkish)
        if matches(written, small) { return true }
        let words = small.split(whereSeparator: { $0 == " " || isMark($0) }).map { String($0) }
        let folded = words.map(fold)
        let heard = folded.map {
            $0.replacingOccurrences(of: "q", with: "k").replacingOccurrences(of: "w", with: "v").replacingOccurrences(of: "x", with: "ks")
        }
        return isUnfit(words, folded) || heard != folded && isUnfit(words, heard)
    }

    /// Each word by itself, and joined with those behind it: "s ik", "geri zekalı".
    static func isUnfit(_ words: [String], _ spelled: [String]) -> Bool {
        for from in words.indices {
            let word = squeezed(spelled[from])
            if word.indices.dropLast(3).contains(where: { hasBeginning(word[$0...]) { anywhere.contains($0) } }) { return true }
            // Of a name only what goes on in the next word: "Amina Koyuncu" is fine, "Amina Koydum" is not.
            let name = names.contains(words[from]) ? word.count : 0
            var typed = "", before = 0
            for part in spelled[from...] {
                typed += part
                let run = squeezed(typed)
                if isSwearWord(run, typed, name: name, before: before), !harmless.contains(where: { "\(words[from]) ".hasPrefix($0) }) { return true }
                before = run.count
            }
        }
        return false
    }

    /// The first `name` letters of `run` are a name; the first `before` ones stand before its last word.
    private static func isSwearWord(_ run: String, _ typed: String, name: Int, before: Int) -> Bool {
        if run.count <= name { return false }
        if bare.contains(run) { return true }
        if let word = doubled[run], zip(word, word.dropFirst()).contains(where: { $0 == $1 && typed.contains("\($0)\($1)") }) { return true }
        return hasBeginning(run[...]) { head in
            guard head.count > name, let last = head.last else { return false }
            if beginnings.contains(head) { return true }
            guard roots.contains(head) else { return false }
            var rests = [String(run.dropFirst(head.count))]
            // "sikkafa": the last letter counts for both words.
            if typed.contains("\(last)\(last)") { rests.append("\(last)\(rests[0])") }
            return rests.contains { rest in
                // "Salakın" is no form of "salak", that is "salağın": "Sal Akın" is a name.
                let isEnding = head.count > before && !(head.count > 3 && last == "k" && rest.first.map(vowels.contains) == true)
                return matches(second, rest) || isEnding && matches(ending, rest)
            }
        }
    }

    private static func hasBeginning(_ run: Substring, _ isWord: (String) -> Bool) -> Bool {
        starts.contains(String(run.prefix(3))) && run.count > 1 && (2...run.count).contains { isWord(String(run.prefix($0))) }
    }
}
