import Foundation

/// Where a resolved venue came from, best first.
public enum VenueSource: String, Equatable, Sendable {
    /// The fixture itself carried coordinates (UEFA rows, neutral venues).
    case fixtureCoordinates
    /// The fixture named a stadium that the club table knows.
    case catalogStadium
    /// The ground of the home team, found in the club table.
    case homeClubStadium
}

public struct ResolvedVenue: Equatable, Sendable {
    public var name: String
    public var lat: Double
    public var lon: Double
    /// IANA id of the stadium's zone; nil when only the fixture's own coordinates are known and its stadium is not in the table.
    public var timezone: String?
    public var source: VenueSource
    /// True when the home club's ground is only probable: the club was found by the start of its name, not by its whole
    /// name, or the fixture names a ground that the table does not know (another spelling, or neutral ground).
    public var approximate: Bool

    public init(name: String, lat: Double, lon: Double, timezone: String?, source: VenueSource, approximate: Bool = false) {
        self.name = name
        self.lat = lat
        self.lon = lon
        self.timezone = timezone
        self.source = source
        self.approximate = approximate
    }
}

public enum VenueResolver {
    /// The place whose weather the match is about: (a) the fixture's own coordinates, else (b) its stadium name found
    /// in the club table, else (c) the home club's stadium, else nil. The favourite club is never consulted: the
    /// derby is at Kadıköy only when Fenerbahçe is listed as home.
    public static func resolve(_ fixture: MatchFixture, catalog: ClubCatalog) -> ResolvedVenue? {
        let venueName = fixture.venueName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let home = catalog.lookup(fixture.home)
        let named = venueName.flatMap { name in catalog.stadium(named: name) ?? home.flatMap { Self.ownGround(of: $0.club, with: name) } }

        if let lat = fixture.venueLat, let lon = fixture.venueLon, lat.isFinite, lon.isFinite,
           (-90...90).contains(lat), (-180...180).contains(lon) {
            return ResolvedVenue(name: venueName ?? "", lat: lat, lon: lon, timezone: named?.timezone,
                                 source: .fixtureCoordinates)
        }
        if let named {
            return ResolvedVenue(name: named.name, lat: named.lat, lon: named.lon, timezone: named.timezone,
                                 source: .catalogStadium)
        }
        if let home {
            let stadium = home.club.stadium
            return ResolvedVenue(name: stadium.name, lat: stadium.lat, lon: stadium.lon, timezone: stadium.timezone,
                                 source: .homeClubStadium, approximate: home.approximate || !(venueName?.isEmpty ?? true))
        }
        return nil
    }

    /// "RAMS Park, İstanbul": a ground written with its city. Only the home club's own ground is recognised by the part
    /// before the comma; the "Central Stadium" of somebody else could be anywhere.
    private static func ownGround(of club: Club, with name: String) -> Stadium? {
        let part = ClubName.fold(String(name.prefix { $0 != "," }))
        return ([club.stadium.name] + club.stadium.aliases).map(ClubName.fold).contains(part) ? club.stadium : nil
    }
}
