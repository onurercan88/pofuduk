import XCTest
@testable import PofudukCore

/// The feed fixture is a shortened copy of what MGM's warning map read on 2026-12-02.
final class MGMMeteoAlarmTests: XCTestCase {
    let istanbul = TurkishProvinces.search("İstanbul")[0].place
    let ankara = TurkishProvinces.search("Ankara")[0].place
    /// 2026-12-02 10:00 UTC, inside every alert below.
    let now = ISO8601DateFormatter().date(from: "2026-12-02T10:00:00Z")!

    static let feed = """
    [
      {"_id":"a1","text":{"yellow":"Genellikle kuvvetli yağmur ve sağanak bekleniyor."},
       "weather":{"yellow":["rain"],"orange":[],"red":[]},
       "towns":{"yellow":[93405,93412,93431],"orange":[],"red":[]},
       "alertNo":2026120108,"begin":"2026-12-01T21:00:00.000Z","end":"2026-12-02T20:59:00.000Z"},
      {"_id":"a2","text":{"yellow":"Kuvvetli sağanak bekleniyor."},
       "weather":{"yellow":["thunderstorm"],"orange":[],"red":[]},
       "towns":{"yellow":[90101,90102,93101,94602,98001,98007],"orange":[],"red":[]},
       "alertNo":2026120102,"begin":"2026-12-02T01:00:41.898Z","end":"2026-12-02T20:59:41.898Z"},
      {"_id":"a3","text":{"yellow":"Kar ve yağmur."},
       "weather":{"yellow":["snow","rain"],"orange":[],"red":[]},
       "towns":{"yellow":[91003,94101],"orange":[],"red":[]},
       "alertNo":2026113003,"begin":"2026-12-01T03:00:00.000Z","end":"2026-12-03T06:00:00.000Z"}
    ]
    """

    private func parse(_ json: String, townNames: [Int: String] = [:]) -> [OfficialWarning]? {
        MGMMeteoAlarmParser.parse(Data(json.utf8), townNames: townNames)
    }

    func testParsesAlertIntoProvinceWarning() throws {
        let all = try XCTUnwrap(parse(Self.feed))
        let w = try XCTUnwrap(all.first { $0.id == "2026120108-yellow-34" })
        XCTAssertEqual(w.level, .yellow)
        XCTAssertEqual(w.provinces, ["İstanbul"])
        XCTAssertEqual(w.hazard, "Kuvvetli yağış")
        XCTAssertEqual(w.description, "Genellikle kuvvetli yağmur ve sağanak bekleniyor.")
        XCTAssertTrue(w.districts.isEmpty, "Without a name table a warning is province-level")
        XCTAssertEqual(w.validFrom, ISO8601DateFormatter().date(from: "2026-12-01T21:00:00Z"))
        XCTAssertEqual(w.validUntil, ISO8601DateFormatter().date(from: "2026-12-02T20:59:00Z"))
        XCTAssertEqual(w.sourceURL.absoluteString, "https://mgm.gov.tr/Meteouyari/il.aspx?id=93401")
    }

    func testAlertSpanningProvincesIsSplitPerProvince() throws {
        let all = try XCTUnwrap(parse(Self.feed)).filter { $0.id.hasPrefix("2026120102-") }
        XCTAssertEqual(all.map(\.provinces), [["Adana"], ["Hatay"], ["Kahramanmaraş"], ["Osmaniye"]])
        XCTAssertEqual(Set(all.map(\.id)).count, 4)
        XCTAssertTrue(all.allSatisfy { $0.hazard == "Gök gürültülü sağanak" })
    }

    func testHazardWordingFollowsTheFeedOrder() throws {
        let all = try XCTUnwrap(parse(Self.feed))
        XCTAssertEqual(all.first { $0.provinces == ["Balıkesir"] }?.hazard, "Kar yağışı ve kuvvetli yağış")
        XCTAssertEqual(MGMMeteoAlarmParser.hazardText(["rain", "snow", "wind"]), "Kuvvetli yağış, kar yağışı ve kuvvetli rüzgâr")
        XCTAssertEqual(MGMMeteoAlarmParser.hazardText(["rain", "rain"]), "Kuvvetli yağış")
        XCTAssertEqual(MGMMeteoAlarmParser.hazardText(["tsunami"]), "Olumsuz hava koşulları", "Unknown keys are not guessed")
        XCTAssertEqual(MGMMeteoAlarmParser.hazardText([]), "Olumsuz hava koşulları")
    }

    func testEachLevelOfOneAlertGetsItsOwnTextAndId() throws {
        let json = """
        [{"text":{"yellow":"Sarı metin.","orange":"Turuncu metin."},
          "weather":{"yellow":["rain"],"orange":["wind"],"red":[]},
          "towns":{"yellow":[93401],"orange":[93402],"red":[]},
          "alertNo":7,"begin":"2026-12-02T00:00:00.000Z","end":"2026-12-03T00:00:00.000Z"}]
        """
        let all = try XCTUnwrap(parse(json))
        XCTAssertEqual(all.map(\.id), ["7-yellow-34", "7-orange-34"])
        XCTAssertEqual(all.map(\.level), [.yellow, .orange])
        XCTAssertEqual(all.map(\.description), ["Sarı metin.", "Turuncu metin."])
        XCTAssertEqual(all.map(\.hazard), ["Kuvvetli yağış", "Kuvvetli rüzgâr"])
    }

    func testDistrictNamesOnlyWhenTheTableKnowsEveryTown() throws {
        let full = try XCTUnwrap(parse(Self.feed, townNames: [93405: "Bağcılar", 93412: "Beylikdüzü", 93431: "Şile"]))
        XCTAssertEqual(full.first { $0.id == "2026120108-yellow-34" }?.districts, ["Bağcılar", "Beylikdüzü", "Şile"])
        let partial = try XCTUnwrap(parse(Self.feed, townNames: [93405: "Bağcılar"]))
        XCTAssertEqual(partial.first { $0.id == "2026120108-yellow-34" }?.districts, [], "An incomplete table must not hide towns")
    }

    func testBrokenInputIsNilButEmptyListIsNoWarnings() {
        XCTAssertNil(parse("not json"))
        XCTAssertNil(parse("{}"), "An object is not a warning list")
        XCTAssertEqual(parse("[]")?.count, 0)
    }

    func testOddAlertsAreSkippedWithoutDroppingTheRest() throws {
        let json = """
        [{"alertNo":1,"towns":{"yellow":[93401]},"begin":"nonsense","end":"2026-12-03T00:00:00.000Z"},
         {"alertNo":2,"towns":{"yellow":[93401]},"begin":"2026-12-03T00:00:00.000Z","end":"2026-12-02T00:00:00.000Z"},
         {"alertNo":3,"towns":{"yellow":[10101,"93401",null,5]},"weather":{"yellow":"rain"},
          "begin":"2026-12-02T00:00:00Z","end":"2026-12-03T00:00:00Z"},
         "garbage"]
        """
        let all = try XCTUnwrap(parse(json))
        XCTAssertEqual(all.map(\.id), ["3-yellow-34"], "Bad dates, reversed times, unknown plates and non-objects are skipped")
        XCTAssertEqual(all[0].hazard, "Olumsuz hava koşulları")
    }

    func testFeedParserPicksJSONOrCAP() throws {
        XCTAssertEqual(MGMWarningFeedParser.parse(Data(Self.feed.utf8))?.isEmpty, false)
        XCTAssertEqual(MGMWarningFeedParser.parse(Data(("\u{FEFF}\n " + Self.feed).utf8))?.isEmpty, false, "BOM and whitespace are skipped")
        let cap = """
        <alert xmlns="urn:oasis:names:tc:emergency:cap:1.2"><identifier>X</identifier><sent>2026-12-02T08:00:00+03:00</sent>
        <info><language>tr-TR</language><event>Fırtına</event><severity>Severe</severity>
        <expires>2026-12-02T23:00:00+03:00</expires><area><areaDesc>Ankara</areaDesc></area></info></alert>
        """
        XCTAssertEqual(MGMWarningFeedParser.parse(Data(cap.utf8))?.map(\.id), ["X"])
    }

    func testProviderServesMatchingWarningsForThePlace() async throws {
        let provider = ConfiguredMGMWarningProvider(feedURL: URL(string: "https://example.invalid/meteoalarm/today")!,
                                                    http: StubHTTPClient(json: Self.feed))
        let repo = MGMAlertRepository(provider: provider)
        guard case .available(let forIstanbul) = await repo.warnings(for: istanbul, at: now) else { return XCTFail() }
        XCTAssertEqual(forIstanbul.map(\.id), ["2026120108-yellow-34"])
        guard case .available(let forAnkara) = await repo.warnings(for: ankara, at: now) else { return XCTFail() }
        XCTAssertTrue(forAnkara.isEmpty, "No Ankara warning in the feed is 'no warnings', not 'unavailable'")
        let later = now.addingTimeInterval(3 * 86_400)
        guard case .available(let expired) = await repo.warnings(for: istanbul, at: later) else { return XCTFail() }
        XCTAssertTrue(expired.isEmpty, "Expired alerts are not shown")
    }

    func testUnparsableFeedIsUnavailableNotEmpty() async {
        let provider = ConfiguredMGMWarningProvider(feedURL: URL(string: "https://example.invalid/meteoalarm/today")!,
                                                    http: StubHTTPClient(json: "<html>500</html>"))
        guard case .unavailable = await provider.warnings() else { return XCTFail("A broken feed must not look like 'no warnings'") }
    }
}
