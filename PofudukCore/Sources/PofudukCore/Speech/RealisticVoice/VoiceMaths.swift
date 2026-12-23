import Foundation

public struct VoiceWindow: Equatable, Sendable {
    /// Frames to decode, with some context on both sides.
    public let from: Int, to: Int
    /// Frames whose sound is kept.
    public let keepFrom: Int, keepTo: Int
}

/// The sizes the voice's graphs come in, and how a sentence is fitted into them.
public enum VoiceBuckets {
    private static let texts = [32, 64, 128, 256]
    private static let sounds = [(32, 48), (64, 96), (128, 192), (256, 384), (256, 512)]
    /// Frames per decoding. The model file also has a size of 120, which needs 380 MB more memory for the same sound.
    public static let decoder = 48
    private static let context = 8
    /// Stretch and kernel of the decoder's steps, from frames to samples.
    private static let stages = [(8, 16), (6, 12), (5, 10), (2, 4), (2, 4), (2, 4)]

    public static func text(letters: Int) -> Int? { texts.first { letters <= $0 } }

    public static func sound(letters: Int, frames: Int) -> (letters: Int, frames: Int)? {
        sounds.first { letters <= $0.0 && frames <= $0.1 }.map { (letters: $0.0, frames: $0.1) }
    }

    public static func windows(frames: Int) -> [VoiceWindow] {
        var out: [VoiceWindow] = []
        while (out.last?.keepTo ?? 0) < frames {
            let start = out.last?.keepTo ?? 0
            let from = max(0, start - context)
            let to = min(frames, from + decoder)
            out.append(VoiceWindow(from: from, to: to, keepFrom: start, keepTo: to == frames ? to : to - context))
        }
        return out
    }

    /// One mask per decoder step: 1 where there is sound, 0 in the padding.
    public static func masks(frames: Int) -> [[Float]] {
        zip(lengths(decoder), lengths(frames)).map { full, real in
            [Float](repeating: 1, count: real) + [Float](repeating: 0, count: full - real)
        }
    }

    private static func lengths(_ frames: Int) -> [Int] {
        var out = [frames]
        for (stretch, kernel) in stages {
            let padding: Int = (kernel - stretch) / 2
            let steps: Int = out[out.count - 1] - 1
            out.append(steps * stretch - 2 * padding + kernel)
        }
        return out
    }
}

/// Normal random numbers, the same as PyTorch's on a CPU: the seed then gives the very take that was listened to and chosen.
public enum VoiceNoise {
    /// - Parameter count: a multiple of 16.
    public static func normal(seed: UInt32, count: Int) -> [Float] {
        var twister = Twister(seed: seed)
        var out = [Float](repeating: 0, count: count)
        for i in 0..<count { out[i] = Float(twister.next() & 0xFF_FFFF) / 16_777_216 }
        for block in stride(from: 0, to: count - count % 16, by: 16) {
            for j in block..<(block + 8) {
                let radius = (-2 * Foundation.log(1 - Double(out[j]))).squareRoot()
                let angle = 2 * Double.pi * Double(out[j + 8])
                out[j] = Float(radius * Foundation.cos(angle))
                out[j + 8] = Float(radius * Foundation.sin(angle))
            }
        }
        return out
    }

    /// MT19937.
    private struct Twister {
        private var state = [UInt32](repeating: 0, count: 624)
        private var index = 624

        init(seed: UInt32) {
            state[0] = seed
            for i in 1..<624 { state[i] = 1_812_433_253 &* (state[i - 1] ^ (state[i - 1] >> 30)) &+ UInt32(i) }
        }

        mutating func next() -> UInt32 {
            if index == 624 {
                for i in 0..<624 {
                    let y = (state[i] & 0x8000_0000) | (state[(i + 1) % 624] & 0x7FFF_FFFF)
                    state[i] = state[(i + 397) % 624] ^ (y >> 1) ^ (y & 1 == 0 ? 0 : 0x9908_B0DF)
                }
                index = 0
            }
            var y = state[index]
            index += 1
            y ^= y >> 11
            y ^= (y << 7) & 0x9D2C_5680
            y ^= (y << 15) & 0xEFC6_0000
            return y ^ (y >> 18)
        }
    }
}

/// What the step graph needs to know about each of its four steps (`tools/voice/golden.py` writes the file).
public struct VoiceStepTable: Sendable {
    private static let steps = 4, bcSize = 6 * 224, sgSize = 2 * 224
    private let values: [Float]

    /// nil when the data is not the table: little-endian floats, the steps' times, then all bc, then all sg.
    public init?(data: Data) {
        guard data.count == 4 * Self.steps * (1 + Self.bcSize + Self.sgSize) else { return nil }
        let bytes = [UInt8](data)
        values = stride(from: 0, to: bytes.count, by: 4).map { (i: Int) -> Float in
            // In steps: as one expression it is too much for Xcode's type checker.
            var bits: UInt32 = 0
            for k in 0..<4 { bits |= UInt32(bytes[i + k]) << UInt32(8 * k) }
            return Float(bitPattern: bits)
        }
        guard Array(values[0..<Self.steps]) == VoiceSampler.times else { return nil }
    }

    public func bc(_ step: Int) -> [Float] { part(Self.steps + step * Self.bcSize, Self.bcSize) }
    public func sg(_ step: Int) -> [Float] { part(Self.steps * (1 + Self.bcSize) + step * Self.sgSize, Self.sgSize) }
    private func part(_ from: Int, _ count: Int) -> [Float] { Array(values[from..<(from + count)]) }
}

/// From noise to sound in four steps. Follows the sampler of the EMA Lightning host loop (Apache License 2.0, see the notices in the app).
public enum VoiceSampler {
    public static let times: [Float] = [0, 0.25, 0.5, 0.75]

    /// - Parameter noise: the next step's noise; nil at the last step.
    public static func next(x: [Float], velocity: [Float], step: Int, noise: [Float]?) -> [Float] {
        let left = 1 - times[step]
        guard let noise else { return x.indices.map { x[$0] + left * velocity[$0] } }
        let t = times[step + 1]
        return x.indices.map { (1 - t) * noise[$0] + t * (x[$0] + left * velocity[$0]) }
    }
}

/// How the model's sound becomes Pofuduk's: the model reads slowly and the app plays it faster, which lifts pitch and colour
/// together, like a smaller head. The owner chose 1.18 by ear (2026-12-23).
public enum VoicePlayback {
    public static let childFactor = 1.18, pace = 0.97
    /// 48,000 x `childFactor`.
    public static let playbackRate = 56_640
    /// Seconds of silence between two sentences.
    public static let sentencePause = 0.35
    static let samplesPerFrame = 1_920

    /// - Parameter rate: the user's speed, 1 = normal.
    public static func modelSpeed(rate: Double) -> Double { min(max(rate, 0.8), 1.25) * pace / childFactor }

    /// Louder (the model is quieter than the system voice), soft at the limit, with short fades against clicks.
    public static func samples(_ audio: [Float]) -> [Int16] {
        let fade = 283
        return audio.indices.map { (i: Int) -> Int16 in
            var x: Float = audio[i] * 1.82
            if abs(x) > 0.8 {
                let over: Float = (abs(x) - 0.8) / 0.2
                let soft: Float = 0.8 + 0.2 * Float(tanh(Double(over)))
                x = x < 0 ? -soft : soft
            }
            let edge = min(i, audio.count - 1 - i)
            if edge < fade { x *= Float(edge) / Float(fade) }
            return Int16((x * 32_767).rounded(.toNearestOrEven))
        }
    }

    /// A WAV file for `AVAudioPlayer`.
    public static func wavData(_ samples: [Int16]) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(44 + 2 * samples.count)
        func text(_ s: String) { bytes += Array(s.utf8) }
        func u16(_ v: Int) { bytes += [UInt8(v & 255), UInt8(v >> 8 & 255)] }
        func u32(_ v: Int) { u16(v & 0xFFFF); u16(v >> 16) }
        text("RIFF"); u32(36 + 2 * samples.count); text("WAVEfmt "); u32(16)
        u16(1); u16(1); u32(playbackRate); u32(2 * playbackRate); u16(2); u16(16)
        text("data"); u32(2 * samples.count)
        for s in samples {
            let v = UInt16(bitPattern: s)
            bytes.append(UInt8(v & 255))
            bytes.append(UInt8(v >> 8))
        }
        return Data(bytes)
    }
}
