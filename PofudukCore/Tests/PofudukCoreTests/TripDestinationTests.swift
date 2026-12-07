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

    func testIsAskedLikeAFarDriveAndSurvivesSaving() throws {
        let destination = TripDestination(province: mersin)
        let drive = destination.destination(from: istanbul.coordinate)
        XCTAssertEqual(drive.name, "Mersin")
        XCTAssertTrue(drive.isFar, "far drives are also asked without toll roads")
        XCTAssertEqual(drive.straightLineKm, 700, accuracy: 100)
        let saved = try JSONEncoder().encode(destination)
        XCTAssertEqual(try JSONDecoder().decode(TripDestination.self, from: saved), destination)
    }

    /// 25 minutes more on a five-hour drive is not the jam that 21 minutes more on a one-hour drive is.
    func testALongDelayThatIsASmallShareOfALongDriveIsOnlyModerate() {
        let trip = TrafficReading(nowSeconds: 5 * 3600 + 25 * 60, baselineSeconds: 5 * 3600, distanceKm: 450)
        XCTAssertEqual(trip.level, .moderate)
        let across = TrafficReading(nowSeconds: 77 * 60, baselineSeconds: 56 * 60, distanceKm: 66)
        XCTAssertEqual(across.level, .heavy)
    }
}
