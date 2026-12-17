import Foundation

/// Which place a question names: a province, a city of the offline world list, or a name still to be looked up.
extension WeatherQueryParser {
    // MARK: - Provinces and cities

    /// After a name: it is a street or a square called after the city, not the city ("Bağdat Caddesi").
    private static let streetWords = ["cadde", "sokak", "sokag", "mahalle", "meydan", "bulvar", "koprusu", "carsisi"]
    /// A city name with an ending that is really a Turkish word ("limanın" is not "Lima'nın", "kabile" is a tribe).
    private static let notCityTokens: Set<String> = ["limanin", "kabile"]

    /// The province or city the question names. "İstanbul'dan Londra'ya" → the destination (dative) wins; otherwise a
    /// province before a city ("Ankara Kazan'da" is the district, not Kazan), and of two alike the one mentioned last.
    /// At most one of the two is returned. `cityPositions`: the words that are city names.
    func parseLocation(tokens: [String])
        -> (province: TurkishProvinces.Province?, city: WorldCities.City?, cityPositions: Set<Int>) {
        var matches: [(province: TurkishProvinces.Province?, city: WorldCities.City?, suffix: String)] = []
        var cityPositions: Set<Int> = []
        for (position, token) in tokens.enumerated() {
            for province in TurkishProvinces.all {
                let name = TurkishProvinces.normalize(province.name)
                guard token.hasPrefix(name) else { continue }
                let suffix = String(token.dropFirst(name.count))
                if Self.caseSuffixes.contains(suffix) { matches.append((province, nil, suffix)) }
            }
            // A city of several words starts here ("tel aviv'de" → "tel", "avivde").
            for entry in WorldCities.index {
                let words = entry.words
                let end = position + words.count
                guard end <= tokens.count, tokens[position].hasPrefix(words[0]),
                      Array(tokens[position..<(end - 1)]) == Array(words.dropLast()) else { continue }
                let last = tokens[end - 1]
                guard last.hasPrefix(words[words.count - 1]), !Self.notCityTokens.contains(last) else { continue }
                let suffix = String(last.dropFirst(words[words.count - 1].count))
                guard Self.caseSuffixes.contains(suffix),
                      !(end < tokens.count && Self.streetWords.contains(where: { tokens[end].hasPrefix($0) })) else { continue }
                matches.append((nil, entry.city, suffix))
                cityPositions.formUnion(position..<end)
            }
        }
        let chosen = matches.last { Self.dativeSuffixes.contains($0.suffix) }
            ?? matches.last { $0.province != nil } ?? matches.last
        return (chosen?.province, chosen?.city, cityPositions)
    }

    // MARK: - Names no list knows

    /// Endings a place name takes after an apostrophe ("Düsseldorf'ta", "Londra'dan", "Paris'in"), normalized.
    private static let mentionSuffixes: Set<String> = ["da", "de", "ta", "te", "dan", "den", "tan", "ten", "a", "e", "ya", "ye",
                                                       "in", "un", "nin", "nun", "i", "u", "yi", "yu", "daki", "deki", "taki", "teki"]
    private static let locativeParticles: Set<String> = ["da", "de", "ta", "te"]
    /// Words that are never a place, though they stand where one would.
    private static let notPlaces: Set<String> = [
        "sen", "ben", "biz", "siz", "onlar", "bunlar", "sunlar", "orada", "burada", "surada", "nerede", "neresi", "bana",
        "sana", "bize", "size", "pofuduk", "abi", "abla", "hocam", "kardes", "canim", "dostum", "arkadas", "usta", "efendim",
        "hanim", "bey", "turkiye", "dunya", "dunyada", "avrupa", "asya", "afrika", "amerika", "bolge", "bolgede", "sehir",
        "sehirde", "ulke", "yer", "disarida", "disari", "evde", "ev", "ise", "okul", "okulda", "iste", "cadde", "caddesi",
        "sokak", "sokagi", "mahalle", "mahallesi", "meydani", "bulvari", "koprusu"]
    /// Everyday words of a question that are not names, though no topic is read from them alone.
    private static let everydayWords: Set<String> = [
        "benim", "senin", "onun", "bizim", "sizin", "onlarin", "bunun", "sunun", "guncel", "genel", "saatlik", "gunluk",
        "haftalik", "aylik", "anlik", "anki", "detayli", "son", "canli", "bolgesel", "gunun", "haftanin", "buranin",
        "oranin", "buradaki", "oradaki", "yarinki", "bugunku", "aksamki", "sehrin", "ilin", "ilcenin", "cok", "kadar",
        "merak", "acaba", "piknik", "mac", "kosu", "dugun", "yuruyus", "bisiklet", "spor", "tatil", "yolculuk", "gezi",
        "kamp", "balik", "mangal", "cocuk", "cocugum", "cocuklar", "bebek", "bebegim", "kopek", "araba", "camasir",
        "deniz", "sahil", "plaj", "balkon", "park", "yol", "dag", "yayla", "tarla", "hastane", "sinav",
        "toplanti", "bulusma", "seyahat", "is", "gezmek", "cikmak",
        "zaman", "vakit", "misin", "miyim", "miyiz", "musun", "muyum", "soyle", "soyler", "soyledigi", "anlat",
        "goster", "bak", "bakar", "lutfen", "sence", "bence", "gibi", "icinde", "boyunca", "once", "az", "biraz", "pek",
        "en", "hic", "yine", "gene", "hala", "artik", "daha", "tekrar", "simdiki", "erken", "gec", "ici", "onumuzdeki",
        "gunlerde", "durum", "durumu", "durumunu", "uygun", "gerek", "gerekir", "lazim", "yuzde", "km", "saatte", "nedir",
        "neden", "hangi", "kim", "evet", "hayir", "tamam", "guzel", "kotu", "cikar", "acar", "diner", "gelir", "gider",
        "batimi", "dogumu", "analizi", "analizini", "gerekli", "sart", "peki", "hadi", "yani", "sey", "falan", "mesela",
        // Weather nouns that mean nothing to the topic rules on their own.
        "gunes", "gunesin", "sis", "pus", "puslu", "bulut", "bulutlu", "parcali", "kapali", "acik", "ilik", "ayaz", "don",
        "buz", "buzlanma", "sel", "toz", "polen", "gok", "gokyuzu", "ay", "yildiz", "basinc", "gorus", "nemli"]
    /// Endings of verbs ("yıkatmak", "ettim", "çıkacağım", "düzelecek"): not names.
    private static let verbEndings = ["mak", "mek", "acagim", "ecegim", "acagiz", "ecegiz", "acak", "ecek", "iyor",
                                      "uyor", "yorum", "yoruz", "ttim", "rdim", "ldim", "ndim", "rken", "ayim", "eyim",
                                      "mali", "meli"]
    /// "-da" after a voiced sound, "-ta" after a voiceless one ("Kadıköy'de", "Kaş'ta"): the endings a word can carry
    /// without an apostrophe ("kadıköyde hava").
    private static let locativeEndings = ["daki", "deki", "taki", "teki", "da", "de", "ta", "te"]
    private static let voiceless: Set<Character> = ["f", "s", "t", "k", "c", "h", "p"]

    /// A word the parser itself reads as part of a weather question (a topic, a day, a part of the day).
    private func isQuestionWord(_ token: String) -> Bool {
        let joined = " \(token) "
        func has(_ phrases: String...) -> Bool { phrases.contains { joined.contains(" \($0)") } }
        if resolveTopic(tokens: [token], date: nil, has: has).0 != .unknown { return true }
        return parseDate(tokens: [token], has: has) != nil || parseDayPart(tokens: [token], has: has) != nil
    }

    /// A word that belongs to asking about the weather or to everyday speech: not a name.
    private func isEverydayWord(_ token: String) -> Bool {
        token.count < 3 || token.first?.isNumber == true || Self.notPlaces.contains(token)
            || Self.everydayWords.contains(token) || isQuestionWord(token)
            || Self.verbEndings.contains { token.hasSuffix($0) }
    }

    /// "kadikoyde" → "kadikoy"; nil when the word carries no such ending.
    private func withoutLocative(_ token: String) -> String? {
        for ending in Self.locativeEndings where token.hasSuffix(ending) {
            let stem = String(token.dropLast(ending.count))
            guard stem.count >= 3, let last = stem.last else { continue }
            let hard = ending.hasPrefix("t")
            // "c" stands for both "c" and "ç" here, so it goes with either.
            if last == "c" || Self.voiceless.contains(last) == hard { return stem }
        }
        return nil
    }

    /// The name in the question that looks like a place but is in no offline list; the app looks it up, and what
    /// comes back must match it (`PlaceMention`). Only a weather question has one.
    ///
    /// A word with an apostrophe ending is a proper name ("Kadıköy'de"): not finding it is said. Without one, the
    /// name is only a guess (`isGuess`): the single word of the question that is no everyday word ("kadıköyde hava
    /// nasıl", "bodrum da yağmur var mı"), taken when a place is called exactly that and otherwise ignored. With two
    /// or more such words the question is a sentence about something else, and nothing is guessed.
    func placeMention(in text: String, topic: WeatherTopic, stormNames: Set<String> = [])
        -> (name: String, isGuess: Bool)? {
        guard topic != .unknown, !topic.isSmallTalk else { return nil }
        // "Yıldırım hava durumu": the lightning words that stand for a place are names here, not everyday words.
        func isEverydayWord(_ token: String) -> Bool { !stormNames.contains(token) && self.isEverydayWord(token) }
        let words = text.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "’") })
            .map(String.init)
        let turkish = Locale(identifier: "tr_TR")
        func named(_ name: String) -> String { name.lowercased(with: turkish).capitalized(with: turkish) }

        for word in words.reversed() {
            guard let apostrophe = word.firstIndex(where: { $0 == "'" || $0 == "’" }) else { continue }
            let stem = String(word[..<apostrophe])
            let ending = WorldCities.normalize(String(word[word.index(after: apostrophe)...]))
            let normalized = WorldCities.normalize(stem)
            guard Self.mentionSuffixes.contains(ending), normalized.count >= 3, normalized.allSatisfy({ $0.isLetter }),
                  !Self.notPlaces.contains(normalized), !isCalendarOrFiller(normalized) else { continue }
            return (named(stem), false)
        }

        let normalized = words.map { WorldCities.normalize($0) }
        let unknown = words.indices.filter {
            !words[$0].contains("'") && !words[$0].contains("’") && !isEverydayWord(normalized[$0])
        }
        guard unknown.count == 1, let index = unknown.first else { return nil }
        let next = index + 1 < words.count ? normalized[index + 1] : ""
        guard !Self.streetWords.contains(where: { next.hasPrefix($0) }) else { return nil }
        var stem = words[index]
        var bare = normalized[index]
        // Before "da/de" or "için" the word is the name as it stands ("Gökçeada da").
        if !Self.locativeParticles.contains(next), next != "icin", let shorter = withoutLocative(bare) {
            stem = String(stem.dropLast(bare.count - shorter.count))
            bare = shorter
        }
        guard bare.allSatisfy({ $0.isLetter }), !isEverydayWord(bare) else { return nil }
        return (named(stem), true)
    }

    /// A day, a month or a word like "hava": never a name, apostrophe or not ("Cumartesi'ye", "Kasım'da").
    private func isCalendarOrFiller(_ token: String) -> Bool {
        let joined = " \(token) "
        func has(_ phrases: String...) -> Bool { phrases.contains { joined.contains(" \($0)") } }
        return isStructural(token) || Self.weatherWords.contains(token)
            || parseDate(tokens: [token], has: has) != nil || parseDayPart(tokens: [token], has: has) != nil
    }
}
