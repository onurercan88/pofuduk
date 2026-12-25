import XCTest
@testable import PofudukCore

/// The fixtures Worker's client and the service that puts "Maç günü" together; mirrored by the Android `MatchDayServiceTest`.
final class MatchDayServiceTests: XCTestCase {
    private typealias Data = MatchDayTestData

    /// Holds a request until the test lets it go on.
    private actor Gate {
        private var isOpen = false
        private var hasArrived = false
        private var inside: [CheckedContinuation<Void, Never>] = []
        private var outside: [CheckedContinuation<Void, Never>] = []

        func pass() async {
            hasArrived = true
            outside.forEach { $0.resume() }
            outside = []
            if !isOpen { await withCheckedContinuation { inside.append($0) } }
        }

        func arrival() async {
            if !hasArrived { await withCheckedContinuation { outside.append($0) } }
        }

        func open() {
            isOpen = true
            inside.forEach { $0.resume() }
            inside = []
        }
    }

    /// A clock the test moves.
    private final class Clock: @unchecked Sendable {
        var now: Date
        init(_ iso: String) { now = MatchDayTestData.utc(iso) }
    }

    private final class FakeMatches: NextMatchProvider, @unchecked Sendable {
        var answer: Result<NextMatchResponse, Error>
        /// The next request waits here and then gets the answer that was set when it was made.
        var gate: Gate?
        private(set) var asked: [String] = []
        init(_ answer: Result<NextMatchResponse, Error>) { self.answer = answer }
        func nextMatch(clubId: String) async throws -> NextMatchResponse {
            asked.append(clubId)
            let answer = answer, gate = gate
            self.gate = nil
            await gate?.pass()
            return try answer.get()
        }
    }

    private final class FakeWeather: WeatherRepository, @unchecked Sendable {
        var error: Error?
        private(set) var asked: [(place: Place, force: Bool)] = []
        func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
            asked.append((place, forceRefresh))
            if let error { throw error }
            let start = MatchDayTestData.utc("2026-12-22T00:00:00Z")
            return WeatherSnapshot(place: place, current: CurrentWeather(time: start, temperature: 18, feelsLike: 18, condition: .cloudy, humidity: 50, windSpeedKmh: 5),
                                   hourly: (0..<72).map { HourlyForecast(time: start.addingTimeInterval(Double($0) * 3600), temperature: 18, condition: .cloudy) },
                                   daily: [], source: .openMeteo, retrievedAt: start, expiresAt: start.addingTimeInterval(30 * 86_400))
        }
    }

    private final class FakePast: PastWeatherProvider, @unchecked Sendable {
        var error: Error?
        var dayCount = 5
        private(set) var asked: [Place] = []
        private let clock: Clock
        init(_ clock: Clock) { self.clock = clock }
        func pastDays(for place: Place) async throws -> PastWeather {
            asked.append(place)
            if let error { throw error }
            let first = clock.now.addingTimeInterval(-6 * 86_400)
            return PastWeather(days: (0..<dayCount).map {
                DailyForecast(date: first.addingTimeInterval(Double($0) * 86_400), minTemperature: 5, maxTemperature: 10, condition: .cloudy, precipitationSumMm: 0)
            }, retrievedAt: clock.now)
        }
    }

    private let istanbul = TimeZone(identifier: "Europe/Istanbul")!
    private let club = MatchDayTestData.fenerbahce

    private func answer(_ fixture: MatchFixture?, club: String = "fenerbahce") -> NextMatchResponse {
        NextMatchResponse(club: club, generatedAt: Data.utc("2026-12-22T06:00:00Z"), match: fixture)
    }

    private func setUp(_ fixture: MatchFixture?, now: String = "2026-12-22T09:00:00Z")
        -> (service: MatchDayService, clock: Clock, matches: FakeMatches, weather: FakeWeather, past: FakePast) {
        let clock = Clock(now), matches = FakeMatches(.success(answer(fixture))), weather = FakeWeather(), past = FakePast(clock)
        let service = MatchDayService(matches: matches, weather: weather, pastWeather: past, catalog: Data.catalog, now: { clock.now })
        return (service, clock, matches, weather, past)
    }

    private let tomorrow = MatchDayTestData.fixture(kickoff: MatchDayTestData.utc("2026-12-23T17:00:00Z"))

    // MARK: - Service

    func testAReportHasTheMatchTheForecastAtTheGroundAndTheLastDays() async throws {
        let t = setUp(tomorrow)
        let report = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(t.matches.asked, ["fenerbahce"])
        XCTAssertEqual(t.weather.asked.map(\.place.name), ["Recep Tayyip Erdoğan Stadyumu"])
        XCTAssertEqual(t.past.asked, t.weather.asked.map(\.place))
        XCTAssertEqual(report.facts.hours.count, 4)
        XCTAssertEqual(report.facts.past?.days.count, 5)
        XCTAssertEqual(report.briefing.sentences, [
            "Sıradaki Süper Lig maçı Kasımpaşa ile Fenerbahçe arasında.", "Maç yarın, başlama saati 20.00.",
            "Fenerbahçe deplasmanda, stat Recep Tayyip Erdoğan Stadyumu.", "Maç saatinde hava bulutlu, sıcaklık 18 derece.",
            "Maç sırasında yağış beklenmiyor.", "Futbol için güzel bir hava görünüyor.",
            "Stadın çevresinde son 5 gün yağışsız geçti, gündüz en yüksek sıcaklık 10 derece civarındaydı.",
        ])
    }

    func testTheMatchIsAskedOncePerHourAndTheLastDaysOncePerDay() async throws {
        let t = setUp(tomorrow)
        _ = try await t.service.report(for: club, userZone: istanbul)
        t.clock.now += 3599
        _ = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual([t.matches.asked.count, t.past.asked.count], [1, 1])
        t.clock.now += 1
        _ = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual([t.matches.asked.count, t.past.asked.count], [2, 1])
        t.clock.now = Data.utc("2026-12-22T21:00:00Z") // midnight at the ground
        _ = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual([t.matches.asked.count, t.past.asked.count], [3, 2])
    }

    func testRefreshingAsksAgainAndTellsTheWeatherSourceSo() async throws {
        let t = setUp(tomorrow)
        _ = try await t.service.report(for: club, userZone: istanbul)
        _ = try await t.service.report(for: club, userZone: istanbul, forceRefresh: true)
        XCTAssertEqual(t.matches.asked.count, 2)
        XCTAssertEqual(t.weather.asked.map(\.force), [false, true])
    }

    func testAnotherClubAndClearingForgetTheOldMatch() async throws {
        let t = setUp(tomorrow)
        _ = try await t.service.report(for: club, userZone: istanbul)
        t.matches.answer = .success(answer(nil, club: "galatasaray"))
        let other = try await t.service.report(for: Data.galatasaray, userZone: istanbul)
        XCTAssertNil(other.facts.fixture)
        XCTAssertEqual(t.matches.asked, ["fenerbahce", "galatasaray"])
        await t.service.clear()
        _ = try await t.service.report(for: Data.galatasaray, userZone: istanbul)
        XCTAssertEqual(t.matches.asked.count, 3)
    }

    func testWithoutAConnectionTheLastAnswerIsShownForADay() async throws {
        let t = setUp(tomorrow)
        _ = try await t.service.report(for: club, userZone: istanbul)
        t.matches.answer = .failure(MatchDayError.network)
        t.clock.now += 5 * 3600
        let kept = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(kept.facts.fixture, tomorrow)
        t.matches.answer = .failure(MatchDayError.notReady)
        let still = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(still.facts.fixture, tomorrow)
        // An answer the app cannot read, or a club the service does not know, is not covered up.
        for error in [MatchDayError.invalidResponse, .unknownClub] {
            t.matches.answer = .failure(error)
            await assertThrows(error) { _ = try await t.service.report(for: self.club, userZone: self.istanbul) }
        }
        t.clock.now += 19 * 3600 // a day old
        for error in [MatchDayError.network, .notReady] {
            t.matches.answer = .failure(error)
            await assertThrows(error) { _ = try await t.service.report(for: self.club, userZone: self.istanbul) }
        }
    }

    func testAClockSetBackAsksAgainButDoesNotHideTheMatch() async throws {
        let t = setUp(tomorrow)
        _ = try await t.service.report(for: club, userZone: istanbul)
        t.clock.now -= 120
        t.matches.answer = .failure(MatchDayError.network)
        let kept = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(kept.facts.fixture, tomorrow)
        XCTAssertEqual(t.matches.asked.count, 2)
    }

    /// Starts a report whose request for the match waits at the gate.
    private func held(_ t: (service: MatchDayService, clock: Clock, matches: FakeMatches, weather: FakeWeather, past: FakePast)) async
        -> (task: Task<MatchDayReport, Error>, gate: Gate) {
        let gate = Gate(), club = club, istanbul = istanbul
        t.matches.gate = gate
        let task = Task { try await t.service.report(for: club, userZone: istanbul) }
        await gate.arrival()
        return (task, gate)
    }

    private func assertCancelled(_ task: Task<MatchDayReport, Error>, line: UInt = #line) async {
        do {
            _ = try await task.value
            XCTFail("no error", line: line)
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)", line: line)
        }
    }

    func testAnAnswerThatComesAfterClearingIsNotKept() async throws {
        let t = setUp(tomorrow)
        let (task, gate) = await held(t)
        await t.service.clear()
        await gate.open()
        await assertCancelled(task)
        XCTAssertEqual([t.weather.asked.count, t.past.asked.count], [0, 0])
        _ = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(t.matches.asked, ["fenerbahce", "fenerbahce"])
    }

    func testALateAnswerAboutTheOldClubDoesNotPushOutTheNewOne() async throws {
        let t = setUp(tomorrow)
        let (task, gate) = await held(t)
        t.matches.answer = .success(answer(tomorrow, club: "galatasaray"))
        _ = try await t.service.report(for: Data.galatasaray, userZone: istanbul)
        await gate.open()
        await assertCancelled(task)
        _ = try await t.service.report(for: Data.galatasaray, userZone: istanbul)
        XCTAssertEqual(t.matches.asked, ["fenerbahce", "galatasaray"])
    }

    func testACancelledReportIsACancellationWhateverTheRequestSays() async {
        // The app's HTTP client reports a cancelled request as a network failure.
        for error in [MatchDayError.network, .invalidResponse] {
            let t = setUp(tomorrow)
            t.matches.answer = .failure(error)
            let (task, gate) = await held(t)
            task.cancel()
            await gate.open()
            await assertCancelled(task)
        }
    }

    func testAMatchThatIsOverIsAskedAgainWithinTheHour() async throws {
        let t = setUp(Data.fixture(kickoff: Data.utc("2026-12-22T06:30:00Z")))
        _ = try await t.service.report(for: club, userZone: istanbul)
        t.clock.now += 1800 // three hours after the kick-off: still "now"
        _ = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(t.matches.asked.count, 1)
        t.clock.now += 1
        t.matches.answer = .success(answer(tomorrow))
        let next = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(t.matches.asked.count, 2)
        XCTAssertEqual(next.facts.fixture, tomorrow)
    }

    func testFailedWeatherStillNamesTheMatch() async throws {
        let t = setUp(tomorrow)
        t.weather.error = WeatherError.rateLimited
        t.past.error = WeatherError.network
        let report = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(report.facts.forecastError, .rateLimited)
        XCTAssertNil(report.facts.past)
        XCTAssertEqual(report.briefing.sentences.count, 5)
        t.weather.error = URLError(.timedOut)
        let other = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(other.facts.forecastError, .network)
    }

    func testPastDaysThatAreShortOfFiveAreAskedAgain() async throws {
        let t = setUp(tomorrow)
        t.past.dayCount = 4
        _ = try await t.service.report(for: club, userZone: istanbul)
        _ = try await t.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(t.past.asked.count, 2)
    }

    func testNoWeatherIsAskedWithoutAMatchOrAGroundAndNoLastDaysForAMatchWeeksAway() async throws {
        for fixture in [nil, Data.fixture(home: "Bodø/Glimt", kickoff: Data.utc("2026-12-23T17:00:00Z")),
                        Data.fixture(kickoff: Data.utc("2026-12-22T05:00:00Z"))] {
            let t = setUp(fixture)
            _ = try await t.service.report(for: club, userZone: istanbul)
            XCTAssertEqual([t.weather.asked.count, t.past.asked.count], [0, 0])
        }
        let far = setUp(Data.fixture(kickoff: Data.utc("2027-01-10T16:00:00Z")))
        let report = try await far.service.report(for: club, userZone: istanbul)
        XCTAssertEqual([far.weather.asked.count, far.past.asked.count], [1, 0])
        XCTAssertNotNil(report.facts.snapshot)
        far.weather.error = WeatherError.rateLimited
        let failed = try await far.service.report(for: club, userZone: istanbul)
        XCTAssertEqual(failed.facts.forecastError, .rateLimited)
        XCTAssertEqual(failed.briefing.sentences, report.briefing.sentences, "the match has no forecast yet in any case")
    }

    // MARK: - The Worker's client

    private static let json = """
    {"club":"Q6601875","generatedAt":"2026-12-22T06:00:00Z","match":{"id":"m1","uefa":false,"home":"Kasimpasa","away":"Fenerbahce",
     "kickoffUtc":"2026-12-23T17:00:00Z","dateOnly":null,"finished":false}}
    """

    private func client(_ http: StubHTTPClient) -> WorkerNextMatchProvider {
        WorkerNextMatchProvider(http: http, baseURL: URL(string: "https://fixtures.example.invalid")!)
    }

    private func assertThrows(_ expected: MatchDayError, line: UInt = #line, _ body: () async throws -> Void) async {
        do {
            try await body()
            XCTFail("no error", line: line)
        } catch {
            XCTAssertEqual(error as? MatchDayError, expected, line: line)
        }
    }

    func testAsksTheWorkerForOneClubAndReadsTheAnswer() async throws {
        let http = StubHTTPClient(json: Self.json)
        let next = try await client(http).nextMatch(clubId: "Q6601875")
        XCTAssertEqual(http.requestedURLs.map(\.absoluteString), ["https://fixtures.example.invalid/next?club=Q6601875"])
        XCTAssertEqual(next.match?.home, "Kasimpasa")
        XCTAssertEqual(next.match?.kickoffUtc, Data.utc("2026-12-23T17:00:00Z"))
        _ = try? await client(http).nextMatch(clubId: "manual:bucaspor-1928")
        XCTAssertEqual(http.requestedURLs.last?.absoluteString, "https://fixtures.example.invalid/next?club=manual:bucaspor-1928")
    }

    func testTheWorkersErrorsAreTyped() async {
        func check(_ http: StubHTTPClient, _ expected: MatchDayError, line: UInt = #line) async {
            await assertThrows(expected, line: line) { _ = try await self.client(http).nextMatch(clubId: "Q6601875") }
        }
        await check(StubHTTPClient(status: 400), .unknownClub)
        await check(StubHTTPClient(status: 429), .notReady)
        for status in [500, 502, 503, 522] { await check(StubHTTPClient(status: status), .notReady) }
        await check(StubHTTPClient(status: 404), .invalidResponse)
        await check(StubHTTPClient(json: "<html>"), .invalidResponse)
        await check(StubHTTPClient(json: Self.json.replacingOccurrences(of: "Q6601875", with: "Q495299")), .invalidResponse)
        await check(StubHTTPClient(error: WeatherError.network), .network)
        await check(StubHTTPClient(error: URLError(.notConnectedToInternet)), .network)
    }

    func testACancelledRequestStaysACancellation() async {
        do {
            _ = try await client(StubHTTPClient(error: CancellationError())).nextMatch(clubId: "Q6601875")
            XCTFail("no error")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testEveryErrorHasItsOwnTurkishSentence() {
        let all: [MatchDayError] = [.network, .notReady, .unknownClub, .invalidResponse]
        XCTAssertEqual(Set(all.map(\.turkishExplanation)).count, all.count)
    }
}
