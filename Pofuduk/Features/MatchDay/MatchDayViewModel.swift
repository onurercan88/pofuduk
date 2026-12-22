import Foundation
import Observation
import PofudukCore

/// "Maç Günü": the favourite club's next match and the weather at its ground, for the home card and the screen.
@MainActor
@Observable
final class MatchDayViewModel {
    enum State: Equatable {
        case noClub
        case loading
        case loaded(MatchDayReport)
        case failed(String)
    }

    private(set) var state: State = .noClub
    /// nil until the user picks one.
    private(set) var club: Club?

    /// nil = not offered (see `DependencyContainer.offersMatchDay`).
    @ObservationIgnored var service: () -> MatchDayService? = { nil }
    /// Set by the home screen, which owns speech and subtitles.
    @ObservationIgnored var onNarrate: (Briefing) -> Void = { _ in }
    /// The load that writes `state`. It is not tied to the screen: closing that never leaves "loading" behind.
    @ObservationIgnored private var running: Task<Void, Never>?

    var report: MatchDayReport? {
        if case .loaded(let report) = state { return report }
        return nil
    }

    /// Another favourite, or none.
    func show(_ club: Club?) {
        guard club != self.club else { return }
        stop()
        self.club = club
        state = club == nil ? .noClub : .loading
    }

    /// What is on screen stays until the answer is there. A load that is already running is joined, unless the user
    /// asked for fresh data.
    func load(forceRefresh: Bool = false) async {
        if let running, !forceRefresh { return await running.value }
        guard let club, let service = service() else { return }
        stop()
        let task = Task { await self.fetch(club, from: service, forceRefresh: forceRefresh) }
        running = task
        await task.value
    }

    /// "Pofuduk anlatsın"
    func narrate() {
        guard let report else { return }
        onNarrate(report.briefing)
    }

    /// "Delete my data": nothing from before stays on screen.
    func reset() { show(nil) }

    private func stop() {
        running?.cancel()
        running = nil
    }

    /// A cancelled load writes nothing: another one has taken its place.
    private func fetch(_ club: Club, from service: MatchDayService, forceRefresh: Bool) async {
        if report == nil { state = .loading }
        let result: State
        do {
            result = .loaded(try await service.report(for: club, forceRefresh: forceRefresh))
        } catch {
            result = .failed((error as? MatchDayError ?? .network).turkishExplanation)
        }
        guard !Task.isCancelled else { return }
        running = nil
        state = result
    }
}
