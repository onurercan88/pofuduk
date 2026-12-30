import Foundation

public struct Stadium: Equatable, Sendable {
    /// As shown and said: Turkish for the grounds in Turkey.
    public var name: String
    /// Other names a fixture may use for it ("Şükrü Saracoğlu Stadium").
    public var aliases: [String]
    public var lat: Double
    public var lon: Double
    /// IANA id, e.g. "Europe/Istanbul": the kick-off is read in the stadium's zone, not the phone's.
    public var timezone: String

    public init(name: String, aliases: [String] = [], lat: Double, lon: Double, timezone: String) {
        self.name = name
        self.aliases = aliases
        self.lat = lat
        self.lon = lon
        self.timezone = timezone
    }
}

public struct Club: Equatable, Sendable {
    /// Stable id (the Wikidata item, e.g. "Q6601875").
    public var id: String
    public var name: String
    public var aliases: [String]
    /// One to three, the main one first; empty when the table has none for it.
    public var colors: [ClubColor]
    public var stadium: Stadium

    public init(id: String, name: String, aliases: [String] = [], colors: [ClubColor] = [], stadium: Stadium) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.colors = colors
        self.stadium = stadium
    }
}

/// A club found by name; `approximate` is true when it was found by the start of its name, not the whole name.
public struct ClubMatch: Equatable, Sendable {
    public var club: Club
    public var approximate: Bool

    public init(club: Club, approximate: Bool) {
        self.club = club
        self.approximate = approximate
    }
}

/// Why a catalog file was refused. It is refused as a whole: a half-read club table would put the wrong stadium on a map.
public enum ClubCatalogError: Error, Equatable, Sendable {
    case malformedJson
    /// The club (its id; "#" and its position when it has none) with a missing field, coordinates out of range or no time zone.
    case invalidClub(String)
}

public struct ClubCatalog: Sendable {
    /// Shortest start of a name that may stand for a whole name ("fener" is too short to trust: "ank" would be Ankara or Ankaragücü).
    public static let minPrefixLength = 4

    public let clubs: [Club]
    private let keys: [[String]]
    private let stadiumKeys: [[String]]

    public init(clubs: [Club]) {
        self.clubs = clubs
        var keys: [[String]] = []
        for club in clubs {
            var own: [String] = []
            for name in [club.name] + club.aliases {
                let folded = ClubName.fold(name)
                if !folded.isEmpty && !own.contains(folded) { own.append(folded) }
            }
            keys.append(own)
        }
        self.keys = keys
        self.stadiumKeys = clubs.map { ([$0.stadium.name] + $0.stadium.aliases).map(ClubName.fold) }
    }

    public func club(byId id: String) -> Club? {
        clubs.first { $0.id == id }
    }

    /// The club a source calls `name`: the one whose name or alias folds to the same text; if none, the one club
    /// whose folded name or alias starts with it (at least `minPrefixLength` characters). Two clubs that fit equally
    /// well are ambiguous and give nil: a wrong stadium is worse than none.
    public func match(_ name: String) -> Club? {
        lookup(name)?.club
    }

    public func lookup(_ name: String) -> ClubMatch? {
        let wanted = ClubName.fold(name)
        guard !wanted.isEmpty else { return nil }
        let exact = clubs.indices.filter { keys[$0].contains(wanted) }
        if exact.count == 1 { return ClubMatch(club: clubs[exact[0]], approximate: false) }
        if exact.count > 1 { return nil }
        guard wanted.count >= Self.minPrefixLength else { return nil }
        let prefixed = clubs.indices.filter { index in keys[index].contains { $0.hasPrefix(wanted) } }
        return prefixed.count == 1 ? ClubMatch(club: clubs[prefixed[0]], approximate: true) : nil
    }

    /// Clubs for a picker: those whose folded name or alias starts with the folded text, then those with a later word that
    /// does ("madrid": Real Madrid), each group in catalog order and each club once. Empty text gives every club.
    public func search(_ prefix: String) -> [Club] {
        let wanted = ClubName.fold(prefix)
        if wanted.isEmpty { return clubs }
        let first = clubs.indices.filter { index in keys[index].contains { $0.hasPrefix(wanted) } }
        let later = clubs.indices.filter { index in keys[index].contains { $0.contains(" " + wanted) } && !first.contains(index) }
        return (first + later).map { clubs[$0] }
    }

    /// The stadium whose folded name or alias equals the folded `name` (the first one in catalog order), nil for a blank name.
    public func stadium(named name: String) -> Stadium? {
        let wanted = ClubName.fold(name)
        guard !wanted.isEmpty, let index = stadiumKeys.firstIndex(where: { $0.contains(wanted) }) else { return nil }
        return clubs[index].stadium
    }

    /// Reads `{"clubs":[{"id","name","aliases","colors"?,"stadium":{"name","aliases"?,"lat","lon","timezone"}}]}`. Text fields are trimmed.
    /// A file that is not JSON, or has no `clubs` array, is `ClubCatalogError.malformedJson`. A club without an id or
    /// name, with `aliases` that are not a list of strings, a stadium missing its name, latitude outside -90...90,
    /// longitude outside -180...180 or an empty time zone rejects the whole file with `ClubCatalogError.invalidClub`.
    /// Missing (or null) `aliases` mean none; so do stadium `aliases` that are not a list of strings (they only help to find it)
    /// and `colors` that are not one to three of "#RRGGBB" (they are only a scarf).
    public static func decode(from data: Data) throws -> ClubCatalog {
        let file: File
        do { file = try JSONDecoder().decode(File.self, from: data) } catch { throw ClubCatalogError.malformedJson }
        var clubs: [Club] = []
        for (index, raw) in file.clubs.enumerated() {
            let id = raw.id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let label = id.isEmpty ? "#\(index)" : id
            guard !id.isEmpty, let name = raw.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  let aliases = raw.aliases,
                  let stadium = raw.stadium,
                  let stadiumName = stadium.name?.trimmingCharacters(in: .whitespacesAndNewlines), !stadiumName.isEmpty,
                  let lat = stadium.lat, lat.isFinite, (-90...90).contains(lat),
                  let lon = stadium.lon, lon.isFinite, (-180...180).contains(lon),
                  let zone = stadium.timezone?.trimmingCharacters(in: .whitespacesAndNewlines), !zone.isEmpty
            else { throw ClubCatalogError.invalidClub(label) }
            clubs.append(Club(id: id, name: name,
                              aliases: aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                              colors: raw.colors,
                              stadium: Stadium(name: stadiumName,
                                               aliases: stadium.aliases.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                                               lat: lat, lon: lon, timezone: zone)))
        }
        return ClubCatalog(clubs: clubs)
    }

    // A field of the wrong type counts as missing, so the error still names the club.
    private struct File: Decodable { var clubs: [RawClub] }

    private struct RawClub: Decodable {
        var id: String?
        var name: String?
        /// `[]` when the key is absent or null, nil when it is there but not a list of strings.
        var aliases: [String]?
        var colors: [ClubColor]
        var stadium: RawStadium?

        private enum Keys: String, CodingKey { case id, name, aliases, colors, stadium }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            id = try? c.decodeIfPresent(String.self, forKey: .id)
            name = try? c.decodeIfPresent(String.self, forKey: .name)
            if !c.contains(.aliases) || ((try? c.decodeNil(forKey: .aliases)) ?? false) {
                aliases = []
            } else {
                aliases = try? c.decode([String].self, forKey: .aliases)
            }
            let hexes = (try? c.decodeIfPresent([String].self, forKey: .colors)) ?? []
            let read = hexes.compactMap(ClubColor.init(hex:))
            colors = read.count == hexes.count && read.count <= 3 ? read : []
            stadium = try? c.decodeIfPresent(RawStadium.self, forKey: .stadium)
        }
    }

    private struct RawStadium: Decodable {
        var name: String?
        var aliases: [String]
        var lat: Double?
        var lon: Double?
        var timezone: String?

        private enum Keys: String, CodingKey { case name, aliases, lat, lon, timezone }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            name = try? c.decodeIfPresent(String.self, forKey: .name)
            aliases = (try? c.decodeIfPresent([String].self, forKey: .aliases)) ?? []
            lat = try? c.decodeIfPresent(Double.self, forKey: .lat)
            lon = try? c.decodeIfPresent(Double.self, forKey: .lon)
            timezone = try? c.decodeIfPresent(String.self, forKey: .timezone)
        }
    }
}
