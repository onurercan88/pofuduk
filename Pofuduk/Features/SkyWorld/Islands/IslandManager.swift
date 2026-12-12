import Foundation
import PofudukCore

/// What the island list and the island card show for one island.
struct IslandInfo: Identifiable, Equatable {
    let island: SkyIsland
    let bestScore: Int
    let hasBadge: Bool
    let isPlayable: Bool

    var id: SkyIsland { island }
    var game: SkyGame { island.game }

    /// One sentence for VoiceOver and for the list row's label.
    var spokenSummary: String {
        var parts = ["\(island.name)", "oyun: \(game.title)"]
        parts.append(bestScore > 0 ? "en yüksek puan \(bestScore)" : "henüz puan yok")
        if hasBadge { parts.append("rozet kazanıldı: \(island.badge.name)") }
        if !isPlayable { parts.append("oyun çok yakında") }
        return parts.joined(separator: ", ")
    }
}

/// The five islands as the player sees them, with their scores and badges.
@MainActor
struct IslandManager {
    let playableGames: Set<SkyGame>

    func islands(for progress: SkyWorldProgress) -> [IslandInfo] {
        SkyIsland.allCases.map { island in
            IslandInfo(island: island, bestScore: progress.bestScore(island.game),
                       hasBadge: progress.badges.contains(island.badge), isPlayable: playableGames.contains(island.game))
        }
    }

    func info(for island: SkyIsland, progress: SkyWorldProgress) -> IslandInfo {
        islands(for: progress).first { $0.island == island } ?? IslandInfo(island: island, bestScore: 0, hasBadge: false, isPlayable: false)
    }
}
