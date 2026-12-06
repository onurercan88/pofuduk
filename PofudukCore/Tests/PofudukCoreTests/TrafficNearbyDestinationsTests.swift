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
        XCTAssertFalse(result.contains { $0.name == "Küçükçekmece" })   // the user's own district
        XCTAssertFalse(result.contains { $0.name == "İstanbul" })       // its districts are listed instead
        XCTAssertTrue(far.allSatisfy { $0.straightLineKm >= 25 && $0.straightLineKm <= 110 })
        XCTAssertEqual(Set(result.map(\.name)).count, result.count)
    }

    func testOutsideIstanbulStillGivesProvinces() {
        let ankara = Coordinate(latitude: 39.93, longitude: 32.86)
        let result = NearbyDestinations.pick(from: ankara)
        XCTAssertFalse(result.isEmpty)
        XCTAssertFalse(result.contains { $0.name == "Ankara" })
    }
}
