import Foundation

/// Everything the Sky World remembers, on this device only (no account, no network). Every field has a default and
/// is read with `decodeIfPresent`, so a later version can add fields without losing what was saved.
public struct SkyWorldProgress: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version = SkyWorldProgress.currentVersion
    public var totalStars = 0
    /// Best score per game and difficulty: `"stormEscape.adventure"` (see `bestKey`).
    public var bestScores: [String: Int] = [:]
    public var timesPlayed: [String: Int] = [:]
    public var timesCompleted: [String: Int] = [:]
    public var badges: Set<SkyBadge> = []
    public var unlockedAccessories: Set<SkyAccessory> = []
    /// Slot → accessory, as raw values (stays readable if a case is ever removed).
    public var equipped: [String: String] = [:]
    public var difficulty: SkyDifficulty = .default
    public var isSoundOn = true
    public var graphicsQuality: SkyGraphicsQuality = .automatic
    /// The player's own "move the camera less" switch, on top of the system's Reduce Motion.
    public var reducesCameraMotion = false
    /// Easier steering in the storm game: a smaller hit area and bigger arrow buttons' steps.
    public var easyControls = false
    /// Draw the world flat (2D) instead of in 3D: for slow devices, or simply because the player prefers it.
    public var prefersFlatView = false
    public var lastPlayed: SkyGame?
    public var visited: Set<SkyIsland> = []
    public var hasSeenWelcome = false
    public var dailyDay: String?
    public var dailyDone: Set<SkyDailyTask> = []

    public init() {}

    public func bestKey(_ game: SkyGame, _ difficulty: SkyDifficulty) -> String { "\(game.rawValue).\(difficulty.rawValue)" }

    public func bestScore(_ game: SkyGame, _ difficulty: SkyDifficulty) -> Int {
        bestScores[bestKey(game, difficulty)] ?? 0
    }

    /// The best over all difficulties (the island card's "en yüksek puan" when no difficulty is named).
    public func bestScore(_ game: SkyGame) -> Int {
        SkyDifficulty.allCases.map { bestScore(game, $0) }.max() ?? 0
    }

    public var level: Int { SkyPlayerLevel.level(forStars: totalStars) }

    public var equippedAccessories: [SkyAccessorySlot: SkyAccessory] {
        var result: [SkyAccessorySlot: SkyAccessory] = [:]
        for (slot, item) in equipped {
            guard let slot = SkyAccessorySlot(rawValue: slot), let item = SkyAccessory(rawValue: item),
                  unlockedAccessories.contains(item), item.slot == slot else { continue }
            result[slot] = item
        }
        return result
    }

    /// Puts on an accessory the player owns (one per slot). Returns false for one not earned yet.
    @discardableResult
    public mutating func equip(_ item: SkyAccessory) -> Bool {
        guard unlockedAccessories.contains(item) else { return false }
        equipped[item.slot.rawValue] = item.rawValue
        return true
    }

    public mutating func unequip(slot: SkyAccessorySlot) { equipped[slot.rawValue] = nil }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        version = read(.version, Self.currentVersion)
        totalStars = max(0, read(.totalStars, 0))
        bestScores = read(.bestScores, [:])
        timesPlayed = read(.timesPlayed, [:])
        timesCompleted = read(.timesCompleted, [:])
        badges = read(.badges, [])
        unlockedAccessories = read(.unlockedAccessories, [])
        equipped = read(.equipped, [:])
        difficulty = read(.difficulty, .default)
        isSoundOn = read(.isSoundOn, true)
        graphicsQuality = read(.graphicsQuality, .automatic)
        reducesCameraMotion = read(.reducesCameraMotion, false)
        easyControls = read(.easyControls, false)
        prefersFlatView = read(.prefersFlatView, false)
        lastPlayed = (try? c.decodeIfPresent(SkyGame.self, forKey: .lastPlayed)) ?? nil
        visited = read(.visited, [])
        hasSeenWelcome = read(.hasSeenWelcome, false)
        dailyDay = (try? c.decodeIfPresent(String.self, forKey: .dailyDay)) ?? nil
        dailyDone = read(.dailyDone, [])
    }

    private enum CodingKeys: String, CodingKey {
        case version, totalStars, bestScores, timesPlayed, timesCompleted, badges, unlockedAccessories, equipped
        case difficulty, isSoundOn, graphicsQuality, reducesCameraMotion, easyControls, prefersFlatView, lastPlayed, visited
        case hasSeenWelcome, dailyDay, dailyDone
    }
}

/// Where the progress is kept. The app uses UserDefaults; tests use memory.
public protocol SkyWorldProgressStoring: AnyObject {
    func load() -> SkyWorldProgress
    func save(_ progress: SkyWorldProgress)
    /// "Verilerimi sil".
    func erase()
}

public final class InMemorySkyWorldProgressStore: SkyWorldProgressStoring {
    public private(set) var stored: SkyWorldProgress?
    public init(_ initial: SkyWorldProgress? = nil) { stored = initial }
    public func load() -> SkyWorldProgress { stored ?? SkyWorldProgress() }
    public func save(_ progress: SkyWorldProgress) { stored = progress }
    public func erase() { stored = nil }
}

public final class DefaultsSkyWorldProgressStore: SkyWorldProgressStoring {
    public static let key = "pofuduk.skyWorld.progress.v1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Unreadable data never crashes or blocks the world: it starts fresh.
    public func load() -> SkyWorldProgress {
        guard let data = defaults.data(forKey: Self.key),
              let progress = try? JSONDecoder().decode(SkyWorldProgress.self, from: data) else { return SkyWorldProgress() }
        return progress
    }

    public func save(_ progress: SkyWorldProgress) {
        guard let data = try? JSONEncoder().encode(progress) else { return }
        defaults.set(data, forKey: Self.key)
    }

    public func erase() { defaults.removeObject(forKey: Self.key) }
}
