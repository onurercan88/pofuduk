import XCTest
@testable import PofudukCore

/// Places abroad as the place of the home screen: what counts as Turkey, how they are named, and which of them "Konum seç" adds.
final class PlacesAbroadTests: XCTestCase {
    private func place(_ name: String, _ province: String? = nil, district: String? = nil, at latitude: Double, _ longitude: Double,
                       zone: String = "Europe/Istanbul") -> Place {
        Place(name: name, district: district, province: province, coordinate: Coordinate(latitude: latitude, longitude: longitude),
              timeZoneIdentifier: zone, source: .manual)
    }

    // MARK: - In Turkey or not

    func testPlacesInTurkey() {
        for province in TurkishProvinces.all { XCTAssertTrue(province.place.isInTurkey, province.name) }
        let places = [
            place("Edirne", "Edirne", at: 41.68, 26.56), place("Kars", "Kars", at: 40.60, 43.10),
            place("Hakkâri", "Hakkâri", district: "Yüksekova", at: 37.57, 44.28),
            place("Çanakkale", "Çanakkale", district: "Gökçeada", at: 40.20, 25.91),
            place(PlaceMention.unnamedHere, at: 39.93, 32.86),
            // The name of the province is enough: a phone that is set to another time zone, or none at all.
            place("İstanbul", "Istanbul", at: 41.01, 28.98, zone: "Europe/Berlin"), place("Muğla", at: 37.22, 28.36, zone: ""),
        ]
        for place in places { XCTAssertTrue(place.isInTurkey, place.displayName) }
    }

    func testPlacesAbroad() {
        for city in WorldCities.all { XCTAssertFalse(city.place.isInTurkey, city.name) }
        let places = [
            // Inside the box around Turkey.
            place("Midilli", "Kuzey Ege", at: 39.10, 26.55, zone: "Europe/Athens"),
            place("Batum", "Acara", at: 41.65, 41.64, zone: "Asia/Tbilisi"),
            place("Halep", "Halep", at: 36.20, 37.16, zone: "Asia/Damascus"), place("Batum", "Acara", at: 41.65, 41.64, zone: ""),
            // Outside it, whatever the time zone says.
            place("Lefkoşa", "Lefkoşa", at: 35.17, 33.36, zone: "Asia/Nicosia"), place("Lefkoşa", "Lefkoşa", at: 35.17, 33.36),
            place("Berlin", "Berlin", at: 52.52, 13.41, zone: "Europe/Berlin"),
            place("Ordu", "Ordu", at: 50.00, 10.00, zone: "Europe/Berlin"),
        ]
        for place in places { XCTAssertFalse(place.isInTurkey, place.displayName) }
    }

    // MARK: - Named by the city

    func testAPlaceAbroadIsNamedWithoutItsCounty() {
        let augsburg = place("Augsburg", "Bavyera", district: "Schwaben", at: 48.37, 10.90, zone: "Europe/Berlin")
        XCTAssertEqual(augsburg.withoutCountyAbroad.displayName, "Augsburg")
        XCTAssertEqual(augsburg.withoutCountyAbroad.province, "Bavyera")
        let losAngeles = place("Los Angeles", "CA", district: "Los Angeles County", at: 34.05, -118.24, zone: "America/Los_Angeles")
        XCTAssertNil(losAngeles.withoutCountyAbroad.district)
    }

    func testTheCountyStaysWhereTheNameIsTheProvince() {
        let cornwall = place("England", "England", district: "Cornwall", at: 50.27, -5.05, zone: "Europe/London")
        XCTAssertEqual(cornwall.withoutCountyAbroad, cornwall, "no city known")
        let berlin = place("Berlin", "Berlin", district: "Berlin", at: 52.52, 13.41, zone: "Europe/Berlin")
        XCTAssertEqual(berlin.withoutCountyAbroad, berlin)
        XCTAssertEqual(berlin.withoutCountyAbroad.displayName, "Berlin")
    }

    func testADistrictInTurkeyStays() {
        let kadikoy = place("İstanbul", "İstanbul", district: "Kadıköy", at: 40.99, 29.03)
        XCTAssertEqual(kadikoy.withoutCountyAbroad.displayName, "Kadıköy, İstanbul")
        // Named by the district although the province is another name.
        let bodrum = place("Bodrum", "Muğla", district: "Bodrum Merkez", at: 37.03, 27.43)
        XCTAssertEqual(bodrum.withoutCountyAbroad, bodrum)
    }

    // MARK: - "Konum seç": whether the whole world is searched

    func testTheWorldIsNotSearchedForANameThatIsThere() {
        let kadikoy = place("İstanbul", "İstanbul", district: "Kadıköy", at: 40.99, 29.03)
        XCTAssertFalse(PlacesAbroad.isSearchNeeded(for: "Kadıköy", inTurkey: [kadikoy]))
        XCTAssertFalse(PlacesAbroad.isSearchNeeded(for: "kadikoy ", inTurkey: [kadikoy]))
        XCTAssertFalse(PlacesAbroad.isSearchNeeded(for: "Muğla", inTurkey: []), "a province")
        XCTAssertFalse(PlacesAbroad.isSearchNeeded(for: "Londra", inTurkey: []), "a listed city")
    }

    func testTheWorldIsSearchedForAnythingElse() {
        let kadikoy = place("İstanbul", "İstanbul", district: "Kadıköy", at: 40.99, 29.03)
        XCTAssertTrue(PlacesAbroad.isSearchNeeded(for: "Augsburg", inTurkey: []))
        XCTAssertTrue(PlacesAbroad.isSearchNeeded(for: "Kadı", inTurkey: [kadikoy]), "only the beginning of a name")
        XCTAssertTrue(PlacesAbroad.isSearchNeeded(for: "Almanya", inTurkey: []), "the list has cities of it, no such city")
    }

    // MARK: - "Konum seç": what is added

    func testACityAbroadIsAddedWithItsRegion() {
        let found = PlacesAbroad.additions(from: [place("Augsburg", "Bavyera", district: "Schwaben", at: 48.37, 10.90,
                                                        zone: "Europe/Berlin")], for: "Augsburg")
        XCTAssertEqual(found.map(\.displayName), ["Augsburg"])
        XCTAssertEqual(found.first?.searchRow.title, "Augsburg")
        XCTAssertEqual(found.first?.searchRow.detail, "Bavyera")
        XCTAssertEqual(found.first?.timeZoneIdentifier, "Europe/Berlin")
    }

    func testTurkeyAndPlacesWithoutANameAreLeftOut() {
        let results = [
            place("İstanbul", "İstanbul", district: "Kartal", at: 40.89, 29.19),
            place(PlaceMention.unnamedPlace, district: "Polonya", at: 52.00, 19.00, zone: "Europe/Warsaw"),
            place("Kartuzy", "Pomorskie", at: 54.33, 18.20, zone: "Europe/Warsaw"),
        ]
        XCTAssertEqual(PlacesAbroad.additions(from: results, for: "Kart").map(\.name), ["Kartuzy"])
    }

    func testACityOfTheListBelowIsLeftOut() {
        let london = place("London", "England", at: 51.50, -0.12, zone: "Europe/London")
        let ontario = place("London", "Ontario", at: 42.98, -81.25, zone: "America/Toronto")
        XCTAssertEqual(PlacesAbroad.additions(from: [london, ontario], for: "London").map(\.province), ["Ontario"])
        // The list does not show Londra for another text, so nothing is there twice.
        XCTAssertEqual(PlacesAbroad.additions(from: [london], for: "Westminster"), [london])
    }

    func testTheSameNameIsShownOncePerRegion() {
        let results = [
            place("Springfield", "IL", district: "Sangamon County", at: 39.80, -89.64, zone: "America/Chicago"),
            place("Springfield", "MO", district: "Greene County", at: 37.21, -93.29, zone: "America/Chicago"),
            place("Springfield", "IL", at: 39.78, -89.65, zone: "America/Chicago"),
        ]
        let found = PlacesAbroad.additions(from: results, for: "Springfield")
        XCTAssertEqual(found.map(\.province), ["IL", "MO"])
        XCTAssertEqual(Set(found).count, 2, "two rows of their own")
    }

    func testTheOfflineListsKnowProvincesCitiesAndCountries() {
        for text in ["Ank", "34", "Londra", "Almanya"] { XCTAssertTrue(PlacesAbroad.isListed(text), text) }
        XCTAssertFalse(PlacesAbroad.isListed("Augsburg"))
    }
}
