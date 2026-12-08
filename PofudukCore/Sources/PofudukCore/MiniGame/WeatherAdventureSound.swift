import Foundation

/// The game's sound effects, made here from sine tones: no audio files in the app.
public enum WeatherAdventureSound: CaseIterable, Sendable {
    case tick, start, star, sun, shield, hit, gameOver, victory

    /// (pitch in Hz, seconds) in playing order.
    private var notes: [(Double, Double)] {
        switch self {
        case .tick: return [(660, 0.07)]
        case .start: return [(523, 0.07), (784, 0.14)]
        case .star: return [(1047, 0.05), (1568, 0.09)]
        case .sun: return [(784, 0.06), (988, 0.06), (1319, 0.12)]
        case .shield: return [(440, 0.08), (659, 0.08), (880, 0.14)]
        case .hit: return [(220, 0.09), (147, 0.16)]
        case .gameOver: return [(392, 0.16), (330, 0.16), (262, 0.32)]
        case .victory: return [(523, 0.1), (659, 0.1), (784, 0.1), (1047, 0.3)]
        }
    }

    /// A 16-bit mono WAV file.
    public func wavData(sampleRate: Int = 22_050) -> Data {
        var samples: [Int16] = []
        for (frequency, duration) in notes {
            let count = max(1, Int(duration * Double(sampleRate)))
            let attack = max(1, sampleRate / 200)
            for i in 0..<count {
                let t = Double(i) / Double(sampleRate)
                // Soft start and a fade to silence, so the notes don't click.
                let envelope = min(1, Double(i) / Double(attack)) * pow(1 - Double(i) / Double(count), 1.5)
                let wave = sin(2 * .pi * frequency * t) + 0.25 * sin(4 * .pi * frequency * t)
                samples.append(Int16(max(-1, min(1, wave * envelope * 0.35)) * 32_000))
            }
        }

        var data = Data()
        func text(_ value: String) { data.append(contentsOf: Array(value.utf8)) }
        func number32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        func number16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }

        let bytes = UInt32(samples.count * 2)
        text("RIFF")
        number32(36 + bytes)
        text("WAVE")
        text("fmt ")
        number32(16)
        number16(1)                               // PCM
        number16(1)                               // mono
        number32(UInt32(sampleRate))
        number32(UInt32(sampleRate * 2))          // bytes per second
        number16(2)                               // bytes per frame
        number16(16)                              // bits per sample
        text("data")
        number32(bytes)
        for sample in samples { number16(UInt16(bitPattern: sample)) }
        return data
    }
}
