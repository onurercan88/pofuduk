import Foundation
import PofudukCore

struct DailyTaskStatus: Identifiable, Equatable {
    let task: SkyDailyTask
    let isDone: Bool
    var id: SkyDailyTask { task }
}

/// Turns every finished round into stars, badges, accessories and ticks on the daily list, through the one rule set
/// in the core (`SkyRewardEngine`). Every game reports here; no game has rewards of its own.
@MainActor
final class RewardManager {
    private let progress: GameProgressManager
    private let calendar: Calendar
    private let now: () -> Date

    init(progress: GameProgressManager, calendar: Calendar = .current, now: @escaping () -> Date = { Date() }) {
        self.progress = progress
        self.calendar = calendar
        self.now = now
    }

    @discardableResult
    func record(_ result: SkyGameResult) -> SkyRewardOutcome {
        var outcome = SkyRewardOutcome()
        let day = SkyDailyBoard.dayKey(for: now(), calendar: calendar)
        progress.update { outcome = SkyRewardEngine.apply(result, to: &$0, day: day) }
        return outcome
    }

    /// Today's tasks with their state (a new day starts empty, nothing is carried over).
    func dailyTasks() -> [DailyTaskStatus] {
        let day = SkyDailyBoard.dayKey(for: now(), calendar: calendar)
        let done = progress.progress.dailyDay == day ? progress.progress.dailyDone : []
        return SkyDailyTask.allCases.map { DailyTaskStatus(task: $0, isDone: done.contains($0)) }
    }
}
