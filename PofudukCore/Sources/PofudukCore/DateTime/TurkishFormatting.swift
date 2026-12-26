import Foundation

/// Locale-independent Turkish formatting (output is identical on iOS, macOS and Windows).
public enum TurkishFormatting {
    /// "14.00" style clock time in the given time zone.
    public static func clockTime(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d.%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// Rounded temperature as spoken text, e.g. "24 derece", "eksi 3 derece".
    public static func temperature(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded < 0 ? "eksi \(-rounded) derece" : "\(rounded) derece"
    }

    /// "4 ile 9 derece arasında", "eksi 2 ile 3 derece arasında", "5 derece civarında".
    public static func temperatureRange(_ low: Double, _ high: Double) -> String {
        let from = Int(low.rounded())
        if from == Int(high.rounded()) { return "\(temperature(low)) civarında" }
        return "\(from < 0 ? "eksi \(-from)" : "\(from)") ile \(temperature(high)) arasında"
    }

    /// Compact temperature for UI, e.g. "24°".
    public static func shortTemperature(_ value: Double) -> String {
        "\(Int(value.rounded()))°"
    }

    public static let weekdayNames = ["Pazar", "Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi"]
    public static let monthNames = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran",
                                    "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]

    /// "14 Kasım Cumartesi"
    public static func longDate(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.day, .month, .weekday], from: date)
        let month = monthNames[(c.month ?? 1) - 1]
        let weekday = weekdayNames[(c.weekday ?? 1) - 1]
        return "\(c.day ?? 1) \(month) \(weekday)"
    }

    /// "8 Aralık"
    public static func dayMonth(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.day, .month], from: date)
        return "\(c.day ?? 1) \(monthNames[(c.month ?? 1) - 1])"
    }

    /// "Salı"
    public static func weekday(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return weekdayNames[(calendar.component(.weekday, from: date)) - 1]
    }

    public static func conditionName(_ condition: WeatherCondition, isDay: Bool = true) -> String {
        switch condition {
        case .clear: return isDay ? "güneşli" : "açık"
        case .partlyCloudy: return "parçalı bulutlu"
        case .cloudy: return "bulutlu"
        case .fog: return "sisli"
        case .drizzle: return "çisentili"
        case .rain: return "yağmurlu"
        case .heavyRain: return "kuvvetli yağışlı"
        case .thunderstorm: return "gök gürültülü sağanaklı"
        case .snow: return "karlı"
        case .sleet: return "karla karışık yağmurlu"
        case .hail: return "dolu yağışlı"
        case .windy: return "rüzgârlı"
        }
    }
}

/// Minimal Turkish suffix helper for proper nouns (vowel harmony + consonant hardening).
public enum TurkishGrammar {
    private static let backVowels: Set<Character> = ["a", "ı", "o", "u"]
    private static let frontVowels: Set<Character> = ["e", "i", "ö", "ü"]
    private static let hardConsonants: Set<Character> = ["f", "s", "t", "k", "ç", "ş", "h", "p"]

    /// "İstanbul" → "İstanbul'da", "İzmir" → "İzmir'de", "Kars" → "Kars'ta", "Rize" → "Rize'de".
    public static func locative(_ word: String) -> String {
        "\(word)'\(consonant(word))\(vowel(word))"
    }

    /// "16.00'ya", "08.00'e": as the hour is read.
    static func dative(ofHour hour: Int) -> String {
        let ending: String
        switch hour {
        case 0, 9, 10, 19: ending = "a"
        case 6, 16: ending = "ya"
        case 2, 7, 12, 17, 20, 22: ending = "ye"
        default: ending = "e"
        }
        return String(format: "%02d.00'", hour) + ending
    }

    /// "İstanbul" → "İstanbul'dan", "İzmir" → "İzmir'den", "Kars" → "Kars'tan".
    public static func ablative(_ word: String) -> String {
        "\(word)'\(consonant(word))\(vowel(word))n"
    }

    private static func vowel(_ word: String) -> String {
        var last: Character?
        var previous: Character?   // nil after a vowel, too
        for letter in word.lowercased(with: Locale(identifier: "tr_TR")) {
            let vowel = letter == "y" && previous != nil ? "i" : plainVowel(letter)
            last = vowel ?? last
            previous = vowel == nil && letter.isLetter ? letter : nil
        }
        return (last.map { backVowels.contains($0) } ?? true) ? "a" : "e"
    }

    /// Places abroad have letters Turkish does not: "Tromsø", "Győr", "Reykjavík". (A "y" after a consonant is an "i": "Nancy'de".)
    private static func plainVowel(_ letter: Character) -> Character? {
        if backVowels.contains(letter) || frontVowels.contains(letter) { return letter }
        switch letter {
        case "ø", "ő": return "ö"
        case "ű": return "ü"
        default:
            let base = String(letter).decomposedStringWithCanonicalMapping.unicodeScalars.first.map(Character.init)
            return base.flatMap { backVowels.contains($0) || frontVowels.contains($0) ? $0 : nil }
        }
    }

    private static func consonant(_ word: String) -> String {
        word.lowercased(with: Locale(identifier: "tr_TR")).last.map { hardConsonants.contains($0) } == true ? "t" : "d"
    }
}
