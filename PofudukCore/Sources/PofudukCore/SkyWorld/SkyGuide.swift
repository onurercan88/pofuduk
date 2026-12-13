/// Spoken steering help for the two flying games, for players who cannot see the sky (VoiceOver): which way the
/// next open gap lies, and one action that way goes all the way into it. Every round keeps such a gap clear and
/// reachable, so following the words is enough; the player still makes each choice.
public enum SkyGuide {
    public enum Steer: Equatable, Sendable {
        case left, right, stay

        public var words: String {
            switch self {
            case .left: return "Sola kay."
            case .right: return "Sağa kay."
            case .stay: return "Burada kal."
            }
        }

        /// The way an arrow button or swipe goes: -1 left, 1 right.
        var direction: Int {
            switch self {
            case .left: return -1
            case .right: return 1
            case .stay: return 0
            }
        }
    }

    public struct Advice: Equatable, Sendable {
        /// Which row of hazards it is about (a new row is worth saying again).
        public var row: Int
        public var steer: Steer
        var gapX: Double
    }

    /// Close enough to the middle of the gap: less than the clear room every gap has around Pofuduk (0.10 and up).
    static let margin = 0.08
    /// A small step, for an action against the advice.
    static let step = 0.22

    static func advice(row: Int, from x: Double, to gapX: Double) -> Advice {
        let steer: Steer = gapX - x > margin ? .right : x - gapX > margin ? .left : .stay
        return Advice(row: row, steer: steer, gapX: gapX)
    }
}

extension StarCatcherEngine {
    /// Judged from where he is heading and how high he is; nil once the last row is past.
    public var advice: SkyGuide.Advice? {
        // A row matters until it is below him by more than the widest hazard reaches.
        let reach = StarCatcherPlanner.passage(tuning) * tuning.fallSpeed / 2
        let low = min(playerY, targetY)
        guard let row = plan.rows.firstIndex(where: { height(ofArrival: $0.time) + reach > low }) else { return nil }
        return SkyGuide.advice(row: row, from: targetX, to: plan.rows[row].safeX)
    }

    /// `direction` -1 or 1. The advised way goes into the gap.
    public mutating func guidedNudge(_ direction: Int) {
        if let advice, advice.steer.direction == direction.signum() {
            steer(toX: advice.gapX, y: targetY)
        } else {
            nudge(dx: direction, dy: 0, step: SkyGuide.step)
        }
    }
}

extension StormEscapeEngine {
    /// Judged from where he is heading; nil once the last wave is past.
    public var advice: SkyGuide.Advice? {
        guard let row = plan.waves.firstIndex(where: { $0.time + StormEscapePlanner.tail > elapsed }) else { return nil }
        return SkyGuide.advice(row: row, from: targetX, to: plan.waves[row].safeX)
    }

    /// `direction` -1 or 1. The advised way goes into the gap.
    public mutating func guidedNudge(_ direction: Int) {
        if let advice, advice.steer.direction == direction.signum() {
            steer(to: advice.gapX)
        } else {
            nudge(direction, step: SkyGuide.step)
        }
    }
}
