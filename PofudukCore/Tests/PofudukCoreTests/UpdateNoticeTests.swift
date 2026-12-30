import XCTest
@testable import PofudukCore

/// "Pofuduk'un yeni sürümü var.": the versions, the App Store's answer, and when the card is shown.
final class UpdateNoticeTests: XCTestCase {
    private let suite = "UpdateNoticeTests"
    private var defaults: UserDefaults!
    private let start = TestClock.date(hour: 9)
    private let hour: TimeInterval = 3600, day: TimeInterval = 24 * 3600

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func version(_ text: String) -> AppVersion { AppVersion(text)! }

    // MARK: - Versions

    func testVersionsAreComparedNumberByNumber() {
        let ascending = ["0.9", "1", "1.0.1", "1.0.9", "1.0.10", "1.0.27", "1.0.30", "1.1", "1.10", "2", "10.0.1"]
        for (i, a) in ascending.enumerated() {
            for (j, b) in ascending.enumerated() {
                XCTAssertEqual(version(a) < version(b), i < j, "\(a) < \(b)")
                XCTAssertEqual(version(a) == version(b), i == j, "\(a) == \(b)")
            }
        }
        XCTAssertLessThan(version("35"), version("36"), "Google Play's version codes")
    }

    func testZerosAtTheEndMakeNoOtherVersion() {
        XCTAssertEqual(version("1.0"), version("1"))
        XCTAssertEqual(version("17.0.0"), version("17"))
        XCTAssertEqual(version("0.0"), version("0"))
        XCTAssertNotEqual(version("10"), version("1"))
        for text in ["1.0.27", "1.0", "0", "35", "2.0.1"] { XCTAssertEqual(AppVersion(version(text).text), version(text)) }
    }

    func testAnythingElseIsNoVersion() {
        for text in ["", " ", ".", "1.", ".1", "1..2", "1.0.27 ", "v1.0", "1.0b", "1.0-2", "-1", "+1.0", "1,0", "1.0.27 (97)", "١.٢",
                     "1.99999999999999999999"] {
            XCTAssertNil(AppVersion(text), text)
        }
    }

    // MARK: - The App Store's answer

    private final class Store: HTTPClient, @unchecked Sendable {
        var body: String
        var status: Int
        private(set) var asked: [URL] = []
        init(_ body: String, status: Int = 200) {
            self.body = body
            self.status = status
        }
        func get(_ url: URL) async throws -> HTTPResponse {
            asked.append(url)
            return HTTPResponse(data: Data(body.utf8), statusCode: status)
        }
    }

    /// The fields Apple really sent on 2026-12-30, without the ones nobody reads.
    private static func answer(id: String = "6835186263", version: String? = "\"1.0.30\"", minimum: String? = "\"17.0\"") -> String {
        var fields = ["\"wrapperType\":\"software\"", "\"bundleId\":\"com.pofuduk.app\"", "\"trackId\":\(id)",
                      "\"trackViewUrl\":\"https://example.com/somewhere-else\""]
        if let version { fields.append("\"version\":\(version)") }
        if let minimum { fields.append("\"minimumOsVersion\":\(minimum)") }
        return "\n\n\n{\"resultCount\":1,\"results\":[{\(fields.joined(separator: ","))}]}"
    }

    private func newest(_ store: Store, iOS: OperatingSystemVersion = .init(majorVersion: 18, minorVersion: 2, patchVersion: 1)) async throws -> AppVersion? {
        try await AppStoreVersionSource(http: store, system: iOS).newestVersion()
    }

    func testTheVersionInTheAppStoreIsRead() async throws {
        let store = Store(Self.answer())
        let found = try await newest(store)
        XCTAssertEqual(found, version("1.0.30"))
        XCTAssertEqual(store.asked.map(\.absoluteString), ["https://itunes.apple.com/lookup?id=6835186263&country=tr"],
                       "one question, with nothing about the user in it")
        XCTAssertEqual(AppStorePage.url.absoluteString, "https://apps.apple.com/tr/app/id6835186263")
    }

    func testAPhoneWithAnOlderSystemHearsNothing() async throws {
        let store = Store(Self.answer(minimum: "\"18.1\""))
        let old = try await newest(store, iOS: .init(majorVersion: 17, minorVersion: 6, patchVersion: 1))
        XCTAssertNil(old)
        let almost = try await newest(store, iOS: .init(majorVersion: 18, minorVersion: 0, patchVersion: 9))
        XCTAssertNil(almost)
        let same = try await newest(store, iOS: .init(majorVersion: 18, minorVersion: 1, patchVersion: 0))
        XCTAssertEqual(same, version("1.0.30"))
    }

    func testAnAnswerWithoutTheAppSaysNothing() async throws {
        for body in ["{\"resultCount\":0,\"results\":[]}", Self.answer(id: "123"), Self.answer(version: nil), Self.answer(minimum: nil),
                     Self.answer(version: "\"yakında\""), Self.answer(minimum: "\"iOS 17\"")] {
            let found = try await newest(Store(body))
            XCTAssertNil(found, body)
        }
    }

    func testWhatCannotBeReadIsNoAnswer() async {
        for store in [Store(""), Store("<html>"), Store("{}"), Store("[]"), Store(Self.answer(version: "1.03")),
                      Store(Self.answer(), status: 403), Store(Self.answer(), status: 503)] {
            do {
                let found = try await newest(store)
                XCTFail("\(store.status) \(store.body): \(String(describing: found))")
            } catch {}
        }
    }

    // MARK: - The card

    private final class Source: StoreVersionSource, @unchecked Sendable {
        var newest: String?
        var fails = false
        private(set) var questions = 0
        init(_ newest: String?) { self.newest = newest }
        func newestVersion() async throws -> AppVersion? {
            questions += 1
            if fails { throw WeatherError.network }
            return newest.flatMap { AppVersion($0) }
        }
    }

    private func notice(installed: String? = "1.0.27") -> UpdateNotice {
        UpdateNotice(installed: installed.flatMap { AppVersion($0) }, defaults: defaults)
    }

    func testANewerVersionIsShownUntilItIsInstalled() async {
        let source = Source("1.0.30")
        XCTAssertFalse(notice().isShown(at: start))
        await notice().ask(source, at: start)
        XCTAssertTrue(notice().isShown(at: start))
        XCTAssertTrue(notice().isShown(at: start + 30 * day), "also when the app is opened again without a connection")
        XCTAssertFalse(notice(installed: "1.0.30").isShown(at: start + hour), "updated")
        XCTAssertFalse(notice(installed: "1.0.31").isShown(at: start + hour), "TestFlight is ahead of the store")
        XCTAssertTrue(notice(installed: "1.0.9").isShown(at: start + hour))
    }

    func testTheSameVersionIsNoNews() async {
        await notice().ask(Source("1.0.27"), at: start)
        XCTAssertFalse(notice().isShown(at: start))
    }

    func testTheStoreIsAskedOnceADay() async {
        let source = Source("1.0.27")
        await notice().ask(source, at: start)
        await notice().ask(source, at: start + hour)
        await notice().ask(source, at: start + day - 1)
        XCTAssertEqual(source.questions, 1)
        source.newest = "1.0.30"
        await notice().ask(source, at: start + day)
        XCTAssertEqual(source.questions, 2)
        XCTAssertTrue(notice().isShown(at: start + day))
    }

    func testAQuestionWithoutAnAnswerCountsAndForgetsNothing() async {
        let source = Source("1.0.30")
        await notice().ask(source, at: start)
        source.fails = true
        await notice().ask(source, at: start + day)
        await notice().ask(source, at: start + day + hour)
        XCTAssertEqual(source.questions, 2)
        XCTAssertTrue(notice().isShown(at: start + day + hour))
    }

    func testAVersionTheStoreNoLongerHasIsForgotten() async {
        let source = Source("1.0.30")
        await notice().ask(source, at: start)
        source.newest = nil
        await notice().ask(source, at: start + day)
        XCTAssertFalse(notice().isShown(at: start + day))
    }

    func testLaterHidesTheCardForSevenDays() async {
        let source = Source("1.0.30")
        await notice().ask(source, at: start)
        notice().putOff(at: start + hour)
        XCTAssertFalse(notice().isShown(at: start + hour))
        await notice().ask(source, at: start + 3 * day)
        XCTAssertFalse(notice().isShown(at: start + 3 * day), "the same version again")
        XCTAssertFalse(notice().isShown(at: start + hour + 7 * day - 1))
        XCTAssertTrue(notice().isShown(at: start + hour + 7 * day))
        notice().putOff(at: start + 8 * day)
        XCTAssertFalse(notice().isShown(at: start + 14 * day), "put off once more")
        XCTAssertTrue(notice().isShown(at: start + 15 * day))
    }

    func testAStillNewerVersionDoesNotWait() async {
        let source = Source("1.0.30")
        await notice().ask(source, at: start)
        notice().putOff(at: start)
        source.newest = "1.0.31"
        await notice().ask(source, at: start + day)
        XCTAssertTrue(notice().isShown(at: start + day))
        notice().putOff(at: start + day)
        source.newest = "1.0.30"
        await notice().ask(source, at: start + 2 * day)
        XCTAssertFalse(notice().isShown(at: start + 2 * day), "taken back: an older one than the one put off is no news")
    }

    /// The clock was a year ahead once, and is right again.
    func testAClockSetBackSilencesNothing() async {
        let source = Source("1.0.30")
        await notice().ask(source, at: start + 365 * day)
        notice().putOff(at: start + 365 * day)
        XCTAssertTrue(notice().isShown(at: start))
        await notice().ask(source, at: start)
        XCTAssertEqual(source.questions, 2)
    }

    func testWithoutAVersionOfItsOwnTheAppAsksNothing() async {
        let source = Source("1.0.30")
        await notice(installed: nil).ask(source, at: start)
        XCTAssertEqual(source.questions, 0)
        XCTAssertFalse(notice(installed: nil).isShown(at: start))
    }

    func testDeletingTheDataForgetsEverything() async {
        let source = Source("1.0.30")
        await notice().ask(source, at: start)
        notice().putOff(at: start)
        notice().erase()
        XCTAssertFalse(notice().isShown(at: start + 30 * day))
        await notice().ask(source, at: start + hour)
        XCTAssertEqual(source.questions, 2)
        XCTAssertTrue(notice().isShown(at: start + hour))
    }

    func testTheWords() {
        XCTAssertEqual(UpdateTexts.sentence, "Pofuduk'un yeni sürümü var.")
        XCTAssertEqual([UpdateTexts.update, UpdateTexts.later], ["Güncelle", "Sonra"])
    }
}
