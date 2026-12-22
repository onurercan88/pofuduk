import XCTest
import PofudukCore
@testable import Pofuduk

@MainActor
final class MatchDayViewModelTests: XCTestCase {
    /// Answers with a match tomorrow; a club in `held` waits until it is released.
    private actor Matches: NextMatchProvider {
        private(set) var asked: [String] = []
        private var error: MatchDayError?
        private var held: Set<String> = []
        private var waiting: [String: CheckedContinuation<Void, Never>] = [:]

        func fail(with error: MatchDayError?) { self.error = error }
        func hold(_ clubId: String) { held.insert(clubId) }
        func release(_ clubId: String) {
            held.remove(clubId)
            waiting.removeValue(forKey: clubId)?.resume()
        }
        func isWaiting(_ clubId: String) -> Bool { waiting[clubId] != nil }

        func nextMatch(clubId: String) async throws -> NextMatchResponse {
            asked.append(clubId)
            if held.contains(clubId) { await withCheckedContinuation { waiting[clubId] = $0 } }
            if let error { throw error }
            let name = ClubCatalog.bundled.club(byId: clubId)?.name ?? clubId
            return NextMatchResponse(club: clubId, generatedAt: Date(),
                                     match: MatchFixture(id: "t", home: name, away: "Rakip", kickoffUtc: Date().addingTimeInterval(86_400)))
        }
    }

    private struct Weather: WeatherRepository {
        func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
            MockWeatherData.snapshot(.sunny, now: Date(), place: place)
        }
    }

    private struct NoPastDays: PastWeatherProvider {
        func pastDays(for place: Place) async throws -> PastWeather { throw WeatherError.noData }
    }

    private let matches = Matches()
    private let fenerbahce = ClubCatalog.bundled.match("Fenerbahçe")!
    private let galatasaray = ClubCatalog.bundled.match("Galatasaray")!

    private func makeViewModel() -> MatchDayViewModel {
        let service = MatchDayService(matches: matches, weather: Weather(), pastWeather: NoPastDays())
        let viewModel = MatchDayViewModel()
        viewModel.service = { service }
        return viewModel
    }

    private func waitUntilHeld(_ clubId: String) async {
        for _ in 0..<500 {
            if await matches.isWaiting(clubId) { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("no request for \(clubId)")
    }

    func testNothingIsAskedWithoutAClub() async {
        let vm = makeViewModel()
        await vm.load()
        XCTAssertEqual(vm.state, .noClub)
        let asked = await matches.asked
        XCTAssertEqual(asked, [])
    }

    func testAClubsMatchIsShownAndTold() async {
        let vm = makeViewModel()
        var told: [Briefing] = []
        vm.onNarrate = { told.append($0) }
        vm.show(fenerbahce)
        XCTAssertEqual(vm.state, .loading)
        vm.narrate()
        XCTAssertEqual(told, [], "nothing to tell yet")
        await vm.load()
        XCTAssertEqual(vm.report?.overview.title, "Fenerbahçe – Rakip")
        vm.narrate()
        XCTAssertEqual(told.count, 1)
        XCTAssertEqual(told.first, vm.report?.briefing)
        vm.reset()
        XCTAssertEqual(vm.state, .noClub)
        XCTAssertNil(vm.club)
    }

    func testClosingTheScreenDoesNotLeaveItLoading() async {
        await matches.hold(fenerbahce.id)
        let vm = makeViewModel()
        vm.show(fenerbahce)
        let screen = Task { await vm.load() }
        await waitUntilHeld(fenerbahce.id)
        screen.cancel()
        await matches.release(fenerbahce.id)
        await screen.value
        XCTAssertNotNil(vm.report)
    }

    func testASecondLoadJoinsTheRunningOne() async {
        await matches.hold(fenerbahce.id)
        let vm = makeViewModel()
        vm.show(fenerbahce)
        let first = Task { await vm.load() }
        await waitUntilHeld(fenerbahce.id)
        let second = Task { await vm.load() }
        try? await Task.sleep(for: .milliseconds(50))
        await matches.release(fenerbahce.id)
        await first.value
        await second.value
        XCTAssertNotNil(vm.report)
        let asked = await matches.asked
        XCTAssertEqual(asked, [fenerbahce.id])
    }

    func testALateAnswerAboutTheOldClubIsNotShown() async {
        await matches.hold(fenerbahce.id)
        let vm = makeViewModel()
        vm.show(fenerbahce)
        let old = Task { await vm.load() }
        await waitUntilHeld(fenerbahce.id)
        vm.show(galatasaray)
        await vm.load()
        XCTAssertEqual(vm.report?.facts.club, galatasaray)
        await matches.release(fenerbahce.id)
        await old.value
        XCTAssertEqual(vm.report?.facts.club, galatasaray)
    }

    func testAFailureIsExplainedAndTriedAgain() async {
        await matches.fail(with: .notReady)
        let vm = makeViewModel()
        vm.show(fenerbahce)
        await vm.load()
        XCTAssertEqual(vm.state, .failed(MatchDayError.notReady.turkishExplanation))
        await matches.fail(with: nil)
        await vm.load()
        XCTAssertNotNil(vm.report)
    }

    func testWhatIsOnScreenStaysWhileItIsRefreshed() async {
        let vm = makeViewModel()
        vm.show(fenerbahce)
        await vm.load()
        let shown = vm.state
        await matches.hold(fenerbahce.id)
        let refresh = Task { await vm.load(forceRefresh: true) }
        await waitUntilHeld(fenerbahce.id)
        XCTAssertEqual(vm.state, shown)
        await matches.release(fenerbahce.id)
        await refresh.value
        XCTAssertNotNil(vm.report)
    }
}
