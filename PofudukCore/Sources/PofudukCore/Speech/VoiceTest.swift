import Foundation

/// TEMPORARY, remove before submitting to App Store. Owner report: the voice reads "kar" (snow) with the soft
/// "â" of "kâğıt". Typing "ses testi" in the ask bar speaks numbered attempts with the phone's own voice; the
/// one that sounds right becomes a rule in `SpeechTextNormalizer`.
public enum VoiceTest {
    public static let sentences = [
        "Bir. Yarın kar yağacak.",
        "İki. Yarın qar yağacak.",
        "Üç. Yarın karr yağacak.",
        "Dört. Yarın kar yağacak.",  // as written, but with the sounds given (`ipa`)
        "Beş. Hava karlı.",
        "Altı. Hava qarlı.",
    ]

    public static func briefing(for question: String) -> Briefing? {
        let asked = question.lowercased(with: Locale(identifier: "tr_TR"))
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard asked == "ses testi" else { return nil }
        return Briefing(sentences: sentences, restingMood: .happy, theme: .snowy)
    }

    /// The sounds the voice is told to use for one word of a test sentence.
    public static func ipa(for sentence: String) -> (word: String, notation: String)? {
        sentence == sentences[3] ? ("kar", "kɑɾ") : nil
    }
}
