import Foundation

public enum VoiceError: Error, Equatable {
    /// A character the voice does not know, or a word longer than it can read.
    case unsupportedText
    /// More frames than the graphs take.
    case tooLong
    case cancelled
    /// Silence or broken numbers instead of a voice.
    case badOutput
}

/// The letters the voice was trained on; a letter's id is its place here, after padding (0) and unknown (1).
public enum VoiceAlphabet {
    private static let ids: [Unicode.Scalar: Int32] = Dictionary(uniqueKeysWithValues:
        " !\"%&'(),-./:;?abcdefghijklmnopqrstuvwxyzçöüğış".unicodeScalars.enumerated().map { ($1, Int32($0 + 2)) })

    /// nil when the text has a character outside the alphabet.
    public static func ids(_ text: String) -> [Int32]? {
        var out: [Int32] = []
        for scalar in text.unicodeScalars {
            guard let id = ids[scalar] else { return nil }
            out.append(id)
        }
        return out
    }
}

/// A part of a sentence that is rendered in one go. `start` is its place in the text.
public struct VoicePiece: Equatable, Sendable {
    public let text: String
    public let start: Int
    public let pauseSamples: Int
}

/// Cuts a text into pieces of at most about ten seconds: after a sentence, else after a clause, else between words.
/// Follows `chunk` of the EMA Lightning host loop (Apache License 2.0, see the notices in the app).
public enum VoiceChunker {
    private static let maxLetters = 250.0
    private static let lettersPerSecond = 18.0, maxSeconds = 10.0
    private static let sentencePause = 12_000, clausePause = 5_760

    /// Empty when the text cannot be read, also when a single word is too long for a piece.
    public static func pieces(_ text: String, speed: Double) -> [VoicePiece] {
        let c = Array(text.unicodeScalars)
        let limit = Int(min(maxLetters, lettersPerSecond * maxSeconds * speed))
        var out: [VoicePiece] = []
        var (from, end) = trimmed(c, 0, c.count)
        while from < end {
            var cut = end - from, pause = 0
            if cut > limit {
                guard let (e, gap) = cutPlace(c, from, limit) else { return [] }
                (cut, pause) = (e, gap)
            }
            let (a, b) = trimmed(c, from, from + cut)
            if c[a..<b].contains(where: \.properties.isAlphabetic) {
                out.append(VoicePiece(text: closed(c[a..<b]), start: a, pauseSamples: pause))
            }
            (from, end) = trimmed(c, from + cut, end)
        }
        if let last = out.popLast() { out.append(VoicePiece(text: last.text, start: last.start, pauseSamples: 0)) }
        return out
    }

    private static func cutPlace(_ c: [Unicode.Scalar], _ from: Int, _ limit: Int) -> (Int, Int)? {
        let space: Unicode.Scalar = " "
        let places = (1...max(1, limit)).reversed().filter { (e: Int) -> Bool in c[from + e] == space && c[from + e - 1] != space }
        let sentence = places.first { e in
            var i = from + e - 1
            while i > from, c[i] == "\"" || c[i] == "'" || c[i] == ")" { i -= 1 }
            return c[i] == "." || c[i] == "!" || c[i] == "?"
        }
        if let sentence { return (sentence, sentencePause) }
        let clause = places.first { ",;:".unicodeScalars.contains(c[from + $0 - 1]) }
        return (clause ?? places.first).map { ($0, clausePause) }
    }

    private static func trimmed(_ c: [Unicode.Scalar], _ from: Int, _ end: Int) -> (Int, Int) {
        var (a, b) = (from, end)
        while a < b, c[a] == " " { a += 1 }
        while b > a, c[b - 1] == " " { b -= 1 }
        return (a, b)
    }

    /// Every piece ends like a sentence.
    private static func closed(_ piece: ArraySlice<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView(piece)
        let last = piece.reversed().first { $0 != "\"" && $0 != "'" && $0 != ")" }
        if last == "." || last == "!" || last == "?" { return String(view) }
        while let end = view.last, ",;:- ".unicodeScalars.contains(end) { view.removeLast() }
        return String(view) + "."
    }
}
