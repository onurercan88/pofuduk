import QuartzCore
import UIKit

/// Calls `onFrame` with the real seconds since the last frame, once per screen refresh, until stopped.
/// (The clamp keeps one long frame, such as coming back from the background, from becoming a leap in the game.)
@MainActor
final class GameFrameDriver: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    var onFrame: ((TimeInterval) -> Void)?

    func start() {
        guard link == nil else { return }
        last = nil
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        last = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        defer { last = now }
        guard let last else { return }
        onFrame?(min(0.1, max(0, now - last)))
    }
}
