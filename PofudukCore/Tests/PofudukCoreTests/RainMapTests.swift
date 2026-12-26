import XCTest
@testable import PofudukCore

final class RainMapTests: XCTestCase {
    private let istanbul = TimeZone(identifier: "Europe/Istanbul")!
    private let base = URL(string: "https://data.example.test/rain-map/")!

    /// 2026-12-10 20:00 UTC = 23.00 in İstanbul.
    private let eight = Date(timeIntervalSince1970: 1_796_932_800)

    private func at(_ hours: Double) -> Date { eight.addingTimeInterval(hours * 3600) }
    private func stamp(_ hours: Double) -> String { ISO8601DateFormatter().string(from: at(hours)) }

    /// The format rain_areas.py writes: whole thousandths of a degree, the first point and then the steps.
    private func json(frames: String? = nil, schema: Int = 2, levels: String = "[0.2,1,2.5]", extra: String = "",
                      bounds: String = #"{"west":25,"south":35,"east":45.5,"north":43}"#, published: Double = -1) -> Data {
        let list = frames ?? "[\(frame(0, hours: 1))]"
        return Data("""
        {"schema":\(schema),"run":"\(stamp(-5))","publishedAt":"\(stamp(published))","bounds":\(bounds),
         "attribution":"DWD","levels":\(levels),"frames":\(list)\(extra)}
        """.utf8)
    }

    private static let square = "[[30000,38000,1000,0,0,1000,-1000,0]]"

    private func frame(_ start: Double, hours: Int, areas: String? = nil) -> String {
        let shapes = areas ?? #"[{"kind":"sleet","level":1,"shapes":[\#(Self.square)]}]"#
        return #"{"start":"\#(stamp(start))","hours":\#(hours),"areas":\#(shapes)}"#
    }

    private func frames(_ starts: StrideTo<Double>, hours: Int) -> String {
        "[" + starts.map { frame($0, hours: hours) }.joined(separator: ",") + "]"
    }

    // MARK: Reading

    func testTheJobsJSONIsRead() throws {
        let ring = "[30000,38000,1000,0,0,1000,-1000,0]", hole = "[30200,38200,0,300,300,0]"
        let data = json(frames: "[\(frame(-2, hours: 6, areas: #"[{"kind":"snow","level":2,"shapes":[[\#(ring),\#(hole)]]}]"#))]",
                        extra: #","totalLevels":[0.2,5],"totals":[\#(frame(-2, hours: 24))]"#)
        let sheet = try RainMap.sheet(from: data)
        XCTAssertEqual(sheet.run, at(-5))
        XCTAssertEqual(sheet.publishedAt, at(-1))
        XCTAssertEqual(sheet.bounds, RainMap.coverage)
        XCTAssertEqual(sheet.levels, [0.2, 1, 2.5])
        XCTAssertEqual(sheet.totalLevels, [0.2, 5])
        XCTAssertEqual(sheet.totals.first?.hours, 24)
        let read = try XCTUnwrap(sheet.frames.first)
        XCTAssertEqual([read.start, read.end], [at(-2), at(4)])
        func points(_ list: [(Double, Double)]) -> [Coordinate] { list.map { Coordinate(latitude: $0.1, longitude: $0.0) } }
        XCTAssertEqual(read.areas, [RainMapArea(kind: .snow, level: 2, shapes: [[
            points([(30, 38), (31, 38), (31, 39), (30, 39)]), points([(30.2, 38.2), (30.2, 38.5), (30.5, 38.5)]),
        ]])])
    }

    func testBrokenFilesAreRefused() {
        func areas(_ text: String) -> Data { json(frames: "[\(frame(0, hours: 1, areas: text))]") }
        func ring(_ numbers: String) -> Data { areas(#"[{"kind":"rain","level":0,"shapes":[[\#(numbers)]]}]"#) }
        let broken: [(String, Data)] = [
            ("a page instead of data", Data("<html>".utf8)),
            ("another schema", json(schema: 1)),
            ("bounds the wrong way round", json(bounds: #"{"west":45,"south":35,"east":25,"north":43}"#)),
            ("no frames", json(frames: "[]")),
            ("frames out of order", json(frames: "[\(frame(1, hours: 1)),\(frame(0, hours: 1))]")),
            ("levels out of order", json(levels: "[1,0.2,2.5]")),
            ("too many levels for the colours", json(levels: "[1,2,3,4,5,6,7]")),
            ("no levels", json(levels: "[]")),
            ("an endless frame", json(frames: "[\(frame(0, hours: 25))]")),
            ("a level without a colour", areas(#"[{"kind":"rain","level":3,"shapes":[\#(Self.square)]}]"#)),
            ("an unknown kind", areas(#"[{"kind":"hail","level":0,"shapes":[\#(Self.square)]}]"#)),
            ("a shape without an outline", areas(#"[{"kind":"rain","level":0,"shapes":[[]]}]"#)),
            ("two points", ring("[30000,38000,1000,0]")),
            ("half a point", ring("[30000,38000,1000,0,0,1000,-1000]")),
            ("outside the map", ring("[30000,38000,20000,0,0,1000]")),
            ("a step that would overflow", ring("[30000,38000,9223372036854775807,0,0,1000]")),
            ("the lowest number, which has no opposite", ring("[30000,38000,-9223372036854775808,0,0,1000]")),
        ]
        for (name, data) in broken {
            XCTAssertThrowsError(try RainMap.sheet(from: data), name) { XCTAssertEqual($0 as? RainMapError, .invalidData, name) }
        }
        XCTAssertNoThrow(try RainMap.sheet(from: json()))
    }

    func testTheCoastIsRead() {
        let lines = RainMapLines.coast(from: Data(#"{"lines":[[26000,40000,500,0,0,-250],[1],[27000,41000,10,10]]}"#.utf8))
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines.first, [Coordinate(latitude: 40, longitude: 26), Coordinate(latitude: 40, longitude: 26.5),
                                     Coordinate(latitude: 39.75, longitude: 26.5)])
        XCTAssertEqual(RainMapLines.coast(from: Data("x".utf8)), [])
    }

    // MARK: What is shown

    private func content(now: Date, hours: StrideTo<Double> = stride(from: 0, to: 30, by: 1),
                         periods: StrideTo<Double> = stride(from: -2, to: 28, by: 6), totals: String = "[]") throws -> RainMapContent? {
        let extra = #","totalLevels":[0.2,5],"totals":\#(totals)"#
        return RainMapContent(hours: try RainMap.sheet(from: json(frames: frames(hours, hours: 1), published: -2)),
                              periods: try RainMap.sheet(from: json(frames: frames(periods, hours: 6), levels: "[0.5,4]", extra: extra)),
                              now: now)
    }

    func testPastFramesAreDroppedAndTheRunningOnesComeFirst() throws {
        let shown = try XCTUnwrap(try content(now: at(4.5), totals: "[\(frame(-2, hours: 24)),\(frame(4, hours: 24))]"))
        XCTAssertEqual(shown.hours.map(\.start), (4..<28).map { at(Double($0)) })
        XCTAssertEqual(shown.periods.map(\.start), [4, 10, 16, 22].map { at($0) })
        XCTAssertEqual(shown.total?.start, at(4))
        XCTAssertEqual([shown.hourLevels, shown.periodLevels, shown.totalLevels], [[0.2, 1, 2.5], [0.5, 4], [0.2, 5]])
        XCTAssertEqual(shown.publishedAt, at(-2))  // the older of the two
    }

    func testATotalThatBeginsAnotherTimeIsNotShown() throws {
        XCTAssertNil(try XCTUnwrap(try content(now: at(4.5), totals: "[\(frame(-2, hours: 24))]")).total)
    }

    func testAFrameEndsWhenTheNextOneBegins() throws {
        let shown = try XCTUnwrap(try content(now: at(4)))
        XCTAssertEqual(shown.hours.first?.start, at(4))
        XCTAssertEqual(shown.periods.first?.start, at(4))
    }

    func testNothingLeftOfOneOfTheFilesIsOutdated() throws {
        XCTAssertNil(try content(now: at(31)))
        XCTAssertNil(try content(now: at(5), hours: stride(from: 0, to: 4, by: 1)))
        XCTAssertNil(try content(now: at(5), periods: stride(from: -8, to: 4, by: 6)))
    }

    func testHourLabels() {
        func label(_ hours: Double) -> String { RainMap.hourLabel(at(hours), now: eight.addingTimeInterval(600), timeZone: istanbul) }
        XCTAssertEqual(label(0), "Şimdi")
        XCTAssertEqual(label(1), "Yarın 00.00")
        XCTAssertEqual(label(23), "Yarın 22.00")
        XCTAssertEqual(label(25), "Cumartesi 00.00")
        XCTAssertEqual(RainMap.hourLabel(at(-2), now: eight.addingTimeInterval(-10_000), timeZone: istanbul), "Bugün 21.00")
    }

    func testPeriodLabels() {
        func label(_ start: Double, _ hours: Int) -> String {
            RainMap.spanLabel(RainMapFrame(start: at(start), hours: hours), now: eight, timeZone: istanbul)
        }
        XCTAssertEqual(label(-5, 6), "Bugün 18.00–00.00")
        XCTAssertEqual(label(1, 6), "Yarın 00.00–06.00")
        XCTAssertEqual(label(25, 6), "Cumartesi 00.00–06.00")
        XCTAssertEqual(label(-2, 3), "Bugün 21.00–00.00")
        XCTAssertEqual(label(-5, 24), "Bugün 18.00 – Yarın 18.00")
        XCTAssertEqual(RainMap.clockSpan(RainMapFrame(start: at(0), hours: 1), timeZone: istanbul), "23.00–00.00")
    }

    func testAmountsOfTheLegend() {
        XCTAssertEqual([0.2, 1, 2.5, 10, 0.25].map(RainMap.number), ["0,2", "1", "2,5", "10", "0,3"])
        XCTAssertEqual(RainMap.amountText(0, levels: [0.2, 1, 2.5]), "0,2–1 mm")
        XCTAssertEqual(RainMap.amountText(2, levels: [0.2, 1, 2.5]), "2,5 mm ve üstü")
        XCTAssertEqual(RainMap.amountText(3, levels: [0.2, 1, 2.5]), "")
    }

    func testEveryKindHasSixColoursFromLightToDeep() {
        for kind in RainMapKind.allCases {
            let brightness = RainMapPalette.colors(kind).map { ($0 >> 16 & 0xFF) + ($0 >> 8 & 0xFF) + ($0 & 0xFF) }
            XCTAssertEqual(brightness.count, 6)
            XCTAssertEqual(brightness, brightness.sorted(by: >), kind.rawValue)
            XCTAssertEqual(RainMapPalette.color(kind, level: 9), RainMapPalette.colors(kind).last)
        }
        XCTAssertEqual(RainMapPalette.outline(0x6496FF), 0x4669B2)
    }

    func testALoadedMapIsReusedForHalfAnHourUnlessItsFirstHourHasEnded() throws {
        let shown = try XCTUnwrap(try content(now: eight))
        func minutes(_ count: Double) -> Date { eight.addingTimeInterval(count * 60) }
        XCTAssertTrue(RainMap.canReuse(shown, loadedAt: minutes(50), now: minutes(55)))  // 23.50; the first hour is 23.00
        // 15 minutes later it is within half an hour but the 23.00 hour is over: load again
        XCTAssertFalse(RainMap.canReuse(shown, loadedAt: minutes(50), now: minutes(65)))
        XCTAssertFalse(RainMap.canReuse(shown, loadedAt: minutes(5), now: minutes(36)))
        XCTAssertTrue(RainMap.canReuse(shown, loadedAt: minutes(5), now: minutes(34)))
        // the edges: exactly half an hour old, and exactly when the first hour ends, both load again
        XCTAssertFalse(RainMap.canReuse(shown, loadedAt: minutes(5), now: minutes(35)))
        XCTAssertFalse(RainMap.canReuse(shown, loadedAt: minutes(50), now: minutes(60)))
    }

    func testCoverageIsTurkey() {
        XCTAssertTrue(RainMap.coverage.contains(Coordinate(latitude: 41.0, longitude: 29.0)))
        XCTAssertTrue(RainMap.coverage.contains(Coordinate(latitude: 38.5, longitude: 43.4)))
        XCTAssertFalse(RainMap.coverage.contains(Coordinate(latitude: 51.5, longitude: -0.1)))
    }

    func testStaleAfterHalfADay() {
        XCTAssertFalse(RainMap.isStale(publishedAt: at(-12), now: eight))
        XCTAssertTrue(RainMap.isStale(publishedAt: at(-12.1), now: eight))
    }

    func testTheSampleLooksLikePublishedData() throws {
        let sample = RainMapSample.content(now: at(1.4))  // 00.24 in İstanbul
        XCTAssertEqual(sample.hours.map(\.start), (1..<25).map { at(Double($0)) })
        XCTAssertEqual(sample.periods.map(\.start), [1, 7, 13, 19].map { at($0) })  // 00, 06, 12 and 18 o'clock
        let total = try XCTUnwrap(sample.total)
        XCTAssertEqual(total.end, sample.periods.last?.end)
        for (frames, levels) in [(sample.hours, sample.hourLevels), (sample.periods, sample.periodLevels), ([total], sample.totalLevels)] {
            for frame in frames {
                XCTAssertEqual(Set(frame.areas.map(\.kind)), Set(RainMapKind.allCases))
                XCTAssertTrue(frame.areas.allSatisfy { levels.indices.contains($0.level) })
                let points = frame.areas.flatMap { $0.shapes.flatMap { $0.flatMap { $0 } } }
                XCTAssertTrue(points.allSatisfy(RainMap.coverage.contains))
            }
        }
    }

    // MARK: From the network

    func testTheProviderReadsBothFiles() async throws {
        let hours = json(frames: frames(stride(from: 0, to: 5, by: 1), hours: 1))
        let periods = json(frames: frames(stride(from: -2, to: 10, by: 6), hours: 6))
        let http = RoutedHTTPClient { HTTPResponse(data: $0.lastPathComponent == "hours.json" ? hours : periods, statusCode: 200) }
        let shown = try await PublishedRainMapProvider(http: http, baseURL: base).content(now: at(1.5))
        XCTAssertEqual(shown.hours.map(\.start), (1..<5).map { at(Double($0)) })
        XCTAssertEqual(shown.periods.map(\.hours), [6, 6])
        XCTAssertEqual(Set(http.requests.map(\.absoluteString)), ["\(base)v2/hours.json", "\(base)v2/periods.json"])
    }

    func testTheProviderReportsWhatWentWrong() async {
        let good = json(frames: frames(stride(from: 0, to: 2, by: 1), hours: 1))
        func failure(now: Date, _ answer: @escaping @Sendable (URL) -> HTTPResponse) async -> RainMapError? {
            do {
                _ = try await PublishedRainMapProvider(http: RoutedHTTPClient(answer), baseURL: base).content(now: now)
                return nil
            } catch {
                return error as? RainMapError
            }
        }
        let missing = await failure(now: eight) { url in
            url.lastPathComponent == "hours.json" ? HTTPResponse(data: good, statusCode: 200) : HTTPResponse(data: Data(), statusCode: 404)
        }
        XCTAssertEqual(missing, .network)
        let page = await failure(now: eight) { _ in HTTPResponse(data: Data("<html>".utf8), statusCode: 200) }
        XCTAssertEqual(page, .invalidData)
        let old = await failure(now: at(3)) { _ in HTTPResponse(data: good, statusCode: 200) }
        XCTAssertEqual(old, .outdated)
        let fine = await failure(now: eight) { _ in HTTPResponse(data: good, statusCode: 200) }
        XCTAssertNil(fine)
    }
}
