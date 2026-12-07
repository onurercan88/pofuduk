import XCTest
@testable import PofudukCore

final class TripDestinationTests: XCTestCase {
    private let istanbul = TurkishProvinces.all.first { $0.plate == 34 }!
    private let mersin = TurkishProvinces.all.first { $0.plate == 33 }!

    private func place(_ district: String?, _ province: String?) -> Place {
        Place(name: province ?? "?", district: district, province: province,
              coordinate: Coordinate(latitude: 36.8, longitude: 34.6), timeZoneIdentifier: "Europe/Istanbul",
              source: .manual)
    }

    func testTitleNamesTheDistrictWithItsProvince() {
        XCTAssertEqual(TripDestination(province: mersin).title, "Mersin")
        XCTAssertEqual(TripDestination(province: "Mersin", district: "Yenişehir",
                                       coordinate: mersin.coordinate).title, "Yenişehir, Mersin")
    }

    func testOnlyIstanbulHasDistrictsWithoutASearch() {
        let districts = TripDestination.builtInDistricts(of: istanbul)
        XCTAssertEqual(districts.count, 38, "39 districts, the islands have no road")
        XCTAssertFalse(districts.contains { $0.district == "Adalar" })
        XCTAssertEqual(districts.first?.title, "Arnavutköy, İstanbul")
        XCTAssertTrue(TripDestination.builtInDistricts(of: mersin).isEmpty)
    }

    func testSearchResultsKeepOneEntryPerDistrictOfTheProvince() {
        let found = TripDestination.districts(from: [
            place("Mersin", "Mersin"), place("Yenişehir", "Mersin"), place("Yenisehir", "mersin"),
            place("Yenişehir", "Bursa"), place(nil, "Mersin"), place("Tarsus", "Mersin")
        ], in: mersin)
        XCTAssertEqual(found.map(\.district), ["Yenişehir", "Tarsus"])
        XCTAssertEqual(found.first?.province, "Mersin")
    }

    func testIsAskedLikeAFarDrive() {
        let drive = TripDestination(province: mersin).destination(from: istanbul.coordinate)
        XCTAssertEqual(drive.name, "Mersin")
        XCTAssertTrue(drive.isFar, "far drives are also asked without toll roads")
        XCTAssertEqual(drive.straightLineKm, 700, accuracy: 100)
    }

    func testOnlyTheNamesAreKept() throws {
        let destination = TripDestination(province: "Mersin", district: "Tarsus", coordinate: mersin.coordinate)
        let data = try JSONEncoder().encode(destination.saved)
        let stored = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(stored.keys.sorted(), ["district", "province"])
        // Test builds 45 and 46 stored the coordinate too; their value still reads.
        let old = Data(#"{"province":"Mersin","district":"Tarsus","coordinate":{"latitude":36.9,"longitude":34.9}}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(TripDestination.Saved.self, from: old), destination.saved)
    }

    func testASavedPlaceComesBackFromOwnCoordinatesOrANewSearch() {
        XCTAssertEqual(TripDestination.restore(.init(province: "Mersin", district: nil)),
                       TripDestination(province: mersin))
        XCTAssertEqual(TripDestination.restore(.init(province: "İstanbul", district: "Kadıköy"))?.title,
                       "Kadıköy, İstanbul")
        let saved = TripDestination.Saved(province: "Mersin", district: "Tarsus")
        XCTAssertNil(TripDestination.restore(saved), "its coordinate came from Apple and was not kept")
        let results = [place("Yenişehir", "Mersin"), place("Tarsus", "Mersin")]
        XCTAssertEqual(TripDestination.restore(saved, from: results)?.district, "Tarsus")
        XCTAssertNil(TripDestination.restore(saved, from: [place("Yenişehir", "Mersin")]))
    }

    /// 25 minutes more on a five-hour drive is not the jam that 21 minutes more on a one-hour drive is.
    func testALongDelayThatIsASmallShareOfALongDriveIsOnlyModerate() {
        let trip = TrafficReading(nowSeconds: 5 * 3600 + 25 * 60, baselineSeconds: 5 * 3600, distanceKm: 450)
        XCTAssertEqual(trip.level, .moderate)
        let across = TrafficReading(nowSeconds: 77 * 60, baselineSeconds: 56 * 60, distanceKm: 66)
        XCTAssertEqual(across.level, .heavy)
    }
}
