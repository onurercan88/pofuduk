import Foundation
import PofudukCore

/// Plays Pofuduk's clips on the 3D character: one looping clip at a time, a one-shot clip that falls back to a
/// resting clip, and a calmer version of every movement when Reduce Motion is on.
@MainActor
final class CharacterAnimationController {
    private let character: Pofuduk3DCharacter
    private(set) var current: PofudukAnimation
    private var resting: PofudukAnimation
    private var returnAt: TimeInterval?
    private var following: (animation: PofudukAnimation, seconds: TimeInterval)?
    private var startedAt: TimeInterval = 0
    var intensity: Double = 1
    /// 0 ... 1, set while a word is being spoken (opens the mouth).
    var speechEnergy: Double = 0

    init(character: Pofuduk3DCharacter, animation: PofudukAnimation = .idle) {
        self.character = character
        current = animation
        resting = animation
    }

    /// Switches the resting clip (what he does when nothing special happens).
    func rest(in animation: PofudukAnimation, at time: TimeInterval) {
        resting = animation
        if returnAt == nil, current != animation {
            current = animation
            startedAt = time
        }
    }

    /// A clip for a moment (a hop of joy), then back to the resting one.
    func play(_ animation: PofudukAnimation, for seconds: TimeInterval, at time: TimeInterval) {
        current = animation
        startedAt = time
        returnAt = time + seconds
        following = nil
    }

    /// Two clips one after the other (fly, then be glad).
    func play(_ animation: PofudukAnimation, for seconds: TimeInterval, then next: PofudukAnimation,
              for after: TimeInterval, at time: TimeInterval) {
        play(animation, for: seconds, at: time)
        following = (next, after)
    }

    func update(at time: TimeInterval) {
        if let end = returnAt, time >= end {
            if let next = following {
                following = nil
                current = next.animation
                returnAt = time + next.seconds
            } else {
                returnAt = nil
                current = resting
            }
            startedAt = time
        }
        let pose = PofudukPoseSampler.pose(current, at: time - startedAt, intensity: intensity, speechEnergy: speechEnergy)
        character.apply(pose, blink: PofudukPoseSampler.blink(at: time), time: time)
    }
}
