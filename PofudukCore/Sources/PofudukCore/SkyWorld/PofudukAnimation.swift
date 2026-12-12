import Foundation

/// The thirteen things Pofuduk can do in 3D. Each one is a looping, parametric clip: the rules below say where
/// every part of him is at a given time, and the renderer only applies the numbers (so a hand-made USDZ animation
/// can replace them later, and the clips are testable without RealityKit).
public enum PofudukAnimation: String, CaseIterable, Codable, Sendable {
    case idle, walking, floating, flying, jumping, happy, sad, surprised, excited, talking, thinking, dancing, victory

    public var title: String {
        switch self {
        case .idle: return "Bekliyor"
        case .walking: return "Yürüyor"
        case .floating: return "Süzülüyor"
        case .flying: return "Uçuyor"
        case .jumping: return "Zıplıyor"
        case .happy: return "Mutlu"
        case .sad: return "Üzgün"
        case .surprised: return "Şaşkın"
        case .excited: return "Heyecanlı"
        case .talking: return "Konuşuyor"
        case .thinking: return "Düşünüyor"
        case .dancing: return "Dans ediyor"
        case .victory: return "Zafer"
        }
    }

    /// Seconds for one loop.
    public var period: Double {
        switch self {
        case .idle: return 3.2
        case .walking: return 0.8
        case .floating: return 3.6
        case .flying: return 1.4
        case .jumping: return 0.9
        case .happy: return 1.2
        case .sad: return 4.0
        case .surprised: return 1.6
        case .excited: return 0.7
        case .talking: return 1.6
        case .thinking: return 3.0
        case .dancing: return 1.6
        case .victory: return 1.8
        }
    }
}

/// Where the parts of Pofuduk are at one moment. Offsets are metres, angles radians, scales 1 = normal.
public struct PofudukPose: Equatable, Sendable {
    /// Whole body: x sways sideways, y lifts, z leans towards the camera.
    public var offset = SkyVec3.zero
    public var roll: Float = 0
    public var yaw: Float = 0
    public var pitch: Float = 0
    public var scale = SkyVec3(1, 1, 1)
    /// 0 closed ... 1 wide open.
    public var eyeOpen: Float = 1
    /// Where the eyes look, -1 ... 1 (x right, y up).
    public var lookX: Float = 0
    public var lookY: Float = 0
    /// Mouth opening 0 ... 1.
    public var mouthOpen: Float = 0.1
    /// -1 sad ... 1 broad smile.
    public var smile: Float = 0.4
    public var cheekGlow: Float = 0.5
    /// Sparkle in the eyes 0 ... 1.
    public var sparkle: Float = 0.5

    public init() {}

    var allFinite: Bool {
        [offset.x, offset.y, offset.z, roll, yaw, pitch, scale.x, scale.y, scale.z, eyeOpen, lookX, lookY, mouthOpen,
         smile, cheekGlow, sparkle].allSatisfy { $0.isFinite }
    }
}

public enum PofudukPoseSampler {
    /// - Parameters:
    ///   - intensity: 1 normal; lower (Reduce Motion) shrinks every movement toward the resting pose.
    ///   - speechEnergy: 0 ... 1, the loudness-like value that opens the mouth while he talks (word cues).
    public static func pose(_ animation: PofudukAnimation, at time: Double, intensity: Double = 1,
                            speechEnergy: Double = 0) -> PofudukPose {
        let k = Float(min(max(intensity, 0), 1))
        let p = phase(time, animation.period)
        let tau = Float.pi * 2
        let s = sin(tau * p)
        let c = cos(tau * p)
        var pose = PofudukPose()

        switch animation {
        case .idle:
            pose.offset.y = 0.025 * s
            pose.scale = SkyVec3(1 - 0.012 * s, 1 + 0.018 * s, 1)
            pose.lookX = 0.2 * sin(tau * p * 0.5)

        case .walking:
            pose.offset.y = 0.05 * abs(s)
            pose.roll = 0.06 * s
            pose.offset.x = 0.02 * s
            pose.scale = SkyVec3(1 + 0.02 * c, 1 - 0.03 * c, 1)
            pose.smile = 0.5

        case .floating:
            pose.offset.y = 0.10 * s
            pose.roll = 0.04 * sin(tau * p * 0.5)
            pose.scale = SkyVec3(1 + 0.015 * s, 1 - 0.015 * s, 1)
            pose.smile = 0.55
            pose.lookY = 0.2

        case .flying:
            pose.offset.y = 0.06 * s
            pose.pitch = -0.28
            pose.roll = 0.10 * sin(tau * p)
            pose.scale = SkyVec3(1 - 0.04, 1 + 0.03 * s, 1.04)
            pose.smile = 0.7
            pose.mouthOpen = 0.25
            pose.sparkle = 0.9
            pose.lookY = 0.1

        case .jumping:
            // One hop per loop: up on a parabola, a little squash at take-off and landing, stretch in the air.
            let hop = max(0, 4 * p * (1 - p))
            pose.offset.y = 0.55 * hop
            let stretch = 1 + 0.12 * (-c)
            pose.scale = SkyVec3(1 / stretch.squareRoot(), stretch, 1 / stretch.squareRoot())
            pose.smile = 0.8
            pose.mouthOpen = 0.35
            pose.sparkle = 0.9

        case .happy:
            pose.offset.y = 0.05 * abs(s)
            pose.roll = 0.10 * s
            pose.scale = SkyVec3(1 + 0.02 * abs(s), 1 + 0.02 * abs(s), 1)
            pose.smile = 1
            pose.mouthOpen = 0.35
            pose.cheekGlow = 1
            pose.sparkle = 1
            pose.eyeOpen = 0.9

        case .sad:
            pose.offset.y = -0.06 + 0.012 * s
            pose.pitch = 0.18
            pose.scale = SkyVec3(1.03, 0.95 + 0.01 * s, 1)
            pose.smile = -0.7
            pose.mouthOpen = 0.05
            pose.eyeOpen = 0.75
            pose.lookY = -0.6
            pose.cheekGlow = 0.2
            pose.sparkle = 0.2

        case .surprised:
            let pop = max(0, 1 - 4 * p) // a quick start, then holds
            pose.offset.y = 0.16 * pop + 0.02 * s
            pose.scale = SkyVec3(1 - 0.05 * pop, 1 + 0.10 * pop, 1)
            pose.eyeOpen = 1
            pose.mouthOpen = 0.8
            pose.smile = 0
            pose.sparkle = 1
            pose.cheekGlow = 0.6

        case .excited:
            pose.offset.y = 0.10 * abs(s)
            pose.roll = 0.14 * s
            pose.offset.x = 0.04 * c
            pose.scale = SkyVec3(1 + 0.04 * abs(s), 1 - 0.02 * abs(s), 1)
            pose.smile = 1
            pose.mouthOpen = 0.55
            pose.cheekGlow = 1
            pose.sparkle = 1

        case .talking:
            pose.offset.y = 0.015 * s
            pose.roll = 0.03 * s
            pose.smile = 0.5
            let motion = Float(min(max(speechEnergy, 0), 1))
            // Without word cues a gentle talking motion; with them the mouth follows the energy.
            pose.mouthOpen = speechEnergy > 0 ? 0.1 + 0.8 * motion : 0.25 + 0.25 * abs(sin(tau * p * 2))
            pose.lookX = 0.1 * s

        case .thinking:
            pose.roll = 0.12
            pose.yaw = 0.15 * sin(tau * p)
            pose.offset.y = 0.02 * s
            pose.lookX = 0.7
            pose.lookY = 0.6
            pose.smile = 0.1
            pose.mouthOpen = 0.08
            pose.eyeOpen = 0.9

        case .dancing:
            pose.offset.x = 0.10 * s
            pose.offset.y = 0.08 * abs(c)
            pose.roll = 0.20 * s
            pose.yaw = 0.25 * s
            pose.scale = SkyVec3(1 + 0.03 * abs(c), 1 - 0.03 * abs(c), 1)
            pose.smile = 1
            pose.mouthOpen = 0.4
            pose.cheekGlow = 1
            pose.sparkle = 1

        case .victory:
            // Two quick jumps, then a proud hold, then the loop starts again.
            let jump = max(0, sin(tau * min(p * 1.6, 1) * 2)) * (p < 0.625 ? 1 : 0)
            pose.offset.y = 0.35 * jump
            pose.pitch = -0.10
            pose.roll = 0.08 * s
            pose.scale = SkyVec3(1, 1 + 0.06 * jump, 1)
            pose.smile = 1
            pose.mouthOpen = 0.6
            pose.cheekGlow = 1
            pose.sparkle = 1
        }

        return damped(pose, by: k)
    }

    /// 1 → 0 → 1 once every few seconds, for blinking on top of any clip (applied to `eyeOpen` by the renderer).
    public static func blink(at time: Double) -> Float {
        let period = 3.6
        let local = time.truncatingRemainder(dividingBy: period)
        let wrapped = local < 0 ? local + period : local
        let start = period - 0.18
        guard wrapped > start else { return 1 }
        let x = Float((wrapped - start) / 0.18) // 0 ... 1
        return 1 - sin(x * .pi)
    }

    static func phase(_ time: Double, _ period: Double) -> Float {
        guard period > 0, time.isFinite else { return 0 }
        let t = time.truncatingRemainder(dividingBy: period)
        return Float((t < 0 ? t + period : t) / period)
    }

    /// Shrinks the movement (not the face) toward rest; face values stay as designed.
    private static func damped(_ pose: PofudukPose, by k: Float) -> PofudukPose {
        guard k < 1 else { return pose }
        var out = pose
        out.offset = pose.offset * k
        out.roll *= k
        out.yaw *= k
        out.pitch *= k
        out.scale = SkyVec3(1, 1, 1) + (pose.scale - SkyVec3(1, 1, 1)) * k
        return out
    }
}
