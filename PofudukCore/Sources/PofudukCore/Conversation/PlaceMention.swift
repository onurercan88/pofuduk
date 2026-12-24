import Foundation

/// A name from a question ("Kadıköy'de hava nasıl?") that no offline list knows. The app looks it up with Apple's
/// geocoding; this decides whether what came back is the place that was asked about, so a question about one place
/// is never answered with another.
public enum PlaceMention {
    /// What the geocoder calls a result that has no name of its own (a country, a region): not a place to ask about.
    public static let unnamedPlace = "Seçilen konum"
    /// What the place of a device fix is called when nobody could name it.
    public static let unnamedHere = "Bulunduğun konum"

    /// Whether others can be told this name: to them "Bulunduğun konum" would be where they are.
    public static func hasName(_ place: Place) -> Bool { place.name != unnamedPlace && place.name != unnamedHere }

    /// The result, named as it was asked about ("Kadıköy", not its province "İstanbul"), if its name or district is the
    /// mention: the same, its first word(s) ("Frankfurt" ↔ "Frankfurt am Main") or one or two letters off
    /// ("Hannovr"). `exactly`: for a guess (a word that may be no name at all) only the same name counts.
    public static func named(_ mention: String, by place: Place, exactly: Bool = false) -> Place? {
        guard place.name != unnamedPlace else { return nil }
        let wanted = WorldCities.normalize(mention)
        guard wanted.count >= 3 else { return nil }
        let label = [place.name, place.district].compactMap { $0 }.first { candidate in
            let name = WorldCities.normalize(candidate)
            if name == wanted { return true }
            if exactly { return false }
            if wanted.count >= 4, name.hasPrefix(wanted + " ") || name.hasPrefix(wanted + "-") { return true }
            let allowed = wanted.count >= 8 ? 2 : (wanted.count >= 5 ? 1 : 0)
            return allowed > 0 && editDistance(wanted, name) <= allowed
        }
        guard let label else { return nil }
        var found = place
        found.name = label
        found.district = nil
        return found
    }

    /// The first result that is the named place.
    public static func firstMatch(for mention: String, in places: [Place], exactly: Bool = false) -> Place? {
        places.lazy.compactMap { named(mention, by: $0, exactly: exactly) }.first
    }

    /// Levenshtein distance; names are short, so the plain two-row version is enough.
    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        for (i, left) in a.enumerated() {
            var current = [i + 1]
            for (j, right) in b.enumerated() {
                current.append(min(previous[j + 1] + 1, current[j] + 1, previous[j] + (left == right ? 0 : 1)))
            }
            previous = current
        }
        return previous[b.count]
    }
}
