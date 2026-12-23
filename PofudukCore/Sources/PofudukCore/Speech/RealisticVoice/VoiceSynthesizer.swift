import Foundation

/// The model's four graphs. Arrays go in padded to the bucket and come out in the bucket's full size.
public protocol VoiceGraphs: AnyObject {
    func text(ids: [Int32], mask: [Float], letters: Int) throws -> (features: [Float], durations: [Float])
    func align(features: [Float], letterPositions: [Float], framePositions: [Float], allow: [Float],
               letters: Int, frames: Int) throws -> [Float]
    func step(x: [Float], condition: [Float], bc: [Float], sg: [Float], bias: [Float], frames: Int) throws -> [Float]
    /// - Parameter latents: channel by channel.
    func decode(latents: [Float], masks: [[Float]], frames: Int) throws -> [Float]
}

/// When a subtitle piece is heard: a place in the played samples (seconds = sample / `VoicePlayback.playbackRate`).
public struct VoiceWordTime: Equatable, Sendable {
    public let sample: Int
    public let subtitle: TextRange
    public init(sample: Int, subtitle: TextRange) {
        self.sample = sample
        self.subtitle = subtitle
    }
}

public struct VoiceSentence: Equatable, Sendable {
    public let samples: [Int16]
    public let words: [VoiceWordTime]
    public init(samples: [Int16], words: [VoiceWordTime]) {
        self.samples = samples
        self.words = words
    }
}

/// One spoken sentence from text to samples. Slow: never call it on the main thread, and only from one thread at a time.
public final class VoiceSynthesizer {
    /// Rendered once, unheard, before the first real sentence: about as long as most sentences, so it warms up the same sizes.
    public static let warmUpText = "Merhaba, ben Pofuduk. Bugün hava nasıl, birlikte bakalım mı? Hazırsan hemen başlayalım."

    private static let latent = 64, features = 224
    private let graphs: VoiceGraphs
    private let table: VoiceStepTable

    public init(graphs: VoiceGraphs, table: VoiceStepTable) {
        self.graphs = graphs
        self.table = table
    }

    public func sentence(_ text: SpokenWordsText, rate: Double, isCancelled: () -> Bool) throws -> VoiceSentence {
        let speed = VoicePlayback.modelSpeed(rate: rate)
        let pieces = VoiceChunker.pieces(text.text, speed: speed)
        guard !pieces.isEmpty else { throw VoiceError.unsupportedText }
        var audio: [Float] = []
        var times: [VoiceWordTime] = []
        var word = 0
        for (i, piece) in pieces.enumerated() {
            let (sound, starts) = try render(piece.text, seed: UInt32(i), speed: speed, isCancelled: isCancelled)
            guard word + starts.count <= text.words.count else { throw VoiceError.badOutput }
            for start in starts {
                let subtitle = text.words[word].subtitle
                word += 1
                if times.last?.subtitle != subtitle {
                    times.append(VoiceWordTime(sample: audio.count + start * VoicePlayback.samplesPerFrame, subtitle: subtitle))
                }
            }
            audio += sound
            audio += [Float](repeating: 0, count: piece.pauseSamples)
        }
        var peak: Float = 0
        for x in audio {
            guard x.isFinite else { throw VoiceError.badOutput }
            peak = max(peak, abs(x))
        }
        guard peak >= 0.01 else { throw VoiceError.badOutput }
        return VoiceSentence(samples: VoicePlayback.samples(audio), words: times)
    }

    /// One piece: its sound and the frame each word starts at.
    private func render(_ text: String, seed: UInt32, speed: Double, isCancelled: () -> Bool) throws -> ([Float], [Int]) {
        func go() throws { if isCancelled() { throw VoiceError.cancelled } }
        guard let ids = VoiceAlphabet.ids(text), let textBucket = VoiceBuckets.text(letters: ids.count) else {
            throw VoiceError.unsupportedText
        }
        let letters = ids.count
        try go()
        let read = try graphs.text(ids: Self.padded(ids, 0, textBucket),
                                   mask: Self.padded([Float](repeating: 1, count: letters), 0, textBucket), letters: textBucket)
        let durations = Array(read.durations.prefix(letters))
        guard durations.count == letters, durations.allSatisfy(\.isFinite) else { throw VoiceError.badOutput }
        let line = VoiceTimeline(text: text, durations: durations, speed: speed)
        let frames = line.frames
        guard let size = VoiceBuckets.sound(letters: letters, frames: frames) else { throw VoiceError.tooLong }

        try go()
        let condition = try graphs.align(
            features: Self.padded(Array(read.features.prefix(letters * Self.features)), 0, size.letters * Self.features),
            letterPositions: Self.padded(line.letterPositions, 0, size.letters),
            framePositions: Self.padded(line.framePositions, 0, size.frames),
            allow: line.allow(letters: size.letters, frames: size.frames), letters: size.letters, frames: size.frames)

        let row = frames * Self.latent
        let steps = VoiceSampler.times.count
        let all = VoiceNoise.normal(seed: seed, count: steps * row)
        let noise = (0..<steps).map { Self.padded(Array(all[($0 * row)..<(($0 + 1) * row)]), 0, size.frames * Self.latent) }
        let bias = Self.padded([Float](repeating: 0, count: frames), -10_000, size.frames)
        var x = noise[0]
        for k in 0..<steps {
            try go()
            let velocity = try graphs.step(x: x, condition: condition, bc: table.bc(k), sg: table.sg(k), bias: bias, frames: size.frames)
            x = VoiceSampler.next(x: x, velocity: velocity, step: k, noise: k + 1 < steps ? noise[k + 1] : nil)
        }

        var audio: [Float] = []
        audio.reserveCapacity(frames * VoicePlayback.samplesPerFrame)
        for window in VoiceBuckets.windows(frames: frames) {
            try go()
            let n = window.to - window.from
            let bucket = VoiceBuckets.decoder
            var latents = [Float](repeating: 0, count: Self.latent * bucket)
            for f in 0..<n {
                for channel in 0..<Self.latent { latents[channel * bucket + f] = x[(window.from + f) * Self.latent + channel] }
            }
            let sound = try graphs.decode(latents: latents, masks: VoiceBuckets.masks(frames: n), frames: bucket)
            let from = (window.keepFrom - window.from) * VoicePlayback.samplesPerFrame
            let to = (window.keepTo - window.from) * VoicePlayback.samplesPerFrame
            guard to <= sound.count else { throw VoiceError.badOutput }
            audio += sound[from..<to]
        }
        return (audio, line.wordStarts)
    }

    private static func padded<T>(_ values: [T], _ filler: T, _ count: Int) -> [T] {
        values + [T](repeating: filler, count: count - values.count)
    }
}
