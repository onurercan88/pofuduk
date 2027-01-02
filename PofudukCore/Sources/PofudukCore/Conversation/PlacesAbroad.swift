import Foundation

/// The places abroad in "Konum seç". The results in Turkey are shown first; this decides whether the whole world is searched as
/// well, and which of its results are added below them.
public enum PlacesAbroad {
    /// A result this close to a listed city is that city, whatever the geocoder calls it ("London", "Londra").
    static let sameCityKm = 20.0

    /// False when the typed name itself is there already ("Kadıköy", "Berlin"): the geocoder is not asked a second time.
    public static func isSearchNeeded(for text: String, inTurkey: [Place]) -> Bool {
        let offered = TurkishProvinces.search(text).map(\.place) + inTurkey + listedCities(text).map(\.place)
        return PlaceMention.firstMatch(for: text, in: offered, exactly: true) == nil
    }

    /// What the worldwide search adds, named by the city. No two of them have the same name and province.
    public static func additions(from results: [Place], for text: String) -> [Place] {
        let cities = listedCities(text)   // in the list below already
        var seen: Set<[String?]> = []
        return results.filter { place in
            !place.isInTurkey && place.name != PlaceMention.unnamedPlace
                && !cities.contains { NearbyDestinations.distanceKm($0.coordinate, place.coordinate) < sameCityKm }
                && seen.insert([place.name, place.province]).inserted
        }
        .map(\.withoutCountyAbroad)
    }

    /// Whether the offline lists in "Konum seç" have something for the text.
    public static func isListed(_ text: String) -> Bool {
        !TurkishProvinces.search(text).isEmpty || !listedCities(text).isEmpty
    }

    private static func listedCities(_ text: String) -> [WorldCities.City] {
        WorldCities.Region.allCases.flatMap { WorldCities.search(text, in: $0) }
    }
}
