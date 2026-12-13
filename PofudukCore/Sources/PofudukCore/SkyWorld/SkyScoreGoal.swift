/// Usta's high score goal, one for each game. Nothing hangs on it (stars, badges and accessories are earned the same
/// way in every mode); it is the extra thing to aim for.
public enum SkyScoreGoal {
    /// What the chosen difficulty asks for; only Usta has a goal.
    public static func goal(for game: SkyGame, difficulty: SkyDifficulty) -> Int? {
        difficulty == .master ? master(game) : nil
    }

    public static func isReached(by result: SkyGameResult) -> Bool {
        goal(for: result.game, difficulty: result.difficulty).map { result.score >= $0 } ?? false
    }

    /// The arcade goals ask for roughly two thirds of what an Usta round can give. The puzzle goals are a clean
    /// round with at most one answer that needed a second try.
    public static func master(_ game: SkyGame) -> Int {
        switch game {
        case .starCatcher: return 600
        case .stormEscape: return 230
        case .waterCycle: return bestPuzzleScore(.waterCycle) - allowance
        case .snowflakeWorkshop: return bestPuzzleScore(.snowflakeWorkshop) - allowance
        case .rainbowRescue: return bestPuzzleScore(.rainbowRescue) - allowance
        }
    }

    /// The flawless bonus and one answer's second try.
    static var allowance: Int { 150 }

    /// The score of a puzzle round without a single mistake (0 for the two arcade games).
    static func bestPuzzleScore(_ game: SkyGame) -> Int {
        switch game {
        case .waterCycle:
            return WaterStage.allCases.count * WaterCycleEngine.firstTryPoints
                + WaterStage.allCases.reduce(0) { $0 + $1.action.required } * WaterCycleEngine.movePoints
                + WaterStep.allCases.count * WaterCycleEngine.orderPoints
                + WaterCycleEngine.flawlessBonus
        case .snowflakeWorkshop:
            return SnowPuzzle.allCases.count * SnowflakeEngine.firstTryPoints + SnowflakeEngine.flawlessBonus
        case .rainbowRescue:
            return RainbowStage.allCases.count * RainbowEngine.firstTryPoints + RainbowEngine.flawlessBonus
        case .starCatcher, .stormEscape:
            return 0
        }
    }
}
