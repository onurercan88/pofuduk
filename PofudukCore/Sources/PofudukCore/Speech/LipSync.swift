import Foundation

/// The word the speech engine just started, as reported by the synthesizer's word callback.
public struct SpokenWordCue: Equatable, Sendable {
    public var word: String
    public var startedAt: Date
    /// Estimated time per letter at the current speech rate.
    public var secondsPerLetter: TimeInterval

    /// At the default rate Turkish TTS speaks roughly 14 letters per second.
    public static let defaultSecondsPerLetter: TimeInterval = 0.07

    public init(word: String, startedAt: Date, rateMultiplier: Double = 1) {
        self.word = word
        self.startedAt = startedAt
        self.secondsPerLetter = Self.defaultSecondsPerLetter / max(0.5, rateMultiplier)
    }

    /// With the pace measured from the voice itself (`SpeechPace`).
    public init(word: String, startedAt: Date, secondsPerLetter: TimeInterval) {
        self.word = word
        self.startedAt = startedAt
        self.secondsPerLetter = secondsPerLetter
    }
}

/// Mouth pose for one moment. `open` 0 = closed … 1 = wide open; `round` 0 = spread … 1 = rounded (o/u).
public struct MouthPose: Equatable, Sendable {
    public var open: Double
    public var round: Double

    public static let rest = MouthPose(open: 0.12, round: 0)

    public init(open: Double, round: Double) {
        self.open = open
        self.round = round
    }
}

/// Approximate lip sync from letters (Turkish is written close to how it is spoken).
/// The synthesizer only reports word starts, so the word's time is shared out by sound type:
/// vowels last longer than consonants, a doubled consonant is held, the silent "ğ" lengthens its vowel.
/// The mouth reaches each sound's shape at the middle of that sound and moves smoothly between them;
/// a consonant already takes the rounding and opening of the vowel after it.
public enum LipSync {
    /// The shape of a letter on its own (before the neighbours' influence).
    public static func pose(for letter: Character) -> MouthPose {
        switch letter {
        case "a", "â": return MouthPose(open: 1.0, round: 0)
        case "e": return MouthPose(open: 0.75, round: 0)
        case "ı", "i", "î": return MouthPose(open: 0.45, round: 0)
        case "o": return MouthPose(open: 0.85, round: 1)
        case "ö": return MouthPose(open: 0.7, round: 0.9)
        case "u", "û": return MouthPose(open: 0.5, round: 1)
        case "ü": return MouthPose(open: 0.45, round: 1)
        case "m", "b", "p": return MouthPose(open: 0, round: 0)
        case "f", "v": return MouthPose(open: 0.12, round: 0)
        case "t", "d", "n", "l", "s", "z", "r": return MouthPose(open: 0.2, round: 0)   // teeth nearly together
        case "y": return MouthPose(open: 0.35, round: 0)
        case "ş", "ç", "c", "j": return MouthPose(open: 0.25, round: 0.5)
        default: return MouthPose(open: 0.3, round: 0)
        }
    }

    /// Pose at `date`: the mouth passes through each sound's shape and closes to rest after the word.
    public static func pose(for cue: SpokenWordCue, at date: Date) -> MouthPose {
        let letters = Self.letters(in: cue.word)
        guard !letters.isEmpty, cue.secondsPerLetter > 0 else { return .rest }
        let elapsed = date.timeIntervalSince(cue.startedAt)
        guard elapsed >= 0 else { return .rest }
        let sounds = segments(for: letters)
        guard !sounds.isEmpty else { return .rest }   // e.g. a lone "ğ"
        let keys = keyframes(for: sounds,
                             duration: Double(letters.count) * cue.secondsPerLetter,
                             tail: 2 * cue.secondsPerLetter)
        guard let last = keys.last, elapsed < last.time else { return .rest }
        let index = keys.lastIndex { $0.time <= elapsed } ?? 0
        let from = keys[index], to = keys[index + 1]
        let t = (elapsed - from.time) / (to.time - from.time)
        return blend(from.pose, to.pose, smooth(t))
    }

    // MARK: - Sounds

    /// One sound of the word: its shape and its share of the word's time.
    struct Segment: Equatable {
        var pose: MouthPose
        var weight: Double
        var isVowel: Bool
    }

    static let vowels: Set<Character> = ["a", "e", "ı", "i", "o", "ö", "u", "ü", "â", "î", "û"]
    private static let lipsClosed: Set<Character> = ["m", "b", "p"]
    private static let vowelWeight = 1.5
    private static let consonantWeight = 0.8
    /// A doubled consonant ("elli") is held this much longer; so is the vowel before a "ğ" ("dağ").
    private static let holdWeight = 0.5

    /// Letters of a word (Turkish lower case; digits and punctuation dropped).
    static func letters(in word: String) -> [Character] {
        Array(word.lowercased(with: Locale(identifier: "tr_TR")).filter(\.isLetter))
    }

    static func segments(for letters: [Character]) -> [Segment] {
        var result: [Segment] = []
        var closesLips: [Bool] = []
        var previous: Character?
        for letter in letters {
            defer { previous = letter }
            if letter == "ğ" {
                if !result.isEmpty { result[result.count - 1].weight += holdWeight }
                continue
            }
            let vowel = vowels.contains(letter)
            if !vowel, letter == previous, !result.isEmpty {
                result[result.count - 1].weight += holdWeight
                continue
            }
            result.append(Segment(pose: pose(for: letter), weight: vowel ? vowelWeight : consonantWeight, isVowel: vowel))
            closesLips.append(lipsClosed.contains(letter))
        }
        // A consonant right before a vowel already takes that vowel's rounding and a part of its opening.
        for index in result.indices.dropLast() where !result[index].isVowel && result[index + 1].isVowel {
            let vowel = result[index + 1].pose
            result[index].pose.round = max(result[index].pose.round, vowel.round * 0.6)
            if !closesLips[index], result[index].pose.open > 0.1 {
                result[index].pose.open = max(result[index].pose.open, vowel.open * 0.4)
            }
        }
        return result
    }

    /// (time in seconds from the word start, pose): a half-open lead-in, the middle of each sound,
    /// the word's end (the mouth already closing) and rest after the tail.
    static func keyframes(for segments: [Segment], duration: Double, tail: Double) -> [(time: Double, pose: MouthPose)] {
        let total = segments.reduce(0) { $0 + $1.weight }
        var keys: [(time: Double, pose: MouthPose)] = [(0, blend(.rest, segments[0].pose, 0.5))]
        var start = 0.0
        for segment in segments {
            let length = duration * segment.weight / total
            keys.append((start + length / 2, segment.pose))
            start += length
        }
        keys.append((duration, blend(segments[segments.count - 1].pose, .rest, 0.4)))
        keys.append((duration + tail, .rest))
        return keys
    }

    static func blend(_ a: MouthPose, _ b: MouthPose, _ t: Double) -> MouthPose {
        let t = min(1, max(0, t))
        return MouthPose(open: a.open + (b.open - a.open) * t, round: a.round + (b.round - a.round) * t)
    }

    /// Ease in and out, so the lips do not move at a constant speed.
    private static func smooth(_ t: Double) -> Double {
        let t = min(1, max(0, t))
        return t * t * (3 - 2 * t)
    }
}
