import Foundation
import PofudukCore

/// Moves the camera from one shot to the next with the core's easing. It can be cut short at any time (the player
/// taps again or goes back), and with Reduce Motion it does not travel at all: it cuts straight to the new shot.
@MainActor
final class SkyWorldCameraController {
    private(set) var shot: SkyCameraShot
    private var from: SkyCameraShot
    private var destination: SkyCameraShot
    private var elapsed: TimeInterval = 0
    private var duration: TimeInterval = 0

    init(start: SkyCameraShot) {
        shot = start
        from = start
        destination = start
    }

    var isMoving: Bool { elapsed < duration }

    /// Starts moving. A move that is still going on is left where it is and the new one starts from there.
    func move(to target: SkyCameraShot, reduceMotion: Bool) {
        from = shot
        destination = target
        elapsed = 0
        duration = SkyCameraPlan.duration(reduceMotion: reduceMotion)
        if duration <= 0 { shot = target }
    }

    /// Jumps to the end of the current move.
    func finishNow() {
        shot = destination
        elapsed = duration
    }

    @discardableResult
    func advance(by dt: TimeInterval) -> SkyCameraShot {
        guard isMoving else { return shot }
        elapsed = min(duration, elapsed + dt)
        let t = duration > 0 ? Float(elapsed / duration) : 1
        shot = SkyCameraPlan.blend(from, destination, t)   // `blend` eases by itself
        return shot
    }
}
