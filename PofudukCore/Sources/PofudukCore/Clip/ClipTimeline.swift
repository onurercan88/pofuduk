import Foundation

/// A piece of the subtitle, heard from `from` on; `cue` moves the mouth.
public struct ClipWord: Equatable, Sendable {
    public let from: Double
    public let range: TextRange
    public let cue: SpokenWordCue
}

public struct ClipSentence: Equatable, Sendable {
    public let text: String
    public let from: Double
    public let to: Double
    public let words: [ClipWord]
}

/// Everything a picture of a clip needs to know about its moment.
public struct ClipMoment: Equatable, Sendable {
    public let appearance: CharacterAppearance
    /// What the character's animation clock shows (seconds since the reference date).
    public let clock: TimeInterval
    /// On the screen until the next one begins, or the outro.
    public let sentence: ClipSentence?
    /// Being heard right now.
    public let spoken: TextRange?
    /// Seconds since `sentence` appeared.
    public let sentenceAge: Double
    /// Seconds since the app's name appeared; nil before.
    public let outroAge: Double?
}

/// What is heard in a clip and when: a silent smile, the sentences, a giggle, and the name of the app. Times are seconds in the clip.
public struct ClipTimeline: Sendable {
    /// Samples per second; what every phone's AAC encoder takes.
    public static let rate = 48_000
    static let intro = 0.7, beforeLaugh = 0.25, outro = 1.9
    private static let mouthCloses = 0.12
    /// Seconds. A word before a pause is not stretched over the pause.
    private static let fastestLetter = 0.02, slowestLetter = 0.09
    /// What the animation clock shows when a clip begins: always the same, so the same clip always looks the same.
    static let clockStart: TimeInterval = 1_000

    public let clip: WeatherClip
    public let sentences: [ClipSentence]
    public let laughAt: Double
    public let duration: Double
    /// When Pofuduk begins to move in another way. The pictures ease over the jump.
    public let changes: [Double]
    /// Mono at `rate`, as long as the clip.
    public let samples: [Int16]
    private let playback: TapReactionPlayback

    /// - Parameters:
    ///   - spoken: at least one sentence.
    ///   - laugh: the giggle, mono at `rate`.
    public init(clip: WeatherClip, spoken: [(text: SpokenWordsText, voice: VoiceSentence)], laugh: [Int16]) {
        self.clip = clip
        var at = Self.intro
        sentences = spoken.map { text, voice in
            let from = at
            let to = from + Double(voice.samples.count) / Double(VoicePlayback.playbackRate)
            at = to + VoicePlayback.sentencePause
            return ClipSentence(text: text.subtitle, from: from, to: to, words: Self.words(text, voice, from: from, to: to))
        }
        laughAt = (sentences.last?.to ?? at) + Self.beforeLaugh
        duration = laughAt + TapReaction.duration + Self.outro
        changes = [sentences.first?.from, sentences.last.map { $0.to + Self.mouthCloses }].compactMap { $0 }
            + [laughAt, laughAt + TapReaction.duration]
        var samples = [Int16](repeating: 0, count: Int(duration * Double(Self.rate)))
        func place(_ sound: [Int16], at seconds: Double) {
            let first = Int(seconds * Double(Self.rate))
            let count = min(sound.count, samples.count - first)
            samples.replaceSubrange(first..<(first + count), with: sound[..<count])
        }
        for (sentence, piece) in zip(sentences, spoken) {
            place(ClipSounds.resampled(piece.voice.samples, from: VoicePlayback.playbackRate, to: Self.rate), at: sentence.from)
        }
        place(laugh, at: laughAt)
        self.samples = samples
        playback = TapReactionPlayback(reaction: TapReaction.choose(for: clip.theme, mood: .happy), laugh: clip.laugh,
                                       startedAt: Self.date(laughAt))
    }

    private static func date(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: clockStart + seconds) }

    private static func words(_ text: SpokenWordsText, _ voice: VoiceSentence, from: Double, to: Double) -> [ClipWord] {
        let starts = voice.words.map { from + Double($0.sample) / Double(VoicePlayback.playbackRate) }
        return voice.words.enumerated().map { i, word in
            // "15" is one piece of the subtitle, but the mouth says "on beş".
            let said = text.words.filter { $0.subtitle == word.subtitle }.map(\.text).joined()
            let letters = max(1, said.filter(\.isLetter).count)
            let time = (i + 1 < starts.count ? starts[i + 1] : to) - starts[i]
            let letter = min(max(time / Double(letters), fastestLetter), slowestLetter)
            return ClipWord(from: starts[i], range: word.subtitle,
                            cue: SpokenWordCue(word: said, startedAt: date(starts[i]), secondsPerLetter: letter))
        }
    }

    public func moment(at seconds: Double) -> ClipMoment {
        let sentence = sentences.last { $0.from <= seconds }
        let word = sentence?.words.last { $0.from <= seconds }
        let afterLaugh = seconds - laughAt - TapReaction.duration
        let outro = afterLaugh >= 0 ? afterLaugh : nil
        let speaks = sentence != nil && seconds < (sentences.last?.to ?? 0) + Self.mouthCloses
        return ClipMoment(
            appearance: CharacterAppearance(mood: speaks ? .speaking : outro != nil ? .celebrating : .happy, theme: clip.theme,
                                            speechCue: word?.cue, tapReaction: playback),
            clock: Self.clockStart + seconds,
            sentence: outro == nil ? sentence : nil,
            spoken: sentence.flatMap { seconds < $0.to ? word?.range : nil },
            sentenceAge: sentence.map { seconds - $0.from } ?? 0,
            outroAge: outro)
    }
}

public enum ClipSounds {
    /// `input` at another sample rate, through a windowed sinc: what the new rate cannot hold is gone instead of folding back into
    /// what is heard. For rates with a common divisor, like 56,640 and 48,000 (59 : 50).
    public static func resampled(_ input: [Int16], from: Int, to: Int) -> [Int16] {
        guard from != to, !input.isEmpty else { return input }
        let common = commonDivisor(from, to)
        let up = to / common, down = from / common
        let cutoff = min(1, Double(to) / Double(from)) * 0.94
        let half = Int((20 / cutoff).rounded(.up))
        let count = 2 * half
        var table = [Float](repeating: 0, count: up * count)
        for phase in 0..<up {
            let fraction = Double(phase) / Double(up)
            var taps = [Double](repeating: 0, count: count)
            for k in 0..<count {
                let x = Double(k - half + 1) - fraction
                guard abs(x) < Double(half) else { continue }
                let turn = Double.pi * x / Double(half)
                let window = 0.42 + 0.5 * cos(turn) + 0.08 * cos(2 * turn)
                let angle = Double.pi * cutoff * x
                taps[k] = window * (abs(x) < 1e-9 ? 1 : sin(angle) / angle)
            }
            let sum = taps.reduce(0, +)
            for k in 0..<count { table[phase * count + k] = Float(taps[k] / sum) }
        }
        var padded = [Float](repeating: 0, count: input.count + count)
        for (i, sample) in input.enumerated() { padded[half - 1 + i] = Float(sample) }
        var out = [Int16](repeating: 0, count: input.count * up / down)
        table.withUnsafeBufferPointer { table in
            padded.withUnsafeBufferPointer { padded in
                for j in out.indices {
                    let position = j * down
                    let whole = position / up, row = position % up * count
                    var y: Float = 0
                    for k in 0..<count { y += table[row + k] * padded[whole + k] }
                    out[j] = Int16(min(max(y.rounded(), -32_768), 32_767))
                }
            }
        }
        return out
    }

    private static func commonDivisor(_ a: Int, _ b: Int) -> Int { b == 0 ? a : commonDivisor(b, a % b) }
}
