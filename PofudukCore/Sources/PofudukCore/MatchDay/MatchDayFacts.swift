import Foundation

/// Everything known about the favourite club's next match and the weather at its ground; no words yet
/// (`MatchDayCommentary` finds those). The screen draws from the same facts, so card and voice cannot disagree.
public struct MatchDayFacts: Equatable, Sendable {
    public enum Side: Equatable, Sendable { case home, away }

    public var club: Club
    /// nil: the club has no match in the fixtures' window.
    public var fixture: MatchFixture?
    /// As shown and said: the app's own name of a club it knows, otherwise as the source writes it.
    public var homeName: String
    public var awayName: String
    /// Which side the favourite club is; nil when it cannot be told, or when the ground is not (surely) the home club's
    /// own: a final on neutral ground is nobody's home match.
    public var side: Side?
    public var confidence: KickoffConfidence
    public var plan: MatchDayPlan
    public var venue: ResolvedVenue?
    /// The venue as a forecast place; nil when the ground or its time zone is unknown. Then no weather is shown: a
    /// guessed zone would give the weather of the wrong hour.
    public var ground: Place?
    /// When the fixtures service last built its data.
    public var fixturesUpdatedAt: Date

    public var snapshot: WeatherSnapshot?
    /// Why there is no `snapshot` although there is a ground.
    public var forecastError: WeatherError?
    public var past: PastWeather?

    public init(club: Club, answer: NextMatchResponse, catalog: ClubCatalog, now: Date) {
        self.club = club
        fixturesUpdatedAt = answer.generatedAt
        fixture = answer.match
        guard let fixture = answer.match else {
            (homeName, awayName, confidence, plan) = ("", "", .unknown, .outOfRange)
            return
        }
        let home = catalog.lookup(fixture.home), away = catalog.lookup(fixture.away)
        homeName = Self.shownName(home, written: fixture.home)
        awayName = Self.shownName(away, written: fixture.away)

        let venue = VenueResolver.resolve(fixture, catalog: catalog)
        self.venue = venue
        var isHomeGround = true
        if let venue, venue.source != .homeClubStadium {
            isHomeGround = home.map { Self.isSamePlace(venue, $0.club.stadium) } ?? false
        } else if venue != nil, home?.approximate == false {
            isHomeGround = venue?.approximate == false
        }
        if isHomeGround {
            side = home?.club.id == club.id ? .home : (away?.club.id == club.id ? .away : nil)
        }

        let zone = (venue?.timezone ?? (isHomeGround ? home?.club.stadium.timezone : nil)).flatMap { TimeZone(identifier: $0) }
        if let venue, let zone {
            ground = Place(name: venue.name.isEmpty ? homeName : venue.name,
                           coordinate: Coordinate(latitude: venue.lat, longitude: venue.lon),
                           timeZoneIdentifier: zone.identifier, source: .manual)
        }
        confidence = KickoffRule.classify(fixture, now: now)
        plan = MatchDayHorizon.plan(fixture, confidence: confidence, now: now, zone: zone?.identifier)
    }

    /// The forecast hours around the kick-off for the card; empty when only the day is known.
    public var hours: [HourlyForecast] {
        guard case .hourly(let kickoff) = plan, let ground, let snapshot else { return [] }
        return KickoffHours.slice(snapshot.hourly, kickoff: kickoff, zone: ground.timeZoneIdentifier)
    }

    /// The daily forecast of the match's day at the ground; nil when the forecast does not reach it.
    public var day: DailyForecast? {
        guard let fixture, let ground, let snapshot else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ground.timeZone
        let start: Date?
        switch plan {
        case .hourly(let kickoff): start = calendar.startOfDay(for: kickoff)
        case .dayOnly(let dayStart, _): start = dayStart
        case .passed, .outOfRange: start = MatchDayHorizon.dayStart(of: fixture, calendar: calendar)
        }
        return start.flatMap { start in snapshot.daily.first { calendar.isDate($0.date, inSameDayAs: start) } }
    }

    /// The forecast of the coming days at the ground, today first: `MatchDayHorizon.listedDays` of them, or more to reach the
    /// day of a match that is inside the forecast.
    func comingDays(from now: Date) -> [DailyForecast] {
        guard let ground, let snapshot else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ground.timeZone
        let today = calendar.startOfDay(for: now), match = plan == .outOfRange ? nil : day?.date
        return snapshot.daily.filter { $0.date >= today }.enumerated()
            .filter { index, day in index < MatchDayHorizon.listedDays || match.map { day.date <= $0 } == true }.map(\.element)
    }

    /// A club found only by the start of its name keeps the source's spelling: it may be another club.
    private static func shownName(_ match: ClubMatch?, written: String) -> String {
        guard let match, !match.approximate else { return written }
        return match.club.name
    }

    /// Within about a kilometre.
    private static func isSamePlace(_ venue: ResolvedVenue, _ stadium: Stadium) -> Bool {
        abs(venue.lat - stadium.lat) < 0.01 && abs(venue.lon - stadium.lon) < 0.01
    }
}
