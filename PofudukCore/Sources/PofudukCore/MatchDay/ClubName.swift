import Foundation

/// Club names differ per source ("Genclerbirligi", "Gençlerbirliği SK", TFF's upper-case "GENÇLERBİRLİĞİ A.Ş.",
/// English names from the odds feed). `fold` turns any spelling into one comparable key.
public enum ClubName {
    /// Whole words that say what kind of club it is, not which one.
    private static let legalWords: Set<String> = ["fk", "sk", "fc", "as"]
    /// The same, written with dots or spaces: "a.ş" folds to the two words "a s", "S.K." to "s k".
    private static let legalPairs: Set<[String]> = [["a", "s"], ["s", "k"], ["f", "k"], ["f", "c"]]

    /// Turkish lower case (İ becomes i, I becomes ı), then ı ş ğ ç ö ü become i s g c o u and every other accent is
    /// removed (é, ã, ...); anything that is not a letter or digit becomes a space, runs of spaces collapse, and the
    /// words fk, sk, fc, as and the adjacent word pairs "a s" (A.Ş.), "s k" (S.K.), "f k" (F.K.), "f c" (F.C.) are
    /// dropped when they stand alone, scanning from the left. "İstanbul Başakşehir FK" folds to "istanbul basaksehir",
    /// "Fenerbahçe S.K." to "fenerbahce". If dropping would leave nothing, the folded text is kept as it is (a club
    /// named "FC" folds to "fc", not to the empty text that stands for "no name").
    public static func fold(_ name: String) -> String {
        var lowered = String.UnicodeScalarView()
        for scalar in name.unicodeScalars {
            switch scalar.value {
            case 0x130: lowered.append("i")   // İ
            case 0x49: lowered.append("ı")    // I
            default: lowered.append(scalar)
            }
        }
        var plain = String.UnicodeScalarView()
        for scalar in String(lowered).lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.value {
            case 0x131: plain.append("i")     // ı
            case 0x15F: plain.append("s")     // ş
            case 0x11F: plain.append("g")     // ğ
            case 0xE7: plain.append("c")      // ç
            case 0xF6: plain.append("o")      // ö
            case 0xFC: plain.append("u")      // ü
            default:
                switch scalar.properties.generalCategory {
                case .nonspacingMark:
                    break
                case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber:
                    plain.append(scalar)
                default:
                    plain.append(" ")
                }
            }
        }
        let words = String(plain).split(separator: " ").map(String.init)
        var kept: [String] = []
        var i = 0
        while i < words.count {
            if legalWords.contains(words[i]) {
                i += 1
            } else if i + 1 < words.count, legalPairs.contains([words[i], words[i + 1]]) {
                i += 2
            } else {
                kept.append(words[i])
                i += 1
            }
        }
        return (kept.isEmpty ? words : kept).joined(separator: " ")
    }
}
