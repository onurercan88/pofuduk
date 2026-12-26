import XCTest
@testable import PofudukCore

/// The dashed circle and the sentences under the map. The Android app's `RainMapSurroundingsTest` expects the same words.
final class RainMapSurroundingsTests: XCTestCase {
    private let istanbul = TimeZone(identifier: "Europe/Istanbul")!
    private let levels: [Double] = [0.2, 1, 2.5, 5, 10, 20]
    /// 2026-12-26 09:00 UTC, a Saturday: 12.00 in İstanbul.
    private let noon = Date(timeIntervalSince1970: 1_798_275_600)
    private let ankara = Place(name: "Ankara", coordinate: Coordinate(latitude: 40, longitude: 33),
                               timeZoneIdentifier: "Europe/Istanbul", source: .manual)

    /// A rectangle around a point so many kilometres east and north of the place.
    private func box(east: Double, north: Double, width: Double, height: Double) -> [Coordinate] {
        [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { (corner: (Double, Double)) in
            Coordinate(latitude: 40 + (north + corner.1 * height / 2) / 111.2,
                       longitude: 33 + (east + corner.0 * width / 2) / (111.2 * cos(40 * Double.pi / 180)))
        }
    }

    private func period(_ index: Int, _ areas: [RainMapArea] = []) -> RainMapFrame {
        RainMapFrame(start: noon.addingTimeInterval(Double(index) * 6 * 3600), hours: 6, areas: areas)
    }

    private func text(_ periods: [RainMapFrame], place: Place? = nil, now: Double = 0.5) -> String {
        RainMapSurroundings.text(periods: periods, levels: levels, bounds: RainMap.coverage, place: place ?? ankara,
                                 now: noon.addingTimeInterval(now * 3600), timeZone: istanbul)
    }

    func testWidestAndHeaviestPeriodsAreTold() {
        let half = box(east: -200, north: 0, width: 400, height: 400)  // everything west of the place
        let core = box(east: -100, north: 0, width: 30, height: 30)
        let light = box(east: 0, north: 0, width: 25, height: 25)
        let periods = [period(0, [RainMapArea(kind: .rain, level: 0, shapes: [[light]])]),
                       period(1, [RainMapArea(kind: .rain, level: 0, shapes: [[half]]),
                                  RainMapArea(kind: .rain, level: 1, shapes: [[core]])]),
                       period(2, [RainMapArea(kind: .snow, level: 0, shapes: [[core]]),
                                  RainMapArea(kind: .snow, level: 4, shapes: [[core]])]),
                       period(3)]
        XCTAssertEqual(text(periods), "Yağış en geniş alana bugün 18.00–00.00 arasında yayılıyor: çemberin içindeki (150 km) "
                       + "alanın %48 kadarı yağış alabilir. En yoğun yağış yarın 00.00–06.00 arasında Ankara'dan yaklaşık "
                       + "90 km batıda: 10–20 mm kar (su karşılığı).")
    }

    func testRainOverThePlaceItself() {
        let here = box(east: 0, north: 0, width: 25, height: 25)
        XCTAssertEqual(text([period(0, [RainMapArea(kind: .sleet, level: 5, shapes: [[here]])]), period(1)]),
                       "Yağış en geniş alana bugün 12.00–18.00 arasında yayılıyor: çemberin içindeki (150 km) alanın %1 kadarı "
                       + "yağış alabilir. En yoğun yağış bugün 12.00–18.00 arasında Ankara çevresinde: 20 mm ve üstü karla karışık yağmur.")
    }

    func testNothingInsideTheCircle() {
        let far = RainMapArea(kind: .rain, level: 3, shapes: [[box(east: 260, north: 0, width: 200, height: 200)]])
        XCTAssertEqual(text((0..<4).map { period($0, [far]) }),
                       "Önümüzdeki 24 saatte çemberin içinde (150 km) yağış beklenmiyor.")
        XCTAssertEqual(text((0..<4).map { period($0) }, now: 5.2),
                       "Önümüzdeki 19 saatte çemberin içinde (150 km) yağış beklenmiyor.")
        XCTAssertEqual(text([]), "")
    }

    func testAPartOfTheCircleWithoutDataIsSaid() {
        let missing = " Çemberin bir bölümü harita verisinin dışında kalıyor."
        var place = ankara
        place.name = "Lefkoşa"
        place.coordinate = Coordinate(latitude: 35.19, longitude: 33.38)  // the data end at 35° north
        XCTAssertEqual(text([period(0)], place: place), "Önümüzdeki 6 saatte çemberin içinde (150 km) yağış beklenmiyor." + missing)
        let everywhere = RainMapArea(kind: .rain, level: 2, shapes: [[box(east: 0, north: 0, width: 2000, height: 2000)]])
        let wet = text([period(0, [everywhere])], place: place)
        XCTAssertTrue(wet.contains("%100 kadarı"), wet)
        XCTAssertTrue(wet.hasSuffix("Lefkoşa çevresinde: 2,5–5 mm yağmur." + missing), wet)
        XCTAssertFalse(text([period(0, [everywhere])]).contains("dışında"))
        XCTAssertEqual(RainMapSurroundings.pointsInCircle, 709)
    }

    func testAPlaceWithoutANameIsWrittenAsPlainWords() {
        let west = period(0, [RainMapArea(kind: .rain, level: 0, shapes: [[box(east: -100, north: 0, width: 30, height: 30)]])])
        let here = period(0, [RainMapArea(kind: .rain, level: 0, shapes: [[box(east: 0, north: 0, width: 25, height: 25)]])])
        var place = ankara
        place.name = PlaceMention.unnamedHere
        XCTAssertTrue(text([west], place: place).contains("arasında bulunduğun konumdan yaklaşık 90 km batıda:"))
        XCTAssertTrue(text([here], place: place).contains("arasında bulunduğun konum çevresinde:"))
        place.name = PlaceMention.unnamedPlace
        XCTAssertTrue(text([west], place: place).contains("arasında seçilen konumdan yaklaşık 90 km batıda:"))
    }

    func testAHoleIsDry() {
        let ring = RainMapArea(kind: .rain, level: 0, shapes: [[box(east: 0, north: 0, width: 105, height: 105),
                                                               box(east: 0, north: 0, width: 45, height: 45)]])
        let peak = RainMapSurroundings.peak(in: period(0, [ring]),
                                            at: RainMapSurroundings.samples(around: ankara.coordinate, inside: RainMap.coverage))
        XCTAssertEqual(peak.wet, 11 * 11 - 5 * 5)
        XCTAssertEqual([peak.level, peak.distanceKm], [0, 30])
    }

    func testAtTheEdgeOfTheMapOnlyItsInsideCounts() {
        let hakkari = Coordinate(latitude: 37.6, longitude: 44.6)
        let rows = RainMapSurroundings.samples(around: hakkari, inside: RainMap.coverage)
        let all = RainMapSurroundings.samples(around: ankara.coordinate, inside: RainMap.coverage)
        let points = rows.flatMap(\.points)
        XCTAssertEqual(all.reduce(0) { $0 + $1.points.count }, 709)  // the 10 km points of a circle of 150 km
        XCTAssertLessThan(points.count, 709)
        XCTAssertGreaterThan(points.count, 709 / 2)
        XCTAssertTrue(points.allSatisfy { $0.longitude <= 45.5 })
    }

    func testDirections() {
        let expected = [(0, 50, "kuzeyde"), (50, 50, "kuzeydoğuda"), (50, 0, "doğuda"), (50, -50, "güneydoğuda"), (0, -50, "güneyde"),
                        (-50, -50, "güneybatıda"), (-50, 0, "batıda"), (-50, 50, "kuzeybatıda"), (-10, 50, "kuzeyde"), (50, 10, "doğuda")]
        for (east, north, name) in expected {
            XCTAssertEqual(RainMapSurroundings.direction(east: east, north: north), name)
        }
    }

    func testTheCircleIsRoundOnTheGround() throws {
        let circle = RainMapSurroundings.circle(around: ankara.coordinate)
        XCTAssertEqual(circle.first, circle.last)
        for point in circle {
            let north = (point.latitude - 40) * 111.2, east = (point.longitude - 33) * 111.2 * cos(40 * Double.pi / 180)
            XCTAssertEqual(hypot(north, east), 150, accuracy: 0.01)
        }
    }
}
