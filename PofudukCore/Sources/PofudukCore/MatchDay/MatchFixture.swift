import Foundation

// "Maç günü" (see MATCHDAY.md): the weather where and when the favourite club's next match is played. A fixture comes
// from the owner-run fixtures Worker (`GET /next?club=<id>`, JSON) or from a calendar (ICS) file. Same shapes, rules
// and names as the Android app (package `matchday`).

/// Why a fixture or the "/next" answer could not be read. Nothing here ever crashes: bad network data is an error.
public enum MatchFixtureError: Error, Equatable, Sendable {
    /// Not JSON, not an object, or a field of the wrong type.
    case malformedJson
    /// A required field is absent or blank.
    case missingField(String)
    /// A date or time field that is not a real date ("2026-02-30", "17:00", ...). Carries the field name.
    case badDate(String)
}

/// One match. `kickoffUtc` is nil when only the day is known (then `dateOnly` carries it, "yyyy-MM-dd").
public struct MatchFixture: Equatable, Sendable {
    public var id: String
    public var competition: String?
    public var isUefa: Bool
    public var home: String
    public var away: String
    public var kickoffUtc: Date?
    /// "yyyy-MM-dd": set when only the date is known.
    public var dateOnly: String?
    public var venueName: String?
    public var venueLat: Double?
    public var venueLon: Double?
    public var finished: Bool

    public init(id: String, competition: String? = nil, isUefa: Bool = false, home: String, away: String,
                kickoffUtc: Date? = nil, dateOnly: String? = nil, venueName: String? = nil,
                venueLat: Double? = nil, venueLon: Double? = nil, finished: Bool = false) {
        self.id = id
        self.competition = competition
        self.isUefa = isUefa
        self.home = home
        self.away = away
        self.kickoffUtc = kickoffUtc
        self.dateOnly = dateOnly
        self.venueName = venueName
        self.venueLat = venueLat
        self.venueLon = venueLon
        self.finished = finished
    }

    /// Reads one "match" object of the contract; throws `MatchFixtureError`, never anything else.
    public static func decode(from data: Data) throws -> MatchFixture {
        try MatchFixtureJSON.decode(MatchFixture.self, from: data)
    }
}

extension MatchFixture: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, competition, uefa, home, away, kickoffUtc, dateOnly, venueName, venueLat, venueLon, finished
    }

    /// Every string is trimmed and an empty one counts as absent. Required: `id`, `home`, `away` and at least one of
    /// `kickoffUtc` / `dateOnly`. `uefa` and `finished` default to false. Coordinates that are not a complete pair inside -90...90 / -180...180 are left out (the resolver then
    /// falls back to the club table) rather than failing the whole match.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String? {
            guard let value = try c.decodeIfPresent(String.self, forKey: key) else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        func required(_ key: CodingKeys) throws -> String {
            guard let value = try text(key) else { throw MatchFixtureError.missingField(key.rawValue) }
            return value
        }

        let kickoff: Date?
        if let raw = try text(.kickoffUtc) {
            guard let parsed = MatchDayDates.parseIsoInstant(raw) else { throw MatchFixtureError.badDate("kickoffUtc") }
            kickoff = parsed
        } else {
            kickoff = nil
        }
        let day: String?
        if let raw = try text(.dateOnly) {
            guard MatchDayDates.parseDateOnly(raw) != nil else { throw MatchFixtureError.badDate("dateOnly") }
            day = raw
        } else {
            day = nil
        }

        let lat = try c.decodeIfPresent(Double.self, forKey: .venueLat)
        let lon = try c.decodeIfPresent(Double.self, forKey: .venueLon)
        let hasCoordinates = lat.map { $0.isFinite && (-90...90).contains($0) } == true
            && lon.map { $0.isFinite && (-180...180).contains($0) } == true

        let id = try required(.id)
        let home = try required(.home)
        let away = try required(.away)
        guard kickoff != nil || day != nil else { throw MatchFixtureError.missingField("kickoffUtc") }
        self.init(id: id, competition: try text(.competition),
                  isUefa: try c.decodeIfPresent(Bool.self, forKey: .uefa) ?? false,
                  home: home, away: away, kickoffUtc: kickoff, dateOnly: day, venueName: try text(.venueName),
                  venueLat: hasCoordinates ? lat : nil, venueLon: hasCoordinates ? lon : nil,
                  finished: try c.decodeIfPresent(Bool.self, forKey: .finished) ?? false)
    }
}

/// The answer of `GET /next?club=<clubId>`: `match` is nil when the club has no match in the Worker's window.
public struct NextMatchResponse: Equatable, Sendable {
    public var club: String
    public var generatedAt: Date
    public var match: MatchFixture?

    public init(club: String, generatedAt: Date, match: MatchFixture?) {
        self.club = club
        self.generatedAt = generatedAt
        self.match = match
    }

    /// Reads the whole answer; throws `MatchFixtureError`, never anything else. `club` and `generatedAt` are required,
    /// and so is the `match` key itself (null is a valid value, absence is a broken answer).
    public static func decode(from data: Data) throws -> NextMatchResponse {
        try MatchFixtureJSON.decode(NextMatchResponse.self, from: data)
    }
}

extension NextMatchResponse: Decodable {
    private enum CodingKeys: String, CodingKey { case club, generatedAt, match }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let club = (try c.decodeIfPresent(String.self, forKey: .club) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !club.isEmpty else { throw MatchFixtureError.missingField("club") }
        let stamp = (try c.decodeIfPresent(String.self, forKey: .generatedAt) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stamp.isEmpty else { throw MatchFixtureError.missingField("generatedAt") }
        guard let generated = MatchDayDates.parseIsoInstant(stamp) else { throw MatchFixtureError.badDate("generatedAt") }
        guard c.contains(.match) else { throw MatchFixtureError.missingField("match") }
        let match = try c.decodeNil(forKey: .match) ? nil : try c.decode(MatchFixture.self, forKey: .match)
        self.init(club: club, generatedAt: generated, match: match)
    }
}

private enum MatchFixtureJSON {
    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch let error as MatchFixtureError {
            throw error
        } catch {
            throw MatchFixtureError.malformedJson
        }
    }
}
