import Foundation

/// The five badges, one per island. Earned only by finishing that island's game.
public enum SkyBadge: String, CaseIterable, Codable, Sendable, Identifiable {
    case cloudStar, sun, rainbow, snowCrystal, stormMaster

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .cloudStar: return "Bulut Yıldızı"
        case .sun: return "Güneş Rozeti"
        case .rainbow: return "Gökkuşağı Rozeti"
        case .snowCrystal: return "Kar Kristali Rozeti"
        case .stormMaster: return "Fırtına Ustası Rozeti"
        }
    }

    public var howToEarn: String {
        switch self {
        case .cloudStar: return "Yağmur Ormanı'nda su döngüsünü tamamla."
        case .sun: return "Güneş Adası'nda Yıldız Avcısı'nı bitir."
        case .rainbow: return "Gökkuşağı Adası'nda gökkuşağını tamamla."
        case .snowCrystal: return "Karlı Dağlar'da kar tanesi atölyesini bitir."
        case .stormMaster: return "Fırtına Vadisi'nden güvenle çık."
        }
    }

    public var symbolName: String {
        switch self {
        case .cloudStar: return "cloud.fill"
        case .sun: return "sun.max.fill"
        case .rainbow: return "rainbow"
        case .snowCrystal: return "snowflake"
        case .stormMaster: return "bolt.fill"
        }
    }
}

public enum SkyAccessorySlot: String, CaseIterable, Codable, Sendable {
    case face, head, neck, body, hand, back, aura, trail

    public var title: String {
        switch self {
        case .face: return "Yüz"
        case .head: return "Baş"
        case .neck: return "Boyun"
        case .body: return "Gövde"
        case .hand: return "El"
        case .back: return "Sırt"
        case .aura: return "Koruma"
        case .trail: return "Bulut izi"
        }
    }
}

/// What is needed to own an accessory. Always something played, never something bought.
public enum SkyUnlock: Equatable, Sendable {
    case badge(SkyBadge)
    case stars(Int)
    case allBadges
}

/// The collection. Pofuduk can wear what was earned (character screen); on an island he also wears that island's
/// outfit for free.
public enum SkyAccessory: String, CaseIterable, Codable, Sendable, Identifiable {
    case sunglasses, rainCoat, scarf, beanie, umbrella, stormShield, rainbowHat, wings, cloudTrail

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .sunglasses: return "Güneş gözlüğü"
        case .rainCoat: return "Yağmurluk"
        case .scarf: return "Atkı"
        case .beanie: return "Bere"
        case .umbrella: return "Şemsiye"
        case .stormShield: return "Koruyucu kalkan"
        case .rainbowHat: return "Gökkuşağı şapkası"
        case .wings: return "Küçük kanatlar"
        case .cloudTrail: return "Bulut izi"
        }
    }

    public var slot: SkyAccessorySlot {
        switch self {
        case .sunglasses: return .face
        case .rainCoat: return .body
        case .scarf: return .neck
        case .beanie, .rainbowHat: return .head
        case .umbrella: return .hand
        case .stormShield: return .aura
        case .wings: return .back
        case .cloudTrail: return .trail
        }
    }

    public var unlock: SkyUnlock {
        switch self {
        case .sunglasses: return .badge(.sun)
        case .rainCoat: return .badge(.cloudStar)
        case .scarf: return .badge(.snowCrystal)
        case .beanie: return .stars(30)
        case .umbrella: return .badge(.stormMaster)
        case .stormShield: return .stars(50)
        case .rainbowHat: return .badge(.rainbow)
        case .wings: return .allBadges
        case .cloudTrail: return .stars(100)
        }
    }

    public var howToEarn: String {
        switch unlock {
        case .badge(let badge): return "\(badge.name) kazan."
        case .stars(let count): return "Toplam \(count) yıldıza ulaş."
        case .allBadges: return "Beş rozetin hepsini kazan."
        }
    }

    func isUnlocked(by progress: SkyWorldProgress) -> Bool {
        switch unlock {
        case .badge(let badge): return progress.badges.contains(badge)
        case .stars(let count): return progress.totalStars >= count
        case .allBadges: return progress.badges.count == SkyBadge.allCases.count
        }
    }
}

/// What Pofuduk wears: what the player picked, with the island's outfit over it while he is on an island.
public enum SkyOutfit {
    public static func resolve(equipped: [SkyAccessorySlot: SkyAccessory], island: SkyIsland?) -> [SkyAccessory] {
        var bySlot = equipped
        if let island {
            for item in island.themedAccessories { bySlot[item.slot] = item }
        }
        return SkyAccessorySlot.allCases.compactMap { bySlot[$0] }
    }

    /// The worn items the flat (2D) Pofuduk still has to draw: what his weather look already shows is left out, and
    /// nothing goes on his head where the little storm umbrella sits.
    public static func drawn(_ items: [SkyAccessory], on appearance: CharacterAppearance) -> [SkyAccessory] {
        items.filter { item in
            switch item {
            case .sunglasses: return !appearance.wearsSunglasses
            case .scarf: return appearance.theme != .snowy && appearance.theme != .windy
            case .umbrella: return appearance.theme != .rainy && appearance.theme != .stormy
            case .beanie, .rainbowHat: return appearance.theme != .stormy
            case .rainCoat, .stormShield, .wings, .cloudTrail: return true
            }
        }
    }
}

/// The player's level follows the stars: 5·n·(n−1) stars for level n (10, 30, 60, 100, ...).
public enum SkyPlayerLevel {
    public static func level(forStars stars: Int) -> Int {
        var level = 1
        while 5 * (level + 1) * level <= stars { level += 1 }
        return level
    }

    /// Stars needed for the level after the current one.
    public static func starsForNextLevel(afterStars stars: Int) -> Int {
        let next = level(forStars: stars) + 1
        return 5 * next * (next - 1)
    }
}

public enum SkyTier: Int, Codable, Sendable, Comparable {
    case none = 0, bronze, silver, gold

    public static func < (a: SkyTier, b: SkyTier) -> Bool { a.rawValue < b.rawValue }
}

/// Counts a game reports about the round, for daily tasks.
public struct SkyGameMetrics: Equatable, Sendable {
    public var starsCollected = 0
    public var secondsSurvived = 0
    /// Puzzles solved in the round: snowflakes finished, water-cycle rounds finished, rainbow bands restored.
    public var puzzlesSolved = 0

    public init(starsCollected: Int = 0, secondsSurvived: Int = 0, puzzlesSolved: Int = 0) {
        self.starsCollected = starsCollected
        self.secondsSurvived = secondsSurvived
        self.puzzlesSolved = puzzlesSolved
    }
}

/// What a finished round hands to the central reward system. Every game reports in this one shape.
public struct SkyGameResult: Equatable, Sendable {
    public var game: SkyGame
    public var difficulty: SkyDifficulty
    public var score: Int
    /// The game's goal was reached (not just played).
    public var completed: Bool
    public var tier: SkyTier
    public var metrics: SkyGameMetrics

    public init(game: SkyGame, difficulty: SkyDifficulty, score: Int, completed: Bool, tier: SkyTier,
                metrics: SkyGameMetrics = SkyGameMetrics()) {
        self.game = game
        self.difficulty = difficulty
        self.score = max(0, score)
        self.completed = completed
        self.tier = completed ? max(tier, .bronze) : tier
        self.metrics = metrics
    }
}

public struct SkyRewardOutcome: Equatable, Sendable {
    public var starsEarned = 0
    public var isNewBest = false
    public var newBadges: [SkyBadge] = []
    public var newAccessories: [SkyAccessory] = []
    public var completedTasks: [SkyDailyTask] = []
    public var levelBefore = 1
    public var levelAfter = 1

    public init() {}

    public var leveledUp: Bool { levelAfter > levelBefore }
    public var hasNews: Bool { !newBadges.isEmpty || !newAccessories.isEmpty || leveledUp || !completedTasks.isEmpty }
}

/// The one place where a finished round turns into stars, badges, accessories and task ticks. Nothing is random,
/// nothing is taken away, and nothing here depends on the difficulty chosen (an easy round earns the same).
public enum SkyRewardEngine {
    public static let firstCompletionBonus = 2
    public static let taskBonus = 1

    @discardableResult
    public static func apply(_ result: SkyGameResult, to progress: inout SkyWorldProgress, day: String) -> SkyRewardOutcome {
        var outcome = SkyRewardOutcome()
        outcome.levelBefore = SkyPlayerLevel.level(forStars: progress.totalStars)
        SkyDailyBoard.refresh(&progress, day: day)

        progress.lastPlayed = result.game
        progress.timesPlayed[result.game.rawValue, default: 0] += 1
        progress.visited.insert(result.game.island)

        // "New best" means the record the cards show: the best in any difficulty. Each difficulty keeps its own too.
        outcome.isNewBest = result.score > progress.bestScore(result.game)
        let key = progress.bestKey(result.game, result.difficulty)
        if result.score > (progress.bestScores[key] ?? 0) { progress.bestScores[key] = result.score }

        var stars = result.tier.rawValue
        if result.completed {
            if progress.timesCompleted[result.game.rawValue, default: 0] == 0 { stars += firstCompletionBonus }
            progress.timesCompleted[result.game.rawValue, default: 0] += 1
            if progress.badges.insert(result.game.island.badge).inserted {
                outcome.newBadges.append(result.game.island.badge)
            }
        }

        for task in SkyDailyTask.allCases where !progress.dailyDone.contains(task) && task.isMet(by: result) {
            progress.dailyDone.insert(task)
            outcome.completedTasks.append(task)
            stars += taskBonus
        }

        progress.totalStars += stars
        outcome.starsEarned = stars

        for item in SkyAccessory.allCases where !progress.unlockedAccessories.contains(item) && item.isUnlocked(by: progress) {
            progress.unlockedAccessories.insert(item)
            outcome.newAccessories.append(item)
        }
        outcome.levelAfter = SkyPlayerLevel.level(forStars: progress.totalStars)
        return outcome
    }
}

/// The optional daily tasks. No streak, nothing is lost when one is skipped, and a task done earlier stays done
/// only for its own day.
public enum SkyDailyTask: String, CaseIterable, Codable, Sendable, Identifiable {
    case collectStars, waterCycle, snowflake, surviveStorm, restoreRainbow

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .collectStars: return "5 yıldız topla"
        case .waterCycle: return "Su döngüsü bulmacasını tamamla"
        case .snowflake: return "Bir kar tanesi birleştir"
        case .surviveStorm: return "Fırtınadan 30 saniye kaç"
        case .restoreRainbow: return "Gökkuşağının tüm renklerini tamamla"
        }
    }

    public var game: SkyGame {
        switch self {
        case .collectStars: return .starCatcher
        case .waterCycle: return .waterCycle
        case .snowflake: return .snowflakeWorkshop
        case .surviveStorm: return .stormEscape
        case .restoreRainbow: return .rainbowRescue
        }
    }

    public func isMet(by result: SkyGameResult) -> Bool {
        // Both flying games report collected stars, and the star task's title names neither.
        guard self == .collectStars || result.game == game else { return false }
        switch self {
        case .collectStars: return result.metrics.starsCollected >= 5
        case .waterCycle: return result.completed
        case .snowflake: return result.metrics.puzzlesSolved >= 1
        case .surviveStorm: return result.metrics.secondsSurvived >= 30
        case .restoreRainbow: return result.completed
        }
    }
}

public enum SkyDailyBoard {
    /// "2026-12-11" in the calendar's own time zone.
    public static func dayKey(for date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// A new day starts with an empty board; nothing carries over (and nothing is counted).
    public static func refresh(_ progress: inout SkyWorldProgress, day: String) {
        guard progress.dailyDay != day else { return }
        progress.dailyDay = day
        progress.dailyDone = []
    }
}
