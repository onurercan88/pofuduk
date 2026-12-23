import Foundation

/// Which 40 ms frame belongs to which word, from the model's durations. The words' starts are the subtitles' clock: they are the
/// model's own, not estimates. Follows `timeline` of the EMA Lightning host loop (Apache License 2.0, see the notices in the app).
public struct VoiceTimeline: Equatable, Sendable {
    public static let maxWordFrames = 250, maxFrames = 3_000

    public let frames: Int
    /// Per word, in frames.
    public let wordStarts: [Int]
    public let wordFrames: [Int]
    /// Where each letter and each frame is, counted in letters.
    public let letterPositions: [Float]
    public let framePositions: [Float]
    private let wordOfLetter: [Int]
    private let wordOfFrame: [Int]

    /// - Parameter durations: frames per letter at speed 1, at least as many as the text has letters.
    public init(text: String, durations: [Float], speed: Double) {
        let letters = Array(text.utf16)
        let space = UInt16(32)
        var firstLetter: [Int] = []
        for i in letters.indices where letters[i] != space && (i == 0 || letters[i - 1] == space) { firstLetter.append(i) }
        if firstLetter.isEmpty { firstLetter = [0] }
        firstLetter[0] = 0
        let words = firstLetter.count
        var wordOfLetter = [Int](repeating: 0, count: letters.count)
        for w in 0..<words {
            for i in firstLetter[w]..<(w + 1 < words ? firstLetter[w + 1] : letters.count) { wordOfLetter[i] = w }
        }

        let scaled = letters.indices.map { Double(durations[$0]) / speed }
        var sums = [Double](repeating: 0, count: words)
        for i in letters.indices { sums[wordOfLetter[i]] += scaled[i] }
        let counts = sums.map { min(max(Int($0.rounded(.toNearestOrEven)), 1), Self.maxWordFrames) }

        var starts: [Int] = [], total = 0
        for n in counts { starts.append(total); total += n }
        frames = min(total, Self.maxFrames)

        // Every letter's middle inside its word (0...1), by the letters' own lengths.
        let c = scaled.map { Float(max($0, 1e-4)) }
        var done: [Float] = [], running: Float = 0
        for x in c { running += x; done.append(running) }
        var totals = [Float](repeating: 0, count: words)
        var length = [Float](repeating: 0, count: words)
        for i in letters.indices { totals[wordOfLetter[i]] += c[i]; length[wordOfLetter[i]] += 1 }
        length = length.map { max($0, 1) }
        var offset: [Float] = [], letterCount: Float = 0
        for n in length { offset.append(letterCount); letterCount += n }
        letterPositions = letters.indices.map { (i: Int) -> Float in
            let w = wordOfLetter[i], first = firstLetter[w]
            let before: Float = done[first] - c[first]
            let middle: Float = done[i] - before - 0.5 * c[i]
            let place: Float = middle / max(totals[w], 1e-8)
            return offset[w] + min(max(place, 0), 1) * length[w]
        }
        var positions: [Float] = [], wordOfFrame: [Int] = []
        for w in 0..<words {
            for f in 0..<counts[w] where positions.count < frames {
                let part = Float(Double(f) / Double(counts[w]))
                positions.append(offset[w] + part * length[w])
                wordOfFrame.append(w)
            }
        }
        framePositions = positions
        wordStarts = starts
        wordFrames = counts
        self.wordOfLetter = wordOfLetter
        self.wordOfFrame = wordOfFrame
    }

    /// 1 where a frame may look at a letter: its own word and the ones next to it. Row by row, one row per frame, padded with 0.
    public func allow(letters: Int, frames: Int) -> [Float] {
        var out = [Float](repeating: 0, count: letters * frames)
        for (f, word) in wordOfFrame.enumerated() {
            for (l, other) in wordOfLetter.enumerated() where abs(other - word) <= 1 { out[f * letters + l] = 1 }
        }
        return out
    }
}
