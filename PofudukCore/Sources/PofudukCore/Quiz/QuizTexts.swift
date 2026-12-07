import Foundation

/// The Turkish words of the quiz. Spoken sentences go through `SpeechTextNormalizer` like all of Pofuduk's.
public enum QuizTexts {
    public static let cardTitle = "Bilgi Yarışması"
    public static let cardSubtitle = "Ne kadar meteoroloji biliyorsun? Pofuduk ile kendini dene!"
    public static let gameTitle = "Pofuduk Meteoroloji Bilgi Yarışması"

    public static let timeoutMessage =
        "Zaman doldu! Bu soruda biraz daha hızlı olmalıydın. Ama üzülme, yeni bir turda yeniden deneyebiliriz!"
    public static let wrongMessage =
        "Ahh, bu kez olmadı! Doğru cevabı birlikte öğrenelim. Ama dikkat et, bütün turun puanı sıfırlandı!"
    public static let jokerMessage = "İşte sana küçük bir yardım! İki yanlış seçeneği eledim. Şimdi karar senin!"
    public static let successMessage = "İnanılmaz! Sen artık Pofuduk'un Baş Meteoroloğusun!"
    public static let championTitle = "Pofuduk'un Baş Meteoroloğu"
    public static let expiredWhileAway = "Süre, sen uygulamadan ayrıyken doldu."

    public static let jokerAvailable = "50/50 Joker – 1 Hak"
    public static let jokerSpent = "Joker Kullanıldı"

    public static let rules = [
        "15 soru: kolaydan zora, sonuncusu Final.",
        "Her sorunun süresi var; süre biterse tur biter.",
        "Tek yanlış, turun bütün puanını sıfırlar.",
        "Bir turda bir kez 50/50 joker kullanabilirsin.",
    ]

    /// "A", "B", "C", "D" by position on screen.
    public static func letter(_ position: Int) -> String {
        ["A", "B", "C", "D"].indices.contains(position) ? ["A", "B", "C", "D"][position] : "?"
    }

    /// 7100 → "7.100".
    public static func number(_ value: Int) -> String {
        var digits = String(abs(value))
        var index = digits.count - 3
        while index > 0 {
            digits.insert(".", at: digits.index(digits.startIndex, offsetBy: index))
            index -= 3
        }
        return value < 0 ? "-" + digits : digits
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let minutes = total / 60, rest = total % 60
        return minutes > 0 ? "\(minutes) dk \(rest) sn" : "\(rest) sn"
    }

    public static func correctMessage(points: Int) -> String { "Doğru! \(number(points)) puan kazandın." }

    /// The question read aloud, then the options still on screen.
    public static func spokenQuestion(number: Int, question: QuizQuestion, options: [QuizAnswer]) -> [String] {
        var sentences = ["Soru \(number).", question.question]
        sentences += options.enumerated().map { position, option in
            "\(letter(position)) şıkkı: \(sentence(option.text))"
        }
        return sentences
    }

    public static func spokenCorrectAnswer(_ question: QuizQuestion) -> String {
        "Doğru cevap: \(sentence(question.correctAnswer?.text ?? ""))"
    }

    /// With a full stop, unless the text already ends a sentence.
    static func sentence(_ text: String) -> String {
        guard let last = text.last, !".!?".contains(last) else { return text }
        return text + "."
    }
}
