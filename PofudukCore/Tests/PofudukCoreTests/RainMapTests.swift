import XCTest
@testable import PofudukCore

final class RainMapTests: XCTestCase {
    private let istanbul = TimeZone(identifier: "Europe/Istanbul")!
    private let base = URL(string: "https://data.example.test/rain-map/")!
    private static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    /// 2026-12-10 20:00 UTC = 23.00 in İstanbul.
    private let eight = Date(timeIntervalSince1970: 1_796_932_800)

    private func manifest(hours: Int = 30, path: (Int) -> String = { "v1/frames/run_\($0).png" }) -> RainMapManifest {
        RainMapManifest(run: eight.addingTimeInterval(-5 * 3600), publishedAt: eight.addingTimeInterval(-3600),
                        attribution: "DWD", frames: (0..<hours).map {
            RainMapFrame(start: eight.addingTimeInterval(Double($0) * 3600), path: path($0))
        })
    }

    private func data(_ manifest: RainMapManifest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(manifest)
    }

    func testAValidManifestIsRead() throws {
        let read = try RainMap.manifest(from: try data(manifest()))
        XCTAssertEqual(read, manifest())
    }

    /// The format build_frames.py writes.
    func testTheJobsJSONIsRead() throws {
        let json = """
        {"schema":1,"run":"2026-12-10T15:00:00Z","publishedAt":"2026-12-10T19:00:00Z",
         "bounds":{"west":25,"south":35,"east":45.5,"north":43},"attribution":"DWD",
         "frames":[{"start":"2026-12-10T20:00:00Z","path":"v1/frames/2026121015_006.png"}]}
        """
        let read = try RainMap.manifest(from: Data(json.utf8))
        XCTAssertEqual(read.frames.first?.start, eight)
        XCTAssertEqual(read.bounds, RainMap.coverage)
    }

    func testUnsafeOrBrokenManifestsAreRefused() throws {
        for path in ["https://elsewhere.test/a.png", "v1/frames/../../a.png", "v1/frames/a.jpg", "v1/frames/.png"] {
            XCTAssertThrowsError(try RainMap.manifest(from: try data(manifest(hours: 1) { _ in path })), path)
        }
        var other = manifest()
        other.schema = 2
        XCTAssertThrowsError(try RainMap.manifest(from: try data(other)))
        var inverted = manifest()
        inverted.bounds = RainMapBounds(west: 45, south: 35, east: 25, north: 43)
        XCTAssertThrowsError(try RainMap.manifest(from: try data(inverted)))
        XCTAssertThrowsError(try RainMap.manifest(from: try data(manifest(hours: 0))))
        XCTAssertThrowsError(try RainMap.manifest(from: Data("<html>".utf8)))
    }

    func testPastHoursAreDroppedAndTheRunningOneComesFirst() {
        let now = eight.addingTimeInterval(2.5 * 3600)
        let frames = RainMap.upcoming(manifest(), now: now)
        XCTAssertEqual(frames.first?.start, eight.addingTimeInterval(2 * 3600))
        XCTAssertEqual(frames.count, RainMap.hoursShown)
        XCTAssertTrue(RainMap.upcoming(manifest(), now: eight.addingTimeInterval(31 * 3600)).isEmpty)
    }

    func testHourLabels() {
        let now = eight.addingTimeInterval(600)
        func label(_ hours: Double) -> String {
            RainMap.hourLabel(eight.addingTimeInterval(hours * 3600), now: now, timeZone: istanbul)
        }
        XCTAssertEqual(label(0), "Şimdi")
        XCTAssertEqual(label(1), "Yarın 00.00")
        XCTAssertEqual(label(23), "Yarın 22.00")
        XCTAssertEqual(label(25), "Cumartesi 00.00")
        XCTAssertEqual(RainMap.hourLabel(eight.addingTimeInterval(-7200), now: eight.addingTimeInterval(-10_000),
                                         timeZone: istanbul), "Bugün 21.00")
    }

    func testLoadedImagesAreReusedForHalfAnHourUnlessTheirFirstHourHasEnded() {
        let frames = manifest(hours: 3).frames
        let loadedAt = eight.addingTimeInterval(50 * 60)  // 23.50 in İstanbul; the first image is the 23.00 hour
        XCTAssertTrue(RainMap.canReuse(frames, loadedAt: loadedAt, now: eight.addingTimeInterval(55 * 60)))
        // 15 minutes later it is within half an hour but the 23.00 hour is over: load again
        XCTAssertFalse(RainMap.canReuse(frames, loadedAt: loadedAt, now: eight.addingTimeInterval(65 * 60)))
        // the same hour, but half an hour has passed
        XCTAssertFalse(RainMap.canReuse(frames, loadedAt: eight.addingTimeInterval(5 * 60),
                                        now: eight.addingTimeInterval(36 * 60)))
        XCTAssertTrue(RainMap.canReuse(frames, loadedAt: eight.addingTimeInterval(5 * 60),
                                       now: eight.addingTimeInterval(34 * 60)))
        // the edges: exactly half an hour old, and exactly when the first hour ends, both load again
        XCTAssertFalse(RainMap.canReuse(frames, loadedAt: eight.addingTimeInterval(5 * 60), now: eight.addingTimeInterval(35 * 60)))
        XCTAssertFalse(RainMap.canReuse(frames, loadedAt: loadedAt, now: eight.addingTimeInterval(3600)))
        XCTAssertFalse(RainMap.canReuse([], loadedAt: loadedAt, now: loadedAt))
    }

    func testCoverageIsTurkey() {
        XCTAssertTrue(RainMap.coverage.contains(Coordinate(latitude: 41.0, longitude: 29.0)))
        XCTAssertTrue(RainMap.coverage.contains(Coordinate(latitude: 38.5, longitude: 43.4)))
        XCTAssertFalse(RainMap.coverage.contains(Coordinate(latitude: 51.5, longitude: -0.1)))
    }

    func testStaleAfterHalfADay() {
        XCTAssertFalse(RainMap.isStale(manifest(), now: eight))
        XCTAssertTrue(RainMap.isStale(manifest(), now: eight.addingTimeInterval(12 * 3600)))
    }

    private func client(_ manifest: Data, frame: @escaping @Sendable (URL) -> HTTPResponse) -> RoutedHTTPClient {
        RoutedHTTPClient { url in
            url.lastPathComponent == "manifest.json" ? HTTPResponse(data: manifest, statusCode: 200) : frame(url)
        }
    }

    func testProviderReturnsTheImagesInOrder() async throws {
        let http = client(try data(manifest(hours: 5))) { url in
            HTTPResponse(data: Self.png + Data(url.lastPathComponent.utf8), statusCode: 200)
        }
        let content = try await PublishedRainMapProvider(http: http, baseURL: base)
            .content(now: eight.addingTimeInterval(3700))
        XCTAssertEqual(content.frames.map(\.path), (1..<5).map { "v1/frames/run_\($0).png" })
        XCTAssertEqual(content.images, (1..<5).map { Self.png + Data("run_\($0).png".utf8) })
    }

    func testProviderReportsWhatWentWrong() async throws {
        let list = try data(manifest(hours: 2))
        func failure(_ http: HTTPClient, now: Date) async -> RainMapError? {
            do {
                _ = try await PublishedRainMapProvider(http: http, baseURL: base).content(now: now)
                return nil
            } catch {
                return error as? RainMapError
            }
        }
        let missing = client(list) { _ in HTTPResponse(data: Data(), statusCode: 404) }
        let notFound = await failure(missing, now: eight)
        XCTAssertEqual(notFound, .network)
        XCTAssertEqual(missing.requests.filter { $0.lastPathComponent == "manifest.json" }.count, 2)
        let page = client(list) { _ in HTTPResponse(data: Data("<html>".utf8), statusCode: 200) }
        let notAnImage = await failure(page, now: eight)
        XCTAssertEqual(notAnImage, .invalidData)
        let old = client(list) { _ in HTTPResponse(data: Self.png, statusCode: 200) }
        let outdated = await failure(old, now: eight.addingTimeInterval(3 * 3600))
        XCTAssertEqual(outdated, .outdated)
        XCTAssertEqual(old.requests.count, 1)
    }
}
