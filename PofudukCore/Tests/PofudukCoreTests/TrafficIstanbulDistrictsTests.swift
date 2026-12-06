import XCTest
@testable import PofudukCore

final class TrafficIstanbulDistrictsTests: XCTestCase {
    func testAllThirtyNineDistrictsAreListedOnce() {
        let names = IstanbulDistricts.all.map(\.name)
        XCTAssertEqual(names.count, 39)
        XCTAssertEqual(Set(names).count, 39)
        for name in ["Küçükçekmece", "Beylikdüzü", "Bakırköy", "Silivri", "Beykoz"] {
            XCTAssertTrue(names.contains(name), name)
        }
    }

    func testEveryCentreLiesInsideIstanbul() {
        for district in IstanbulDistricts.all {
            XCTAssertTrue((40.7...41.3).contains(district.coordinate.latitude), district.name)
            XCTAssertTrue((28.1...29.8).contains(district.coordinate.longitude), district.name)
        }
    }

    func testNeighboursAreCloseToEachOther() {
        func km(_ a: String, _ b: String) -> Double {
            let all = IstanbulDistricts.all
            return NearbyDestinations.distanceKm(all.first { $0.name == a }!.coordinate, all.first { $0.name == b }!.coordinate)
        }
        XCTAssertLessThan(km("Küçükçekmece", "Bakırköy"), 12)
        XCTAssertLessThan(km("Küçükçekmece", "Beylikdüzü"), 20)
        XCTAssertGreaterThan(km("Küçükçekmece", "Silivri"), 40)
    }
}
