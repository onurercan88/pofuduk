import XCTest
@testable import PofudukCore

final class TrafficNearbyDestinationsTests: XCTestCase {
    private let origin = Coordinate(latitude: 40, longitude: 29)

    private func point(_ name: String, east: Double = 0, north: Double = 0) -> DestinationPoint {
        DestinationPoint(name: name, coordinate: Coordinate(latitude: 40 + north, longitude: 29 + east))
    }

    func testDistanceAndBearing() {
        // One degree of latitude is about 111.2 km.
        XCTAssertEqual(NearbyDestinations.distanceKm(origin, Coordinate(latitude: 41, longitude: 29)), 111.19, accuracy: 0.1)
        XCTAssertEqual(NearbyDestinations.distanceKm(origin, origin), 0, accuracy: 1e-9)
        XCTAssertEqual(NearbyDestinations.bearingDegrees(from: origin, to: Coordinate(latitude: 41, longitude: 29)), 0, accuracy: 0.01)
        XCTAssertEqual(NearbyDestinations.bearingDegrees(from: origin, to: Coordinate(latitude: 40, longitude: 30)), 90, accuracy: 0.5)
        XCTAssertEqual(NearbyDestinations.bearingDegrees(from: origin, to: Coordinate(latitude: 40, longitude: 28)), 270, accuracy: 0.5)
        XCTAssertEqual(NearbyDestinations.bearingDegrees(from: origin, to: Coordinate(latitude: 39, longitude: 29)), 180, accuracy: 0.01)
    }

    func testNearRingIsTheNearestAndLeavesOutTheOwnArea() {
        let candidates = [point("Own", north: 0.01),       // ~1 km: the place the user is in
                          point("A", north: 0.1), point("B", north: 0.2), point("C", north: 0.3), point("D", north: 0.4)]
        let result = NearbyDestinations.pick(from: origin, candidates: candidates, nearCount: 2, farCount: 0)
        XCTAssertEqual(result.map(\.name), ["A", "B"])
        XCTAssertTrue(result.allSatisfy { !$0.isFar })
    }

    func testFarRingStartsBeyondTheNearRing() {
        // Near: 11 km and 22 km. The far ring starts at 1.5 x 22 = 33 km, so the one at 28 km is in neither.
        let candidates = [point("A", north: 0.1), point("B", north: 0.2), point("Between", north: 0.25), point("Far", north: 0.4)]
        let result = NearbyDestinations.pick(from: origin, candidates: candidates, nearCount: 2, farCount: 2)
        XCTAssertEqual(result.map(\.name), ["A", "B", "Far"])
        XCTAssertEqual(result.map(\.isFar), [false, false, true])
    }

    func testFarRingPrefersDifferentDirections() {
        // All between 42 and 56 km: two to the east, one west, one north. The nearest comes first, then the
        // one in the opposite direction, never the second one in the same direction.
        let candidates = [point("E1", east: 0.5), point("E2", east: 0.55), point("W", east: -0.6), point("N", north: 0.5)]
        let result = NearbyDestinations.pick(from: origin, candidates: candidates, nearCount: 0, farCount: 2)
        XCTAssertEqual(result.map(\.name), ["E1", "W"])
        let three = NearbyDestinations.pick(from: origin, candidates: candidates, nearCount: 0, farCount: 3)
        XCTAssertEqual(three.map(\.name), ["E1", "W", "N"])
    }

    func testFarRingHasAMaximumDistance() {
        let candidates = [point("Near", north: 0.5), point("TooFar", north: 2.0)]
        let result = NearbyDestinations.pick(from: origin, candidates: candidates, nearCount: 0, farCount: 2, farMaximumKm: 110)
        XCTAssertEqual(result.map(\.name), ["Near"])
    }

    func testNoCandidatesGiveNothing() {
        XCTAssertTrue(NearbyDestinations.pick(from: origin, candidates: []).isEmpty)
        XCTAssertTrue(NearbyDestinations.pick(from: origin, candidates: [point("Own")]).isEmpty)
    }

    func testAroundKucukcekmece() {
        let result = NearbyDestinations.pick(from: Coordinate(latitude: 41.010, longitude: 28.770))
        let near = result.filter { !$0.isFar }, far = result.filter(\.isFar)
        XCTAssertEqual(near.count, 3)
        XCTAssertEqual(far.count, 3)
        XCTAssertEqual(near.first?.name, "Avcılar")
        XCTAssertEqual(near.map(\.straightLineKm), near.map(\.straightLineKm).sorted())
        XCTAssertFalse(result.contains { $0.name == "Küçükçekmece" })   // 1 km away: taken as the user's own area
        XCTAssertFalse(result.contains { $0.name == "İstanbul" })       // its districts are listed instead
        XCTAssertTrue(far.allSatisfy { $0.straightLineKm >= 25 && $0.straightLineKm <= 75 })
        XCTAssertEqual(Set(result.map(\.name)).count, result.count)
    }

    func testFarRingHoldsDistrictsNotProvinces() {
        // The GPS point of the 2026-12-06 phone test: Tekirdağ (107 km) and Bursa (97 km) came up as "far".
        let result = NearbyDestinations.pick(from: Coordinate(latitude: 41.037, longitude: 28.781),
                                             excluding: ["Küçükçekmece", "İstanbul"])
        let districts = Set(IstanbulDistricts.all.map(\.name))
        XCTAssertEqual(result.filter(\.isFar).count, 3)
        XCTAssertTrue(result.allSatisfy { districts.contains($0.name) }, "\(result.map(\.name))")
        XCTAssertTrue(result.filter(\.isFar).allSatisfy { $0.straightLineKm <= 75 })
    }

    func testPlacesWithoutARoadAreNeverPicked() {
        let candidates = [DestinationPoint(name: "Island", coordinate: Coordinate(latitude: 40.3, longitude: 29), isReachableByRoad: false),
                          point("Mainland", north: 0.5)]
        let result = NearbyDestinations.pick(from: origin, candidates: candidates, nearCount: 1, farCount: 1)
        XCTAssertEqual(result.map(\.name), ["Mainland"])
        // The Princes' Islands (32 km from the GPS point of the phone test) came up as a "far" place.
        let around = NearbyDestinations.pick(from: Coordinate(latitude: 41.037, longitude: 28.781), excluding: ["Küçükçekmece"])
        XCTAssertFalse(around.contains { $0.name == "Adalar" })
        XCTAssertEqual(IstanbulDistricts.all.filter { !$0.isReachableByRoad }.map(\.name), ["Adalar"])
    }

    func testProvinceCentresOnlyFillWhatTheDistrictsLeaveOpen() {
        // The province is nearer (40 km east) than the district (70 km north), yet the district comes first.
        let candidates = [DestinationPoint(name: "P", coordinate: Coordinate(latitude: 40, longitude: 29.47), isProvinceCentre: true),
                          point("D", north: 0.63)]
        let one = NearbyDestinations.pick(from: origin, candidates: candidates, nearCount: 0, farCount: 1)
        XCTAssertEqual(one.map(\.name), ["D"])
        let two = NearbyDestinations.pick(from: origin, candidates: candidates, nearCount: 0, farCount: 2)
        XCTAssertEqual(two.map(\.name), ["D", "P"])
    }

    func testOwnDistrictIsLeftOutByNameEvenWhenItsCentreIsFarFromTheGPSPoint() {
        let point = Coordinate(latitude: 41.037, longitude: 28.781)   // 3.9 km from the hand-rounded centre
        XCTAssertTrue(NearbyDestinations.pick(from: point).contains { $0.name == "Küçükçekmece" })
        XCTAssertFalse(NearbyDestinations.pick(from: point, excluding: ["Küçükçekmece"]).contains { $0.name == "Küçükçekmece" })
    }

    func testExcludedNamesIgnoreCaseAndTurkishLetters() {
        let candidates = [point("Küçükçekmece", north: 0.1), point("B", north: 0.2)]
        for spelling in ["KÜÇÜKÇEKMECE", "kucukcekmece", "Küçükçekmece"] {
            let result = NearbyDestinations.pick(from: origin, candidates: candidates, excluding: [spelling], farCount: 0)
            XCTAssertEqual(result.map(\.name), ["B"], spelling)
        }
    }

    func testFarRingStopsAt75KmByDefault() {
        let candidates = [point("At60", north: 0.54), point("At90", north: 0.81)]   // ~60 km and ~90 km
        let result = NearbyDestinations.pick(from: origin, candidates: candidates, nearCount: 0, farCount: 2)
        XCTAssertEqual(result.map(\.name), ["At60"])
    }

    func testOutsideIstanbulStillGivesProvinces() {
        let ankara = Coordinate(latitude: 39.93, longitude: 32.86)
        let result = NearbyDestinations.pick(from: ankara)
        XCTAssertFalse(result.isEmpty)
        XCTAssertFalse(result.contains { $0.name == "Ankara" })
    }

    func testAMaximumDistanceAlsoLimitsTheNearRing() {
        // Ankara has no district list: only Kırıkkale (about 57 km) lies within 75 km, the other provinces are
        // a few hours away.
        let ankara = Coordinate(latitude: 39.93, longitude: 32.86)
        XCTAssertEqual(NearbyDestinations.pick(from: ankara, maximumKm: 75).map(\.name), ["Kırıkkale"])
        XCTAssertTrue(NearbyDestinations.pick(from: ankara, maximumKm: 40).isEmpty)
        // İstanbul keeps its districts.
        let kucukcekmece = Coordinate(latitude: 41.037, longitude: 28.781)
        let result = NearbyDestinations.pick(from: kucukcekmece, excluding: ["Küçükçekmece", "İstanbul"], maximumKm: 75)
        XCTAssertEqual(result.count, 6)
        XCTAssertTrue(result.allSatisfy { $0.straightLineKm <= 75 })
    }
}
