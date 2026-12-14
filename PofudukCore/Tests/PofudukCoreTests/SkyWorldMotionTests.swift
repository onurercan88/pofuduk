import XCTest
@testable import PofudukCore

/// Pofuduk's flights between the square and the islands, and the little weather over each island.
final class SkyWorldMotionTests: XCTestCase {
    /// A tall iPhone screen.
    private let aspect: Float = 390.0 / 844.0

    func testOnEveryIslandHeIsInViewAboveTheIslandCard() throws {
        for island in SkyIsland.allCases {
            let stand = SkyFlight.stand(on: island)
            let seen = try XCTUnwrap(SkyCameraPlan.shot(focusing: island).project(stand.position, aspect: aspect), "\(island)")
            XCTAssertLessThan(abs(seen.x), 0.75, "\(island) is not cut off at the side")
            XCTAssertGreaterThan(seen.y, 0.1, "\(island): the card covers the lower half")
            XCTAssertLessThan(seen.y, 0.65, "\(island): the top bar covers the top")
        }
    }

    func testOnEveryIslandHisShadowLiesOnTheDomedTop() {
        XCTAssertEqual(SkyFlight.square.up, SkyVec3(0, 1, 0))
        for island in SkyIsland.allCases {
            let placement = SkyWorldLayout.placement(of: island)
            let stand = SkyFlight.stand(on: island)
            let feet = stand.position - SkyVec3(0, SkyFlight.shadowDrop * stand.scale, 0) - placement.position
            // On the squashed ball x²+z²+(y/dome)² = r², a hair above it so the flat shadow shows.
            let y = (feet.y - 0.01) / SkyWorldLayout.islandDome
            XCTAssertEqual((feet.x * feet.x + y * y + feet.z * feet.z).squareRoot(), placement.radius, accuracy: 0.001, "\(island)")
            XCTAssertEqual(stand.up.distance(to: SkyVec3(0, 0, 0)), 1, accuracy: 0.001, "\(island)")
            XCTAssertGreaterThan(stand.up.z, 0, "\(island): the front of the dome leans towards the camera")
            XCTAssertGreaterThan(stand.up.y, 0.9, "\(island): a gentle slope")
        }
    }

    func testAFlightStartsAndEndsWhereItShouldAndRisesInBetween() {
        let from = SkyFlight.stand(on: nil)
        let to = SkyFlight.stand(on: .storm)
        XCTAssertEqual(SkyFlight.point(from: from, to: to, t: 0), from)
        let end = SkyFlight.point(from: from, to: to, t: 1)
        XCTAssertEqual(end.position.distance(to: to.position), 0, accuracy: 0.001)
        XCTAssertEqual(end.scale, to.scale, accuracy: 0.001)
        let middle = SkyFlight.point(from: from, to: to, t: 0.5)
        XCTAssertGreaterThan(middle.position.y, (from.position.y + to.position.y) / 2 + 0.3, "an arc, not a straight line")
        XCTAssertEqual(SkyFlight.duration(reduceMotion: true), 0)
        XCTAssertEqual(SkyFlight.stand(on: nil), SkyFlight.square)
    }

    func testTheWeatherStaysOverItsIslandAndNeedsNoMemory() {
        for island in SkyIsland.allCases {
            let kind = SkyIslandWeather.kind(for: island)
            let radius = SkyWorldLayout.placement(of: island).radius
            for index in 0..<SkyIslandWeather.count(for: kind) {
                for step in 0..<120 {
                    let p = SkyIslandWeather.particle(kind, index: index, time: Double(step) * 0.17, radius: radius)
                    XCTAssertLessThanOrEqual((p.offset.x * p.offset.x + p.offset.z * p.offset.z).squareRoot(), radius * 1.1)
                    XCTAssertTrue((radius * 0.2...radius * 0.24 + 1.5).contains(p.offset.y), "\(kind) \(p.offset.y)")
                    XCTAssertTrue((0...1).contains(p.size))
                }
                XCTAssertEqual(SkyIslandWeather.particle(kind, index: index, time: 4.2, radius: radius),
                               SkyIslandWeather.particle(kind, index: index, time: 4.2, radius: radius))
            }
        }
    }

    func testRainAndSnowFallBehindTheNameSigns() {
        // The signs stand at z = 0 and the drops cross their height.
        for (kind, reach) in [(SkyIslandWeather.Kind.rain, Float(0.011)), (.snow, 0.042)] {
            for index in 0..<SkyIslandWeather.count(for: kind) {
                for step in 0..<40 {
                    let p = SkyIslandWeather.particle(kind, index: index, time: Double(step) * 0.17, radius: 1.2)
                    XCTAssertLessThan(p.offset.z + reach, 0, "\(kind) \(index)")
                }
            }
        }
    }

    func testRainFalls() {
        // A drop goes down until it starts again at the top.
        var falls = 0
        for step in 0..<20 {
            let a = SkyIslandWeather.particle(.rain, index: 3, time: Double(step) * 0.05, radius: 1.2)
            let b = SkyIslandWeather.particle(.rain, index: 3, time: Double(step) * 0.05 + 0.05, radius: 1.2)
            if b.offset.y < a.offset.y { falls += 1 }
        }
        XCTAssertGreaterThanOrEqual(falls, 18)
    }

    func testTheBoltsOnlyBlinkShortly() {
        let samples = (0..<3600).map { SkyIslandWeather.boltsShow(at: Double($0) * 0.001) }
        XCTAssertEqual(Double(samples.filter { !$0 }.count) / 3600, 0.3 / 3.6, accuracy: 0.01)
        XCTAssertTrue(SkyIslandWeather.boltsShow(at: 0))
    }
}
