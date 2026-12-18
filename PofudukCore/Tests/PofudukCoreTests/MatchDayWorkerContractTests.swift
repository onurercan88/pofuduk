import XCTest
@testable import PofudukCore

/// The real decoders against the Worker's golden answers: `tools/match-fixtures-worker/test/golden/next-*.json` are the exact
/// bodies of `GET /next?club=<id>` that the Worker's own end-to-end test produced. A change of those files is a change of the
/// contract (MATCHDAY.md); this test fails until the decoder (and its Android twin `MatchDayWorkerContractTest`) agree. The
/// expected values are read from the JSON by `JSONSerialization` and `ISO8601DateFormatter`, not by the code under test.
final class MatchDayWorkerContractTests: XCTestCase {
    /// `<repo>/PofudukCore/Tests/PofudukCoreTests/<this file>`: four steps up is the repository root.
    private static let goldenFolder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("tools/match-fixtures-worker/test/golden")

    private static let topLevelKeys: Set<String> = ["club", "generatedAt", "match"]
    private static let matchKeys: Set<String> = [
        "id", "competition", "uefa", "home", "away", "kickoffUtc", "dateOnly", "venueName", "venueLat", "venueLon",
    ]

    /// The golden files, sorted; skips the test when the folder is not part of this checkout.
    private func goldenFiles() throws -> [URL] {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: Self.goldenFolder.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw XCTSkip("No golden folder at \(Self.goldenFolder.path)")
        }
        let files = try FileManager.default.contentsOfDirectory(at: Self.goldenFolder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertGreaterThanOrEqual(files.count, 5, "only \(files.count) golden files found in \(Self.goldenFolder.path)")
        return files
    }

    private func instant(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> Date {
        guard let date = ISO8601DateFormatter().date(from: text) else {
            XCTFail("not an instant: \(text)", file: file, line: line)
            return Date(timeIntervalSince1970: 0)
        }
        return date
    }

    /// null in JSON is `NSNull`; absent is nil.
    private func text(_ object: [String: Any], _ key: String) -> String? {
        object[key] as? String
    }

    func testEveryGoldenFileDecodesToWhatItSays() throws {
        for file in try goldenFiles() {
            let name = file.lastPathComponent
            let data = try Data(contentsOf: file)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                XCTFail("\(name): not a JSON object")
                continue
            }
            // The keys are the contract: always present, nothing else (the stored homeId/awayId/finished stay in the Worker).
            XCTAssertEqual(Set(root.keys), Self.topLevelKeys, name)

            let response = try NextMatchResponse.decode(from: data)
            XCTAssertEqual(response.club, root["club"] as? String, name)
            XCTAssertEqual(response.generatedAt, instant(try XCTUnwrap(root["generatedAt"] as? String, name)), name)

            if root["match"] is NSNull {
                XCTAssertNil(response.match, "\(name): null match")
                continue
            }
            let json = try XCTUnwrap(root["match"] as? [String: Any], "\(name): match is neither null nor an object")
            XCTAssertEqual(Set(json.keys), Self.matchKeys, name)
            let match = try XCTUnwrap(response.match, "\(name): match was dropped")

            XCTAssertEqual(match.id, json["id"] as? String, name)
            XCTAssertEqual(match.competition, text(json, "competition"), name)
            XCTAssertEqual(match.isUefa, json["uefa"] as? Bool, name)
            XCTAssertEqual(match.home, json["home"] as? String, name)
            XCTAssertEqual(match.away, json["away"] as? String, name)
            if let stamp = text(json, "kickoffUtc") {
                XCTAssertEqual(match.kickoffUtc, instant(stamp), name)
            } else {
                XCTAssertTrue(json["kickoffUtc"] is NSNull, "\(name): kickoffUtc must be present as null")
                XCTAssertNil(match.kickoffUtc, name)
            }
            XCTAssertEqual(match.dateOnly, text(json, "dateOnly"), name)
            XCTAssertEqual(match.venueName, text(json, "venueName"), name)
            // The Worker never knows coordinates: the app resolves the venue (stadium name or the club table).
            XCTAssertTrue(json["venueLat"] is NSNull && json["venueLon"] is NSNull, "\(name): coordinates must be null")
            XCTAssertNil(match.venueLat, name)
            XCTAssertNil(match.venueLon, name)
            XCTAssertFalse(match.finished, "\(name): finished is not in the contract and defaults to false")

            // Exactly one of the two time fields; a 00:00:00 UTC kick-off never leaves the Worker (it becomes dateOnly).
            XCTAssertNotEqual(match.kickoffUtc == nil, match.dateOnly == nil, "\(name): exactly one of kickoffUtc / dateOnly")
            if let kickoff = match.kickoffUtc {
                XCTAssertNotEqual(kickoff.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400), 0, "\(name): placeholder midnight")
            }
        }
    }

    /// The `match` object alone (`MatchFixture.decode`) reads to the same fixture as inside the whole answer.
    func testTheMatchObjectAloneDecodesToTheSameFixture() throws {
        for file in try goldenFiles() {
            let data = try Data(contentsOf: file)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let json = root["match"] as? [String: Any] else { continue }
            let alone = try MatchFixture.decode(from: try JSONSerialization.data(withJSONObject: json))
            XCTAssertEqual(alone, try NextMatchResponse.decode(from: data).match, file.lastPathComponent)
        }
    }

    /// Expected `KickoffRule.classify` of each golden match at the injected `now` (the Worker's run time, 2026-12-18T06:10:00Z),
    /// worked out by hand: a time of day within 240 h or any timed UEFA match is final, a league time beyond is provisional, a
    /// day without a time is unknown. A new golden file must be added here.
    private static let confidenceAtRunTime: [String: String] = [
        "next-after-kickoff.json": "provisional",              // league, 2027-01-03T17:00Z, 16 days ahead
        "next-away-in-the-derby.json": "provisional",          // the same match, seen from the other club
        "next-date-only.json": "unknown",                      // 2026-12-20, no time
        "next-finished-then-next.json": "final",               // league, 2026-12-22T17:00Z, 4.5 days ahead
        "next-merged-different-spellings.json": "final",       // UEFA with a time, 36 days ahead
        "next-no-match.json": "none",                          // no match, nothing to classify
        "next-placeholder-midnight.json": "unknown",           // 2026-12-21, the midnight placeholder became dateOnly
        "next-timed-league-no-venue.json": "final",            // league, 2026-12-18T17:00Z, today
        "next-turkish-letters.json": "final",                  // cup, 2026-12-23T17:00Z, 5.5 days ahead
        "next-uefa-placeholder-midnight.json": "unknown",      // UEFA, 2027-01-21, no time
        "next-uefa-with-venue.json": "final",                  // UEFA with a time, 34 days ahead
    ]

    func testKickoffRuleClassifiesTheDecodedGoldenMatches() throws {
        let now = instant("2026-12-18T06:10:00Z")
        let files = try goldenFiles()
        XCTAssertEqual(files.map(\.lastPathComponent), Self.confidenceAtRunTime.keys.sorted(),
                       "the expectation table and the golden folder must list the same files")
        for file in files {
            let name = file.lastPathComponent
            let response = try NextMatchResponse.decode(from: try Data(contentsOf: file))
            let actual = response.match.map { KickoffRule.classify($0, now: now).rawValue } ?? "none"
            XCTAssertEqual(actual, Self.confidenceAtRunTime[name], name)
        }

        // The 240 h boundary on a decoded league fixture (2027-01-03T17:00:00Z): inclusive, one second more is provisional.
        let league = try XCTUnwrap(NextMatchResponse.decode(from: try Data(contentsOf: Self.goldenFolder.appendingPathComponent("next-after-kickoff.json"))).match)
        let kickoff = try XCTUnwrap(league.kickoffUtc)
        XCTAssertEqual(KickoffRule.classify(league, now: kickoff.addingTimeInterval(-240 * 3600)), .final)
        XCTAssertEqual(KickoffRule.classify(league, now: kickoff.addingTimeInterval(-240 * 3600 - 1)), .provisional)
        XCTAssertEqual(KickoffRule.classify(league, now: kickoff.addingTimeInterval(3600)), .final, "in play or just over: final")

        // A UEFA match with a time is final however far away; the same match with only a day is unknown.
        let uefa = try XCTUnwrap(NextMatchResponse.decode(from: try Data(contentsOf: Self.goldenFolder.appendingPathComponent("next-uefa-with-venue.json"))).match)
        let uefaKickoff = try XCTUnwrap(uefa.kickoffUtc)
        XCTAssertEqual(KickoffRule.classify(uefa, now: uefaKickoff.addingTimeInterval(-90 * 86_400)), .final)
        var dayOnly = uefa
        dayOnly.kickoffUtc = nil
        dayOnly.dateOnly = "2027-01-21"
        XCTAssertEqual(KickoffRule.classify(dayOnly, now: now), .unknown)
    }
}
