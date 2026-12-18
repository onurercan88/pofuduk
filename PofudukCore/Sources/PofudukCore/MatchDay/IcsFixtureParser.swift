import Foundation

/// Reads fixtures out of a calendar (RFC 5545 / ICS) file such as the fixtur.es league feeds: `SUMMARY:Home - Away`
/// (`... (2-1)` once played), `DTSTART` in UTC, local time with a `TZID`, or date only, `LOCATION` on UEFA rows.
/// It works on the raw UTF-8 bytes (one pass, no regular expressions): a season file of ~2,000 events parses in a
/// few milliseconds. Anything it cannot read is skipped; it never throws or crashes. Same rules as the Android app.
public enum IcsFixtureParser {
    /// Every VEVENT with a readable "Home - Away" SUMMARY and a DTSTART, sorted by kick-off (a date-only event counts
    /// as 00:00 UTC of its day), then by home name. One byte order mark at the very start of the text is dropped; a
    /// line ends at LF or CRLF only (a lone CR is part of the line).
    public static func parse(_ text: String, competition: String?, isUefa: Bool) -> [MatchFixture] {
        var events = EventReader(competition: competition, isUefa: isUefa)
        let bytes = Array(text.utf8)
        var logical: [UInt8] = []
        var haveLine = false
        var start = bytes.starts(with: Byte.byteOrderMark) ? Byte.byteOrderMark.count : 0
        while start < bytes.count {
            var end = start
            while end < bytes.count && bytes[end] != Byte.lf { end += 1 }
            var contentEnd = end
            if contentEnd > start && bytes[contentEnd - 1] == Byte.cr { contentEnd -= 1 }
            // RFC 5545 unfolding: a line that starts with a space or a tab continues the line before it.
            if haveLine && contentEnd > start && (bytes[start] == Byte.space || bytes[start] == Byte.tab) {
                logical.append(contentsOf: bytes[(start + 1)..<contentEnd])
            } else {
                if haveLine { events.read(logical) }
                logical.removeAll(keepingCapacity: true)
                logical.append(contentsOf: bytes[start..<contentEnd])
                haveLine = true
            }
            start = end + 1
        }
        if haveLine { events.read(logical) }
        return events.sortedFixtures()
    }

    // MARK: - Reading

    private enum Byte {
        static let lf: UInt8 = 0x0A, cr: UInt8 = 0x0D, space: UInt8 = 0x20, tab: UInt8 = 0x09
        static let colon: UInt8 = 0x3A, semicolon: UInt8 = 0x3B, quote: UInt8 = 0x22, backslash: UInt8 = 0x5C
        static let hyphen: UInt8 = 0x2D, open: UInt8 = 0x28, close: UInt8 = 0x29
        /// U+FEFF in UTF-8.
        static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
    }

    /// The event being read plus the finished ones.
    private struct EventReader {
        let competition: String?
        let isUefa: Bool
        private(set) var found: [(sortKey: Date, fixture: MatchFixture)] = []
        private var inEvent = false
        /// Depth of components inside the event (a VALARM has its own SUMMARY that is not the match).
        private var nested = 0
        private var summary: String?
        private var start: String?
        private var startZone: String?
        private var location: String?
        private var uid: String?

        init(competition: String?, isUefa: Bool) {
            self.competition = competition
            self.isUefa = isUefa
        }

        mutating func read(_ line: [UInt8]) {
            // "NAME;PARAM=x:value": the name ends at the first ';' or ':'; a ':' inside quotes belongs to a parameter.
            var nameEnd = -1
            var colon = -1
            var quoted = false
            for i in 0..<line.count {
                let b = line[i]
                if b == Byte.quote {
                    quoted.toggle()
                } else if !quoted {
                    if b == Byte.semicolon && nameEnd < 0 { nameEnd = i } else if b == Byte.colon { colon = i; break }
                }
            }
            guard colon > 0 else { return }
            if nameEnd < 0 { nameEnd = colon }
            let name = String(decoding: line[0..<nameEnd], as: UTF8.self).uppercased()

            switch name {
            case "BEGIN":
                let component = Self.value(line, colon).trimmingCharacters(in: .whitespaces).uppercased()
                if component == "VEVENT" {
                    reset()
                    inEvent = true
                } else if inEvent {
                    nested += 1
                }
            case "END":
                guard inEvent else { return }
                if Self.value(line, colon).trimmingCharacters(in: .whitespaces).uppercased() == "VEVENT" {
                    finishEvent()
                    inEvent = false
                } else {
                    nested = max(0, nested - 1)
                }
            case "SUMMARY" where inEvent && nested == 0 && summary == nil:
                summary = Self.value(line, colon)
            case "LOCATION" where inEvent && nested == 0 && location == nil:
                location = Self.value(line, colon)
            case "UID" where inEvent && nested == 0 && uid == nil:
                uid = Self.value(line, colon)
            case "DTSTART" where inEvent && nested == 0 && start == nil:
                start = Self.value(line, colon)
                startZone = nameEnd < colon ? Self.parameter("TZID", in: Array(line[(nameEnd + 1)..<colon])) : nil
            default:
                break
            }
        }

        private static func value(_ line: [UInt8], _ colon: Int) -> String {
            String(decoding: line[(colon + 1)...], as: UTF8.self)
        }

        /// The value of one parameter ("TZID=Europe/Istanbul" or TZID="Europe/Istanbul"), nil when absent.
        private static func parameter(_ wanted: String, in bytes: [UInt8]) -> String? {
            var parts: [[UInt8]] = [[]]
            var quoted = false
            for b in bytes {
                if b == Byte.quote { quoted.toggle() }
                if b == Byte.semicolon && !quoted { parts.append([]) } else { parts[parts.count - 1].append(b) }
            }
            for part in parts {
                let text = String(decoding: part, as: UTF8.self)
                guard let equals = text.firstIndex(of: "=") else { continue }
                guard text[..<equals].trimmingCharacters(in: .whitespaces).uppercased() == wanted else { continue }
                let value = text[text.index(after: equals)...].trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"")))
                return value.isEmpty ? nil : value
            }
            return nil
        }

        private mutating func reset() {
            nested = 0
            summary = nil
            start = nil
            startZone = nil
            location = nil
            uid = nil
        }

        private mutating func finishEvent() {
            defer { reset() }
            guard let summary, let parsed = IcsFixtureParser.teams(inSummary: IcsFixtureParser.unescape(summary)),
                  let start, let when = IcsFixtureParser.startTime(start, zone: startZone) else { return }
            let venue = location.map { IcsFixtureParser.unescape($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            let key: String
            if let kickoff = when.kickoff {
                key = String(Int(kickoff.timeIntervalSince1970))
            } else {
                key = when.dateOnly ?? ""
            }
            let given = uid?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let fixture = MatchFixture(
                id: given.isEmpty ? "\(parsed.home)|\(parsed.away)|\(key)" : given,
                competition: competition, isUefa: isUefa, home: parsed.home, away: parsed.away,
                kickoffUtc: when.kickoff, dateOnly: when.dateOnly,
                venueName: (venue?.isEmpty ?? true) ? nil : venue, finished: parsed.finished)
            found.append((when.sortKey, fixture))
        }

        func sortedFixtures() -> [MatchFixture] {
            found.sorted { a, b in
                if a.sortKey != b.sortKey { return a.sortKey < b.sortKey }
                if a.fixture.home != b.fixture.home { return a.fixture.home < b.fixture.home }
                if a.fixture.away != b.fixture.away { return a.fixture.away < b.fixture.away }
                return a.fixture.id < b.fixture.id
            }.map(\.fixture)
        }
    }

    // MARK: - SUMMARY

    /// "Home - Away" (split on the first " - " with spaces on both sides, so "Bodrum-Spor" stays one name) with an
    /// optional trailing score " (2-1)" that marks the match as played and is not part of the away name.
    static func teams(inSummary summary: String) -> (home: String, away: String, finished: Bool)? {
        var bytes = Array(summary.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        var finished = false
        if let open = scoreStart(bytes) {
            bytes = Array(String(decoding: bytes[0..<open], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).utf8)
            finished = true
        }
        guard bytes.count >= 3 else { return nil }
        for i in 0..<(bytes.count - 2) where bytes[i] == Byte.space && bytes[i + 1] == Byte.hyphen && bytes[i + 2] == Byte.space {
            let home = String(decoding: bytes[0..<i], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let away = String(decoding: bytes[(i + 3)...], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return home.isEmpty || away.isEmpty ? nil : (home, away, finished)
        }
        return nil
    }

    /// Index of the "(" of a trailing "(2-1)" / "(2 - 1)", nil when the text does not end in a score.
    private static func scoreStart(_ bytes: [UInt8]) -> Int? {
        guard bytes.last == Byte.close, let open = bytes.lastIndex(of: Byte.open) else { return nil }
        var i = open + 1
        let end = bytes.count - 1
        func digits() -> Bool {
            let from = i
            while i < end, bytes[i] >= 0x30, bytes[i] <= 0x39 { i += 1 }
            return i > from
        }
        func spaces() { while i < end, bytes[i] == Byte.space { i += 1 } }
        guard digits() else { return nil }
        spaces()
        guard i < end, bytes[i] == Byte.hyphen else { return nil }
        i += 1
        spaces()
        guard digits(), i == end else { return nil }
        return open
    }

    // MARK: - DTSTART

    struct StartTime {
        var kickoff: Date?
        var dateOnly: String?
        /// The instant used for sorting: the kick-off, or 00:00 UTC of the day.
        var sortKey: Date
    }

    /// "20261218T170000Z" (UTC), "20261218T170000" with a TZID, "20261218" (a date). Midnight UTC is a placeholder
    /// that stands for "some time that day": date only. Nil when unreadable, or local time without a known zone.
    static func startTime(_ value: String, zone: String?) -> StartTime? {
        let b = Array(value.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        guard b.count >= 8, let y = MatchDayDates.number(b, 0, 4), let mo = MatchDayDates.number(b, 4, 2),
              let d = MatchDayDates.number(b, 6, 2), MatchDayDates.isValidDate(year: y, month: mo, day: d) else { return nil }
        let day = MatchDayDates.dateOnlyString(year: y, month: mo, day: d)
        let midnight = Date(timeIntervalSince1970: Double(MatchDayDates.daysSinceEpoch(year: y, month: mo, day: d) * 86_400))
        if b.count == 8 { return StartTime(kickoff: nil, dateOnly: day, sortKey: midnight) }

        guard b.count == 15 || b.count == 16, b[8] == 0x54,
              let h = MatchDayDates.number(b, 9, 2), let mi = MatchDayDates.number(b, 11, 2),
              let s = MatchDayDates.number(b, 13, 2), (0...23).contains(h), (0...59).contains(mi), (0...59).contains(s)
        else { return nil }
        if b.count == 16 {
            guard b[15] == 0x5A, let instant = MatchDayDates.utcInstant(year: y, month: mo, day: d, hour: h, minute: mi, second: s)
            else { return nil }
            if h == 0 && mi == 0 && s == 0 { return StartTime(kickoff: nil, dateOnly: day, sortKey: midnight) }
            return StartTime(kickoff: instant, dateOnly: nil, sortKey: instant)
        }
        // Local time: only with a zone the system knows ("Europe/Istanbul"); a time without a zone is skipped, never guessed.
        guard let zone, let timeZone = TimeZone(identifier: zone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let instant = calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))
        else { return nil }
        return StartTime(kickoff: instant, dateOnly: nil, sortKey: instant)
    }

    // MARK: - Text escapes

    /// iCalendar TEXT escapes: `\\` `\;` `\,` and `\n` / `\N` (a line break). Any other backslash stays as it is.
    static func unescape(_ text: String) -> String {
        let bytes = Array(text.utf8)
        guard bytes.contains(Byte.backslash) else { return text }
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            if bytes[i] == Byte.backslash, i + 1 < bytes.count {
                let next = bytes[i + 1]
                switch next {
                case 0x6E, 0x4E: out.append(Byte.lf); i += 2; continue
                case Byte.backslash, Byte.semicolon, 0x2C: out.append(next); i += 2; continue
                default: break
                }
            }
            out.append(bytes[i])
            i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }
}
