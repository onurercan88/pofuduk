import Foundation

public struct MatchDayReport: Equatable, Sendable {
    public var facts: MatchDayFacts
    public var briefing: Briefing
    /// The same for the card and the screen.
    public var overview: MatchDayOverview

    /// The forecast behind the weather on the home card, when the home screen does not name its sources anyway (`home`: the
    /// forecast that screen credits). Both licences want the credit wherever the data is shown.
    public func uncreditedSnapshot(besides home: WeatherSnapshot?) -> WeatherSnapshot? {
        guard overview.condition != nil, let shown = facts.snapshot else { return nil }
        let named = Set([home?.source, home?.crossCheckSource].compactMap { $0 })
        return Set([shown.source, shown.crossCheckSource].compactMap { $0 }).isSubset(of: named) ? nil : shown
    }
}

/// Puts "Maç günü" together: the next match, the forecast at its ground (the last five days too when it is near), and the words.
public actor MatchDayService {
    /// The Worker's data changes twice a day; asking it again within the hour gives nothing new.
    public static let matchLifetime: TimeInterval = 3600
    /// Without a connection the last answer is still shown up to this age; the briefing says when the data is old.
    public static let maxStaleMatchAge: TimeInterval = 24 * 3600

    private struct CachedMatch {
        var answer: NextMatchResponse
        var fetchedAt: Date
    }

    private struct CachedPast {
        var ground: Place
        var past: PastWeather
    }

    private let matches: NextMatchProvider
    private let weather: WeatherRepository
    private let pastWeather: PastWeatherProvider
    private let readCatalog: @Sendable () -> ClubCatalog
    /// Read with the first report, not when the app starts: the bundled table is large.
    private lazy var catalog = readCatalog()
    private let commentary: MatchDayCommentary
    private let now: @Sendable () -> Date
    // Only the last club and the last ground: there is one favourite at a time.
    private var cachedMatch: CachedMatch?
    private var cachedPast: CachedPast?
    /// The club asked for last; nil after `clear()`. A late answer about any other club is neither kept nor shown.
    private var wantedClub: String?

    public init(matches: NextMatchProvider, weather: WeatherRepository, pastWeather: PastWeatherProvider,
                catalog: @escaping @autoclosure @Sendable () -> ClubCatalog = .bundled, commentary: MatchDayCommentary = MatchDayCommentary(),
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.matches = matches
        self.weather = weather
        self.pastWeather = pastWeather
        self.readCatalog = catalog
        self.commentary = commentary
        self.now = now
    }

    /// Throws `MatchDayError` when the next match is unknown. Weather that cannot be had does not throw: the report then
    /// says so, and still names the match. `CancellationError`: the task was cancelled, or the answer came after another
    /// club was asked for or `clear()` was called.
    public func report(for club: Club, userZone: TimeZone = .current, forceRefresh: Bool = false) async throws -> MatchDayReport {
        wantedClub = club.id
        let answer: NextMatchResponse
        do {
            answer = try await nextMatch(for: club, forceRefresh: forceRefresh)
        } catch {
            try checkStillWanted(club)
            throw error
        }
        try checkStillWanted(club)
        var facts = MatchDayFacts(club: club, answer: answer, catalog: catalog, now: now())
        if facts.fixture != nil, facts.plan != .passed, let ground = facts.ground {
            let tellsPast = commentary.tellsPastDays(facts, now: now(), userZone: userZone)
            async let past = tellsPast ? pastDays(at: ground, for: club) : nil
            do {
                facts.snapshot = try await weather.snapshot(for: ground, forceRefresh: forceRefresh)
            } catch {
                facts.forecastError = (error as? WeatherError) ?? .network
            }
            facts.past = await past
        }
        try checkStillWanted(club)
        let told = now()
        return MatchDayReport(facts: facts, briefing: commentary.briefing(for: facts, now: told, userZone: userZone),
                              overview: commentary.overview(for: facts, now: told, userZone: userZone))
    }

    /// Forgets the club and its match ("Verilerimi sil").
    public func clear() {
        wantedClub = nil
        cachedMatch = nil
        cachedPast = nil
    }

    private func checkStillWanted(_ club: Club) throws {
        try Task.checkCancellation()
        guard wantedClub == club.id else { throw CancellationError() }
    }

    private func nextMatch(for club: Club, forceRefresh: Bool) async throws -> NextMatchResponse {
        let cached = cachedMatch.flatMap { $0.answer.club == club.id ? $0 : nil }
        let age = cached.map { now().timeIntervalSince($0.fetchedAt) }
        if !forceRefresh, let cached, let age, (0..<Self.matchLifetime).contains(age), !isOver(cached.answer, for: club) {
            return cached.answer
        }
        do {
            let answer = try await matches.nextMatch(clubId: club.id)
            if wantedClub == club.id { cachedMatch = CachedMatch(answer: answer, fetchedAt: now()) }
            return answer
        } catch let error as MatchDayError {
            // A club the service does not know, or an answer it cannot read, is not cured by an old answer.
            // (A negative age, after the clock was set back, is no reason to hide the match.)
            if error == .network || error == .notReady, let cached, let age, age < Self.maxStaleMatchAge {
                return cached.answer
            }
            throw error
        }
    }

    private func isOver(_ answer: NextMatchResponse, for club: Club) -> Bool {
        answer.match != nil && MatchDayFacts(club: club, answer: answer, catalog: catalog, now: now()).plan == .passed
    }

    /// The days that are over do not change: asked once per ground and day. nil when they cannot be had.
    private func pastDays(at ground: Place, for club: Club) async -> PastWeather? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ground.timeZone
        if let cached = cachedPast, cached.ground == ground, cached.past.days.count == OpenMeteoPastWeather.dayCount,
           calendar.isDate(cached.past.retrievedAt, inSameDayAs: now()) {
            return cached.past
        }
        guard let past = try? await pastWeather.pastDays(for: ground) else { return nil }
        if wantedClub == club.id { cachedPast = CachedPast(ground: ground, past: past) }
        return past
    }
}
