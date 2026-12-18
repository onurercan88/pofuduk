// Tests of src/ics.js. Most cases are twins of the Swift (MatchDayIcsParserTests) and Kotlin (IcsFixtureParserTest) cases:
// same inputs, same expectations; the Swift test name is given in a comment. The cases that differ on purpose are marked
// "Worker:" (a local time without Z is skipped and counted). Everything is synthetic; no network, no clock.
//
// The first test measures the CPU the parser needs for a season file, cold (before anything else ran in this process).

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { parseIcs, trimSpacesAndNewlines } from "../src/ics.js";
import { isValidDate, utcSeconds, formatInstant, formatDate, parseInstant, parseDateOnly } from "../src/dates.js";

// ---- helpers (twins of MatchDayTestData) -----------------------------------------------------------------------------

/** A calendar file around the given VEVENT blocks (CRLF line ends, as real feeds have). */
const calendar = (events) =>
  ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Synthetic test feed//EN", ...events, "END:VCALENDAR"].join("\r\n") + "\r\n";

/** One VEVENT block from its property lines. */
const event = (...lines) => ["BEGIN:VEVENT", ...lines, "END:VEVENT"].join("\r\n");

const parseWith = (options, ...events) => parseIcs(calendar(events), options);
const parse = (...events) => parseWith({ competition: "Süper Lig", uefa: false }, ...events).fixtures;
const parseText = (text) => parseIcs(text, { competition: null, uefa: false });
const ids = (fixtures) => fixtures.map((f) => f.id);

const FIXTURE_KEYS = ["id", "competition", "uefa", "home", "away", "kickoffUtc", "dateOnly", "venueName", "finished"];

// ---- CPU of a season file ------------------------------------------------------------------------------------------------

/** Deterministic synthetic season of `count` events in date order; also says what the parser has to find in it. */
function seasonIcs(count) {
  const lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Synthetic season//EN", "CALSCALE:GREGORIAN"];
  const expected = { events: count, fixtures: 0, skipped: 0, finished: 0, dateOnly: 0, withVenue: 0 };
  const filler = "Synthetic league phase match. The text is long on purpose so that it is folded like a real feed does. ";
  const folded = (text) => {
    let out = text.slice(0, 75);
    for (let i = 75; i < text.length; i += 74) out += `\r\n ${text.slice(i, i + 74)}`;
    return out;
  };
  const base = Date.UTC(2026, 7, 1);
  for (let i = 0; i < count; i++) {
    const kind = i % 20;
    const when = new Date(base + Math.floor(i / 6) * 86400000 + (10 + (i % 6) * 2) * 3600000);
    const stamp = when.toISOString().replace(/[-:]/g, "").replace(".000", "");
    const day = stamp.slice(0, 8);
    lines.push("BEGIN:VEVENT", `UID:season-${i}@example.test`, "DTSTAMP:20260701T000000Z");
    const summary = `SUMMARY:Takım ${i} - Rakip ${i}`;
    if (kind <= 11) {
      lines.push(`DTSTART:${stamp}`, `DTEND:${stamp}`, summary);
    } else if (kind <= 14) {
      lines.push(`DTSTART:${stamp}`, `DTEND:${stamp}`, `${summary} (${i % 4}-${i % 3})`);
      expected.finished++;
    } else if (kind === 15) {
      lines.push(`DTSTART;VALUE=DATE:${day}`, summary);
      expected.dateOnly++;
    } else if (kind === 16) {
      lines.push(`DTSTART:${day}T000000Z`, summary);
      expected.dateOnly++;
    } else if (kind === 17) {
      lines.push(`DTSTART:${stamp}`, summary, `LOCATION:Stadyum ${i}\\, Şehir ${i}`);
      expected.withVenue++;
    } else if (kind === 18) {
      lines.push(`DTSTART;TZID=Europe/Istanbul:${stamp.slice(0, 15)}`, summary);
      expected.skipped++;
    } else {
      lines.push(`DTSTART:${stamp}`, summary, "BEGIN:VALARM", "ACTION:DISPLAY", `SUMMARY:Alarm - ${i}`, `DTSTART:${day}T000000Z`, "END:VALARM");
    }
    lines.push("CATEGORIES:Football", "STATUS:CONFIRMED", "TRANSP:TRANSPARENT");
    if (i % 3 === 0) lines.push(folded(`DESCRIPTION:${filler.repeat(3)}`));
    lines.push("END:VEVENT");
  }
  lines.push("END:VCALENDAR");
  expected.fixtures = count - expected.skipped;
  return { text: `${lines.join("\r\n")}\r\n`, expected };
}

test("CPU: a season file of 2,500 events parses far below the Free-plan budget", () => {
  const { text, expected } = seasonIcs(2500);
  const bytes = Buffer.byteLength(text);
  // Budget this test can justify from the research: about 1 ms of CPU per 100 events (the Workers Free plan gives a
  // request 10 ms in total, so a real league file of a few hundred events must leave room for the rest of the run).
  // The ceilings are 3 times that, because the machine running the tests is not the Worker and a test must not flake.
  const budgetMs = (expected.events / 100) * 1;
  const coldCeilingMs = 3 * budgetMs;

  // Cold: the very first parse in this process (nothing is compiled or optimised yet), as in a fresh isolate.
  const cpuBefore = process.cpuUsage();
  const wallBefore = performance.now();
  const result = parseIcs(text, { competition: "Süper Lig", uefa: false });
  const coldWall = performance.now() - wallBefore;
  const cpu = process.cpuUsage(cpuBefore);
  const coldCpu = (cpu.user + cpu.system) / 1000;

  // Warm: best of 5 further runs (the V8 of the Worker optimises hot code like Node does).
  let warm = Infinity;
  for (let run = 0; run < 5; run++) {
    const started = performance.now();
    parseIcs(text, { competition: "Süper Lig", uefa: false });
    warm = Math.min(warm, performance.now() - started);
  }
  console.log(
    `ICS parse of ${expected.events} events (${(bytes / 1024).toFixed(0)} KiB): cold ${coldWall.toFixed(1)} ms wall, `
    + `${coldCpu.toFixed(1)} ms process CPU (granularity ~15 ms on Windows); warm best of 5: ${warm.toFixed(1)} ms; `
    + `= ${(coldWall / (expected.events / 100)).toFixed(2)} ms cold / ${(warm / (expected.events / 100)).toFixed(2)} ms warm per 100 events`,
  );

  assert.equal(result.fixtures.length, expected.fixtures);
  assert.equal(result.skipped, expected.skipped);
  assert.equal(result.fixtures.filter((f) => f.finished).length, expected.finished);
  assert.equal(result.fixtures.filter((f) => f.dateOnly !== null).length, expected.dateOnly);
  assert.equal(result.fixtures.filter((f) => f.venueName !== null).length, expected.withVenue);
  assert.ok(coldWall < coldCeilingMs, `cold parse took ${coldWall.toFixed(1)} ms, ceiling ${coldCeilingMs} ms`);
  assert.ok(warm < coldCeilingMs, `warm parse took ${warm.toFixed(1)} ms, ceiling ${coldCeilingMs} ms`);
  // Process CPU also counts V8's background threads (compiler, GC) and ticks of 15.6 ms on Windows (it reads 2-5 times the
  // wall time of a single-threaded run): only a loose guard, four times the wall ceiling.
  assert.ok(coldCpu < 4 * coldCeilingMs, `process CPU ${coldCpu.toFixed(1)} ms, ceiling ${4 * coldCeilingMs} ms`);
});

test("no quadratic blow-up: odd shapes of a few MB parse in a fraction of a second", () => {
  // Worker: the scanner never looks back or re-scans a line; each of these has a shape that would hurt a naive one
  const shapes = {
    "100k lines without a colon": "no colon in this line\n".repeat(100000),
    "100k lines that are only a colon": ":\n".repeat(100000),
    "one line of 3 MB without a line break": "A".repeat(3000000),
    "one line of 1M quotes and a colon": `${"\"".repeat(1000001)}:x`,
    "100k continuation lines of one property": `DESCRIPTION:x\n${" y\n".repeat(100000)}`,
    "100k continuation lines of a property that is read": `BEGIN:VEVENT\nSUMMARY:A - B\n${" y\n".repeat(100000)}DTSTART:20261218T170000Z\nEND:VEVENT\n`,
    "100k BEGIN:VEVENT without an END": "BEGIN:VEVENT\n".repeat(100000),
    "100k semicolons in a name": `DTSTART${";".repeat(100000)}:20261218T170000Z\n`,
    "100k empty lines and CRs": "\r\n\r".repeat(100000),
  };
  for (const [name, text] of Object.entries(shapes)) {
    const started = performance.now();
    const result = parseIcs(text, { competition: null, uefa: false });
    const took = performance.now() - started;
    assert.ok(took < 1500, `${name} took ${took.toFixed(0)} ms`);
    assert.ok(Array.isArray(result.fixtures), name);
  }
  const shapeResult = parseIcs(shapes["100k continuation lines of a property that is read"], { competition: null, uefa: false });
  assert.equal(shapeResult.fixtures.length, 1);
  assert.equal(shapeResult.fixtures[0].home, "A");
  assert.equal(shapeResult.fixtures[0].away, `B${"y".repeat(100000)}`);
});

test("the season file is read completely and sorted", () => {
  const { text, expected } = seasonIcs(400);
  const { fixtures, skipped } = parseIcs(text, { competition: "Süper Lig", uefa: true });
  assert.equal(fixtures.length, expected.fixtures);
  assert.equal(skipped, expected.skipped);
  assert.ok(fixtures.every((f) => f.uefa === true && f.competition === "Süper Lig"));
  // the alarm of every 20th event does not replace its summary or start
  assert.ok(fixtures.every((f) => !f.home.startsWith("Alarm")));
  assert.equal(fixtures.some((f) => f.id === "season-18@example.test"), false);
  assert.equal(fixtures.find((f) => f.id === "season-19@example.test").home, "Takım 19");
  const keys = fixtures.map((f) => (f.kickoffUtc !== null ? parseInstant(f.kickoffUtc) : utcSeconds(...Object.values(parseDateOnly(f.dateOnly)))));
  for (let i = 1; i < keys.length; i++) assert.ok(keys[i - 1] <= keys[i], `order broken at ${i}`);
});

// ---- one event ------------------------------------------------------------------------------------------------------------

test("reads a timed UTC event", () => {
  // testReadsATimedUtcEvent
  const fixtures = parse(event("UID:abc-1@example.test", "DTSTAMP:20261201T000000Z", "DTSTART:20261218T170000Z",
    "DTEND:20261218T190000Z", "SUMMARY:Kasımpaşa - Fenerbahçe", "STATUS:CONFIRMED"));
  assert.deepEqual(fixtures, [{
    id: "abc-1@example.test", competition: "Süper Lig", uefa: false, home: "Kasımpaşa", away: "Fenerbahçe",
    kickoffUtc: "2026-12-18T17:00:00Z", dateOnly: null, venueName: null, finished: false,
  }]);
  assert.deepEqual(Object.keys(fixtures[0]), FIXTURE_KEYS);
});

test("competition and the UEFA flag come from the caller", () => {
  // testCompetitionAndUefaFlagComeFromTheCaller
  const { fixtures } = parseWith({ competition: null, uefa: true }, event("UID:u1", "DTSTART:20261218T170000Z", "SUMMARY:A - B"));
  assert.equal(fixtures[0].competition, null);
  assert.equal(fixtures[0].uefa, true);
  // without options (or with junk) the defaults are no competition and no UEFA
  for (const options of [undefined, null, {}, { competition: 5, uefa: "yes" }]) {
    const found = parseIcs(calendar([event("UID:u2", "DTSTART:20261218T170000Z", "SUMMARY:A - B")]), options).fixtures[0];
    assert.equal(found.competition, null);
    assert.equal(found.uefa, false);
  }
  assert.equal(parseWith({ competition: "UEFA Avrupa Ligi", uefa: true }, event("UID:u3", "DTSTART:20261218T170000Z", "SUMMARY:A - B")).fixtures[0].competition, "UEFA Avrupa Ligi");
});

test("line endings may be CRLF or LF", () => {
  // Kotlin: line endings may be CRLF or LF
  const events = [event("UID:a", "SUMMARY:A - B", "DTSTART:20261218T170000Z"), event("UID:b", "SUMMARY:C - D", "DTSTART:20261219T170000Z")];
  const crlf = parseIcs(calendar(events), { competition: "Süper Lig", uefa: false });
  const lf = parseIcs(calendar(events).replaceAll("\r\n", "\n"), { competition: "Süper Lig", uefa: false });
  assert.equal(crlf.fixtures.length, 2);
  assert.deepEqual(lf, crlf);
});

test("unfolds lines with CRLF, LF, space and tab", () => {
  // testUnfoldsLinesWithCrlfLfSpaceAndTab
  const crlf = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:fold-1\r\nDTSTART:20261218T170000Z\r\nSUMMARY:Kasım\r\n paşa - Fener\r\n\tbahçe\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n";
  const lf = crlf.replaceAll("\r\n", "\n");
  for (const text of [crlf, lf]) {
    const { fixtures } = parseText(text);
    assert.equal(fixtures.length, 1);
    assert.equal(fixtures[0].home, "Kasımpaşa");
    assert.equal(fixtures[0].away, "Fenerbahçe");
  }
  // the fold may also fall inside the value of a date
  const inDate = parseText("BEGIN:VEVENT\nUID:f2\nDTSTART:2026121\n 8T170000Z\nSUMMARY:Ç - Ü\nEND:VEVENT\n");
  assert.equal(inDate.fixtures[0].kickoffUtc, "2026-12-18T17:00:00Z");
  // Kotlin: only the first whitespace character is the fold, the second one belongs to the text
  const spaced = parseText("BEGIN:VEVENT\nSUMMARY:Alpha - United\n  City\nDTSTART:20261218T170000Z\nEND:VEVENT\n");
  assert.equal(spaced.fixtures[0].away, "United City");
});

test("the fold can fall inside a property name, a quoted parameter or before the colon", () => {
  // Worker: the logical line is only complete after unfolding; the first physical line has no colon (or an open quote)
  const text = [
    "BEGIN:VEVENT", "UID:slow-path", "SUM", " MARY:Home - Away", "DTSTART;X-NOTE=\"a", " b\":20261218T170000Z", "END:VEVENT",
    "BEGIN:VEVENT", "UID:slow-2", "SUMMARY", " :C - D", "DTSTART", " :20261219T170000Z", "END:VEVENT",
    "BEGIN:VEVENT", "UID:slow-3", "SUMM", "\tARY", "\t:E - F", "DTSTART;X=\"a", "\tb\":20261220T170000Z", "END:VEVENT",
  ].join("\n");
  const { fixtures } = parseText(text);
  assert.deepEqual(fixtures.map((f) => [f.id, f.home, f.away, f.kickoffUtc]), [
    ["slow-path", "Home", "Away", "2026-12-18T17:00:00Z"],
    ["slow-2", "C", "D", "2026-12-19T17:00:00Z"],
    ["slow-3", "E", "F", "2026-12-20T17:00:00Z"],
  ]);
});

test("a folded line that looks like a property is not one", () => {
  // Worker: continuation lines of a line the parser does not want are skipped without being read
  const { fixtures, skipped } = parseText([
    "BEGIN:VEVENT", "UID:x", "DESCRIPTION:Some text that goes on", " SUMMARY:Wrong - Name", "\tDTSTART:20300101T100000Z",
    "SUMMARY:Right - Name", "DTSTART:20261218T170000Z", "END:VEVENT",
  ].join("\n"));
  assert.deepEqual(fixtures.map((f) => [f.home, f.kickoffUtc]), [["Right", "2026-12-18T17:00:00Z"]]);
  assert.equal(skipped, 0);
});

// ---- SUMMARY --------------------------------------------------------------------------------------------------------------

test("only the first spaced hyphen separates the teams", () => {
  // testOnlyTheFirstSpacedHyphenSeparatesTheTeams
  const fixtures = parse(
    event("UID:h1", "DTSTART:20261218T170000Z", "SUMMARY:Bodrum-Spor - Adana Demir-spor"),
    event("UID:h2", "DTSTART:20261218T180000Z", "SUMMARY:Home - Away - Reserves"),
    event("UID:h3", "DTSTART:20261218T190000Z", "SUMMARY:Home  -  Away"));
  assert.deepEqual(fixtures.map((f) => f.home), ["Bodrum-Spor", "Home", "Home"]);
  assert.deepEqual(fixtures.map((f) => f.away), ["Adana Demir-spor", "Away - Reserves", "Away"]);
});

test("a trailing score means finished and is not part of the away name", () => {
  // testATrailingScoreMeansFinishedAndIsNotPartOfTheAwayName
  const fixtures = parse(
    event("UID:s1", "DTSTART:20261201T170000Z", "SUMMARY:Galatasaray - Beşiktaş (2-1)"),
    event("UID:s2", "DTSTART:20261202T170000Z", "SUMMARY:Trabzonspor - Kasımpaşa (0 - 0)"),
    event("UID:s3", "DTSTART:20261203T170000Z", "SUMMARY:Fenerbahçe - Arsenal"));
  assert.deepEqual(fixtures.map((f) => f.away), ["Beşiktaş", "Kasımpaşa", "Arsenal"]);
  assert.deepEqual(fixtures.map((f) => f.finished), [true, true, false]);
});

test("the score suffix grammar", () => {
  // testTheScoreSuffixGrammar: [summary, away name left, finished]
  const cases = [
    ["Home - Away(2-1)", "Away", true], // no space needed before the bracket
    ["Home - Away (2-1)", "Away", true],
    ["Home - Away (2 - 1)", "Away", true],
    ["Home - Away (10-12)", "Away", true],
    ["Home - Away (2 -1)", "Away", true],
    ["Home - Away (2- 1)", "Away", true],
    ["Home - Away (U19) (1-0)", "Away (U19)", true],
    ["Home - Away (2-1) ", "Away", true], // blanks after the bracket are no part of the line
    ["Home - Away ( 2-1)", "Away ( 2-1)", false], // no spaces right after "("
    ["Home - Away (2-1 )", "Away (2-1 )", false], // or before ")"
    ["Home - Away (2-)", "Away (2-)", false],
    ["Home - Away (-1)", "Away (-1)", false],
    ["Home - Away (2:1)", "Away (2:1)", false],
    ["Home - Away (a-b)", "Away (a-b)", false],
    ["Home - Away (2-1-0)", "Away (2-1-0)", false],
    ["Home - Away ()", "Away ()", false],
    ["Home - Away (2-1) x", "Away (2-1) x", false], // only at the very end
    ["Home - Away (2-1", "Away (2-1", false],
  ];
  for (const [summary, away, finished] of cases) {
    const fixtures = parse(event("UID:g", "DTSTART:20261218T170000Z", `SUMMARY:${summary}`));
    assert.deepEqual(fixtures.map((f) => f.home), ["Home"], summary);
    assert.deepEqual(fixtures.map((f) => f.away), [away], summary);
    assert.deepEqual(fixtures.map((f) => f.finished), [finished], summary);
  }
  // a score with nothing before it leaves no teams
  assert.deepEqual(parse(event("UID:g", "DTSTART:20261218T170000Z", "SUMMARY:(2-1)")), []);
});

test("brackets that are not a score stay", () => {
  // testBracketsThatAreNotAScoreStay
  const fixtures = parse(
    event("UID:b1", "DTSTART:20261218T170000Z", "SUMMARY:Fenerbahçe - Galatasaray (U19)"),
    event("UID:b2", "DTSTART:20261219T170000Z", "SUMMARY:Fenerbahçe (K) - Galatasaray (K)"));
  assert.deepEqual(fixtures.map((f) => f.away), ["Galatasaray (U19)", "Galatasaray (K)"]);
  assert.deepEqual(fixtures.map((f) => f.home), ["Fenerbahçe", "Fenerbahçe (K)"]);
  assert.deepEqual(fixtures.map((f) => f.finished), [false, false]);
});

test("summary escapes are decoded before the teams are split", () => {
  // Swift: the SUMMARY is unescaped first (a \n in a team name stays inside the name, trimmed only at the ends)
  const fixtures = parse(event("UID:e1", "DTSTART:20261218T170000Z", "SUMMARY:Ev\\, Sahibi - Konuk\\; Takım"));
  assert.equal(fixtures[0].home, "Ev, Sahibi");
  assert.equal(fixtures[0].away, "Konuk; Takım");
  // an escaped hyphen text "\\-" is not a separator, and "\\n" at the ends is trimmed away
  assert.equal(parse(event("UID:e2", "DTSTART:20261218T170000Z", "SUMMARY:\\nHome - Away\\n"))[0].home, "Home");
});

// ---- DTSTART --------------------------------------------------------------------------------------------------------------

test("a date-only event has no kick-off", () => {
  // testADateOnlyEventHasNoKickoff
  const fixtures = parse(event("UID:d1", "DTSTART;VALUE=DATE:20261220", "SUMMARY:Konyaspor - Rizespor"));
  assert.equal(fixtures[0].kickoffUtc, null);
  assert.equal(fixtures[0].dateOnly, "2026-12-20");
});

test("a date needs no VALUE parameter and ignores a zone", () => {
  // testADateNeedsNoValueParameterAndIgnoresAZone
  const fixtures = parse(
    event("UID:d1", "DTSTART:20261220", "SUMMARY:A - B"),
    event("UID:d2", "DTSTART;TZID=Europe/Istanbul:20261221", "SUMMARY:C - D"),
    event("UID:d3", "DTSTART;TZID=Nowhere/Land:20261222", "SUMMARY:E - F"),
    event("UID:d4", "DTSTART;VALUE=DATE:20261223", "SUMMARY:G - H"));
  assert.deepEqual(ids(fixtures), ["d1", "d2", "d3", "d4"]);
  assert.deepEqual(fixtures.map((f) => f.dateOnly), ["2026-12-20", "2026-12-21", "2026-12-22", "2026-12-23"]);
  assert.deepEqual(fixtures.map((f) => f.kickoffUtc), [null, null, null, null]);
});

test("Worker: local time with a TZID is skipped and counted (Swift converts it in the zone)", () => {
  // testMidnightInAKnownZoneIsARealInstant and testLocalTimeWithATzidIsConvertedInThatZone, Worker rule: no zones
  const result = parseWith({ competition: null, uefa: false },
    event("UID:z0", "DTSTART;TZID=Europe/Istanbul:20261218T000000", "SUMMARY:A - B"),
    event("UID:z1", "DTSTART;TZID=Europe/Istanbul:20261218T200000", "SUMMARY:A - B"),
    event("UID:z2", "DTSTART;TZID=\"Europe/London\":20260715T200000", "SUMMARY:C - D"),
    event("UID:z3", "DTSTART;TZID=Europe/London:20261215T200000", "SUMMARY:E - F"),
    event("UID:ok", "DTSTART:20261218T170000Z", "SUMMARY:G - H"));
  assert.deepEqual(ids(result.fixtures), ["ok"]);
  assert.equal(result.skipped, 4);
});

test("midnight UTC is a placeholder and stays date only", () => {
  // testMidnightUtcIsAPlaceholderAndStaysDateOnly
  const fixtures = parse(
    event("UID:m1", "DTSTART:20261221T000000Z", "SUMMARY:Konyaspor - Rizespor"),
    event("UID:m2", "DTSTART:20261221T000100Z", "SUMMARY:Alanyaspor - Antalyaspor"));
  assert.equal(fixtures[0].kickoffUtc, null);
  assert.equal(fixtures[0].dateOnly, "2026-12-21");
  assert.equal(fixtures[1].kickoffUtc, "2026-12-21T00:01:00Z");
  assert.equal(fixtures[1].dateOnly, null);
});

test("a UEFA row at midnight UTC is date only as well", () => {
  // Worker rule (decision 2): also for UEFA rows
  const { fixtures } = parseWith({ competition: "UEFA Şampiyonlar Ligi", uefa: true },
    event("UID:u1", "DTSTART:20270122T000000Z", "SUMMARY:Galatasaray - Real Madrid", "LOCATION:RAMS Park"));
  assert.equal(fixtures[0].kickoffUtc, null);
  assert.equal(fixtures[0].dateOnly, "2027-01-22");
  assert.equal(fixtures[0].venueName, "RAMS Park");
  assert.equal(fixtures[0].uefa, true);
});

test("local time without a known zone is skipped", () => {
  // testLocalTimeWithoutAKnownZoneIsSkipped (and the Worker skips the known zones too)
  const result = parseWith({ competition: null, uefa: false },
    event("UID:k1", "DTSTART;TZID=Nowhere/Land:20261218T200000", "SUMMARY:A - B"),
    event("UID:k2", "DTSTART:20261218T200000", "SUMMARY:C - D"),
    event("UID:k3", "DTSTART:20261218T200000Z", "SUMMARY:E - F"),
    event("UID:k4", "DTSTART;TZID=:20261218T200000", "SUMMARY:G - H"),
    event("UID:k5", "DTSTART;VALUE=DATE-TIME:20261218T200000", "SUMMARY:I - J"));
  assert.deepEqual(ids(result.fixtures), ["k3"]);
  assert.equal(result.skipped, 4);
});

test("date values are read as written", () => {
  // testDateValuesAreReadAsWritten: 't' and 'z' in lower case are not an ICS date-time
  for (const value of ["20261218t170000Z", "20261218T170000z", "20261218t170000z"]) {
    assert.deepEqual(parse(event("UID:c", `DTSTART:${value}`, "SUMMARY:A - B")), [], value);
  }
  assert.deepEqual(parse(event("UID:c", "DTSTART;TZID=Europe/Istanbul:20261218t200000", "SUMMARY:A - B")), []);
  // surrounding blanks of the value are no part of it
  assert.equal(parse(event("UID:c", "DTSTART: 20261218T170000Z \t", "SUMMARY:A - B"))[0].kickoffUtc, "2026-12-18T17:00:00Z");
});

test("a start the calendar cannot be (impossible parts, wrong length) is skipped", () => {
  const values = [
    "20261318T170000Z", "20260230T170000Z", "20261218T240000Z", "20261218T250000Z", "20261218T176000Z", "20261218T170060Z", "20260431T100000Z",
    "2026", "20261218T", "20261218T17", "20261218T1700000Z", "20261218 170000Z", "20261218170000Z", "2026-12-18", "2026121", "soon", "",
    "09990101", "202612181", "20261218T170000ZZ", "２０２６１２１８",
  ];
  for (const value of values) {
    assert.deepEqual(parse(event("UID:v", `DTSTART:${value}`, "SUMMARY:A - B")), [], JSON.stringify(value));
  }
  // leap days
  assert.equal(parse(event("UID:l", "DTSTART:20280229T100000Z", "SUMMARY:A - B"))[0].kickoffUtc, "2028-02-29T10:00:00Z");
  assert.deepEqual(parse(event("UID:l", "DTSTART:20270229T100000Z", "SUMMARY:A - B")), []);
});

test("kick-off texts and sort keys equal the dates.js helpers over many instants", () => {
  // the parser does its own date arithmetic for speed: it must agree with dates.js everywhere
  const events = [];
  const expected = [];
  let n = 0;
  for (const year of [1000, 1969, 1970, 1999, 2000, 2024, 2026, 2027, 2028, 2100, 9999]) {
    for (const month of [1, 2, 3, 6, 9, 12]) {
      for (const day of [1, 15, 28]) {
        for (const [h, mi, s] of [[0, 0, 1], [9, 5, 7], [17, 0, 0], [23, 59, 59]]) {
          const stamp = `${String(year).padStart(4, "0")}${String(month).padStart(2, "0")}${String(day).padStart(2, "0")}T${String(h).padStart(2, "0")}${String(mi).padStart(2, "0")}${String(s).padStart(2, "0")}Z`;
          events.push(event(`UID:t${n}`, `DTSTART:${stamp}`, `SUMMARY:A${n} - B`));
          expected.push({ id: `t${n}`, seconds: utcSeconds(year, month, day, h, mi, s), text: formatInstant(utcSeconds(year, month, day, h, mi, s)) });
          n++;
        }
      }
    }
  }
  const found = parse(...events);
  assert.equal(found.length, expected.length);
  const byId = new Map(found.map((f) => [f.id, f]));
  for (const e of expected) assert.equal(byId.get(e.id).kickoffUtc, e.text, e.id);
  // the order is the order of the instants
  for (let i = 1; i < found.length; i++) assert.ok(parseInstant(found[i - 1].kickoffUtc) <= parseInstant(found[i].kickoffUtc));
  // date-only texts
  assert.equal(parse(event("UID:d", "DTSTART:20260105", "SUMMARY:A - B"))[0].dateOnly, formatDate(2026, 1, 5));
  assert.equal(isValidDate(999, 1, 1), false);
});

// ---- property names, lines ------------------------------------------------------------------------------------------------

test("property names are not case sensitive", () => {
  // testPropertyNamesAreNotCaseSensitive
  const text = "begin:vcalendar\r\nbegin:vevent\r\nuid:low\r\nsummary:A - B\r\ndtstart;value=date:20261222\r\nend:vevent\r\nend:vcalendar\r\n";
  const found = parseText(text).fixtures;
  assert.deepEqual(ids(found), ["low"]);
  assert.equal(found[0].dateOnly, "2026-12-22");
  // the parameter's own name does not matter, and neither does the case of LOCATION (Worker: a UTC time, as zones are not read)
  const zoned = "begin:vevent\r\nuid:tz\r\ndtstart;tzid=Europe/Istanbul:20261218T170000Z\r\nsummary:A - B\r\nlocation:Saha\r\nend:vevent\r\n";
  const found2 = parseText(zoned).fixtures;
  assert.equal(found2[0].kickoffUtc, "2026-12-18T17:00:00Z");
  assert.equal(found2[0].venueName, "Saha");
  // mixed case, and a value that is only the VEVENT in any case with blanks around it
  assert.deepEqual(ids(parseText("BeGiN:  vEvEnT \t\nUiD:mixed\nSuMmArY:A - B\nDtStArT:20261218T170000Z\nEnD:VeVeNt\n").fixtures), ["mixed"]);
});

test("a property name with a letter beyond ASCII goes through the full case mapping", () => {
  // Worker: names with non-ASCII characters take the slow path (toUpperCase), like uppercased() in Swift
  const text = "BEGIN:VEVENT\nUID:wide\nſUMMARY:A - B\nDTſTART:20261218T170000Z\nEND:VEVENT\n";
  assert.deepEqual(ids(parseText(text).fixtures), ["wide"]);
  // the Turkish dotless i upper-cases to a plain I: "uıd" is UID
  assert.equal(parseText("BEGIN:VEVENT\nuıd:dotless\nSUMMARY:A - B\nDTSTART:20261218T170000Z\nEND:VEVENT\n").fixtures[0].id, "dotless");
  // names that only look like the real ones
  assert.deepEqual(parseText("BEGIN:VEVENT\nUID:n\nSUMMARY :A - B\nDTSTART:20261218T170000Z\nEND:VEVENT\n").fixtures, []);
  assert.deepEqual(parseText("BEGIN:VEVENT\nUID:n\nX-SUMMARY:A - B\nDTSTART:20261218T170000Z\nEND:VEVENT\n").fixtures, []);
  assert.deepEqual(parseText("BEGIN:VEVENT\nUID:n\nSUMMARYS:A - B\nDTSTART:20261218T170000Z\nEND:VEVENT\n").fixtures, []);
});

test("a colon inside a quoted parameter does not end the name", () => {
  // decision 4
  const fixtures = parse(
    event("UID:q1", "DTSTART;X-NOTE=\"a:b\":20261218T170000Z", "SUMMARY:A - B"),
    event("UID:q2", "DTSTART:20261219T170000Z", "SUMMARY;ALTREP=\"http://example.test/x\":C - D"),
    event("UID:q3", "DTSTART;X-A=\"p;q:r\";X-B=1:20261220T170000Z", "SUMMARY:E - F"));
  assert.deepEqual(ids(fixtures), ["q1", "q2", "q3"]);
  assert.deepEqual(fixtures.map((f) => f.kickoffUtc), ["2026-12-18T17:00:00Z", "2026-12-19T17:00:00Z", "2026-12-20T17:00:00Z"]);
  assert.deepEqual(fixtures.map((f) => f.home), ["A", "C", "E"]);
  // an unterminated quote swallows the colon: the line is no property, the event has no start
  const open = parseWith({ competition: null, uefa: false }, event("UID:q4", "DTSTART;TZID=\"Europe/Istanbul:20261218T170000Z", "SUMMARY:A - B"));
  assert.deepEqual(open, { fixtures: [], skipped: 1 });
});

test("a leading byte order mark is ignored", () => {
  // testALeadingByteOrderMarkIsIgnored: no VCALENDAR wrapper and one event, the mark is on the very line that opens it
  const body = "BEGIN:VEVENT\r\nUID:bom\r\nDTSTART:20261218T170000Z\r\nSUMMARY:A - B\r\nEND:VEVENT\r\n";
  const idsOf = (text) => ids(parseText(text).fixtures);
  assert.deepEqual(idsOf(body), ["bom"]);
  assert.deepEqual(idsOf(`\uFEFF${body}`), ["bom"]);
  assert.deepEqual(idsOf(`\uFEFF${body.replaceAll("\r\n", "\n")}`), ["bom"]);
  // exactly one mark is dropped, and only at the very start of the text
  assert.deepEqual(idsOf(`\uFEFF\uFEFF${body}`), []);
  assert.deepEqual(idsOf(` \uFEFF${body}`), []);
  assert.deepEqual(idsOf(`BEGIN:VCALENDAR\r\n\uFEFF${body}`), []);
  assert.deepEqual(idsOf(`\uFEFF${calendar([event("UID:w", "DTSTART:20261218T170000Z", "SUMMARY:A - B")])}`), ["w"]);
  assert.deepEqual(idsOf("\uFEFF"), []);
});

test("only LF and CRLF end a line", () => {
  // testOnlyLfAndCrlfEndALine: a lone CR is no line break, the whole text is one line, with no event in it
  assert.deepEqual(parseText("BEGIN:VEVENT\rUID:cr\rDTSTART:20261218T170000Z\rSUMMARY:A - B\rEND:VEVENT\r").fixtures, []);
  assert.deepEqual(parseText("BEGIN:VEVENT\rUID:cr\rSUMMARY:A - B\rDTSTART:20261218T170000Z\rEND:VEVENT\r".replaceAll("\r", "\r\r")).fixtures, []);
  // ... and one inside a line stays inside it: this SUMMARY runs on into the next text, so the event never ends
  assert.deepEqual(parseText("BEGIN:VEVENT\nUID:cr\nDTSTART:20261218T170000Z\nSUMMARY:A - B\rEND:VEVENT\n").fixtures, []);
  // Kotlin: a lone CR inside a value stays in the value
  const inside = parse(event("UID:cr2", "SUMMARY:Home - Away\rExtra", "DTSTART:20261218T170000Z"));
  assert.equal(inside[0].away, "Away\rExtra");
  // LF and CRLF mixed in one file are both line ends
  const mixed = "BEGIN:VEVENT\nUID:mix\r\nDTSTART:20261218T170000Z\nSUMMARY:A - B\r\nEND:VEVENT\n";
  assert.deepEqual(ids(parseText(mixed).fixtures), ["mix"]);
  // a CR before the LF of BEGIN:VEVENT is part of the line end, a second one is not part of the VEVENT
  assert.deepEqual(parseText("BEGIN:VEVENT\r\r\nUID:cr3\r\nDTSTART:20261218T170000Z\r\nSUMMARY:A - B\r\nEND:VEVENT\r\n").fixtures, []);
});

test("the first SUMMARY, LOCATION, UID and DTSTART of an event win", () => {
  // decision 4
  const fixtures = parse(event(
    "UID:first", "UID:second", "SUMMARY:First - One", "SUMMARY:Second - Two", "DTSTART:20261218T170000Z", "DTSTART:20300101T000000Z",
    "LOCATION:Saha A", "LOCATION:Saha B"));
  assert.deepEqual(fixtures.map((f) => [f.id, f.home, f.away, f.kickoffUtc, f.venueName]), [["first", "First", "One", "2026-12-18T17:00:00Z", "Saha A"]]);
  // an empty first SUMMARY wins too (and leaves the event unreadable)
  assert.deepEqual(parseWith({ competition: null, uefa: false }, event("UID:p", "SUMMARY:", "SUMMARY:A - B", "DTSTART:20261218T170000Z")), { fixtures: [], skipped: 1 });
  // an event does not inherit anything from the one before it
  assert.deepEqual(parseWith({ competition: null, uefa: false },
    event("UID:e1", "SUMMARY:A - B", "DTSTART:20261218T170000Z", "LOCATION:Saha"), event("UID:e2", "SUMMARY:C - D")).fixtures.map((f) => f.id), ["e1"]);
});

// ---- LOCATION, escapes, ids -----------------------------------------------------------------------------------------------

test("location is decoded and empty ones are ignored", () => {
  // testLocationIsDecodedAndEmptyOnesAreIgnored
  const fixtures = parse(
    event("UID:l1", "DTSTART:20261218T170000Z", "SUMMARY:A - B", "LOCATION:Atatürk Olimpiyat Stadı\\, İstanbul"),
    event("UID:l2", "DTSTART:20261218T180000Z", "SUMMARY:C - D", "LOCATION:"),
    event("UID:l3", "DTSTART:20261218T190000Z", "SUMMARY:E - F", "LOCATION:   "),
    event("UID:l4", "DTSTART:20261218T200000Z", "SUMMARY:G - H", "LOCATION:Saha\\; kuzey\\nKapı \\\\ 2"),
    event("UID:l5", "DTSTART:20261218T210000Z", "SUMMARY:I - J"));
  assert.deepEqual(fixtures.map((f) => f.venueName), ["Atatürk Olimpiyat Stadı, İstanbul", null, null, "Saha; kuzey\nKapı \\ 2", null]);
});

test("only five backslash escapes are decoded", () => {
  // testOnlyFiveBackslashEscapesAreDecoded
  const fixtures = parse(
    event("UID:e1", "DTSTART:20261218T170000Z", "SUMMARY:Ev\\, Sahibi - Konuk\\; Takım\\\\2", "LOCATION:A\\\\B\\NC\\nD\\,E\\;F"),
    // any other backslash sequence, and a backslash at the very end, stay exactly as written
    event("UID:e2", "DTSTART:20261218T180000Z", "SUMMARY:Ev\\x - Dep\\:", "LOCATION:Saha\\t\\:\\\"\\u0041 end\\"),
    event("UID:e3", "DTSTART:20261218T190000Z", "SUMMARY:C\\N\\nD - E", "LOCATION:\\\\\\\\"));
  assert.deepEqual(fixtures.map((f) => f.home), ["Ev, Sahibi", "Ev\\x", "C\n\nD"]);
  assert.deepEqual(fixtures.map((f) => f.away), ["Konuk; Takım\\2", "Dep\\:", "E"]);
  assert.deepEqual(fixtures.map((f) => f.venueName), ["A\\B\nC\nD,E;F", "Saha\\t\\:\\\"\\u0041 end\\", "\\\\"]);
  // an escape does not leak into the next character: "\\" then "n" is a backslash and an n
  assert.equal(parse(event("UID:e4", "DTSTART:20261218T170000Z", "SUMMARY:A - B", "LOCATION:x\\\\ny"))[0].venueName, "x\\ny");
});

test("the UID is not unescaped, only trimmed", () => {
  // Swift: the UID is used as written (trimmed)
  assert.equal(parse(event("UID:  a\\,b\\nc \t", "DTSTART:20261218T170000Z", "SUMMARY:A - B"))[0].id, "a\\,b\\nc");
});

test("the id falls back to a stable string without a UID", () => {
  // testIdFallsBackToAStableStringWithoutAUid (the zone rows of Swift are UTC rows here: same instant, same id)
  const timed = parse(event("DTSTART:20261218T170000Z", "SUMMARY:Kasımpaşa - Fenerbahçe"));
  assert.equal(timed[0].id, "Kasımpaşa|Fenerbahçe|1797613200");
  assert.equal(parse(event("DTSTART:20261218T170000Z", "SUMMARY:Kasımpaşa - Fenerbahçe (1-0)"))[0].id, timed[0].id);
  const dated = parse(event("UID:  ", "DTSTART;VALUE=DATE:20261220", "SUMMARY:Konyaspor - Rizespor"));
  assert.equal(dated[0].id, "Konyaspor|Rizespor|2026-12-20");
  // an empty UID counts as none; the time is the instant in seconds
  assert.equal(parse(event("UID:", "DTSTART:20261218T170000Z", "SUMMARY:Home FC - Away FC"))[0].id, "Home FC|Away FC|1797613200");
  assert.equal(parse(event("UID:\u00A0\u2003", "DTSTART:20261218T170000Z", "SUMMARY:Home FC - Away FC"))[0].id, "Home FC|Away FC|1797613200");
  // a midnight-UTC placeholder is a date, not a time
  assert.equal(parse(event("DTSTART:20261221T000000Z", "SUMMARY:Home FC - Away FC"))[0].id, "Home FC|Away FC|2026-12-21");
});

// ---- unreadable events, other components ------------------------------------------------------------------------------------

test("events without a readable summary or start are skipped and counted", () => {
  // testEventsWithoutAReadableSummaryOrStartAreSkipped
  const result = parseWith({ competition: "Süper Lig", uefa: false },
    event("UID:x1", "DTSTART:20261218T170000Z"),
    event("UID:x2", "DTSTART:20261218T170000Z", "SUMMARY:Tek takım adı"),
    event("UID:x3", "DTSTART:20261218T170000Z", "SUMMARY: - Away"),
    event("UID:x4", "DTSTART:20261218T170000Z", "SUMMARY:Home - "),
    event("UID:x5", "SUMMARY:A - B"),
    event("UID:x6", "DTSTART:soon", "SUMMARY:A - B"),
    event("UID:x7", "DTSTART:20261318T170000Z", "SUMMARY:A - B"),
    event("UID:x8", "DTSTART:20261218T250000Z", "SUMMARY:A - B"),
    event("UID:x9", "DTSTART:20261218T170000Z", "SUMMARY:Fenerbahçe vs Galatasaray"),
    event("UID:x10", "DTSTART:2026", "SUMMARY:A - B"),
    event("UID:x11", "DTSTART:20260230T170000Z", "SUMMARY:A - B"),
    event("UID:x12", "DTSTART:20261218T176000Z", "SUMMARY:A - B"),
    event("UID:x13", "SUMMARY"),
    event("UID:ok", "DTSTART:20261218T170000Z", "SUMMARY:A - B"));
  assert.deepEqual(ids(result.fixtures), ["ok"]);
  assert.equal(result.skipped, 13);
});

test("only VEVENT blocks are read", () => {
  // testOnlyVeventBlocksAreRead
  const text = [
    "BEGIN:VCALENDAR",
    "BEGIN:VTIMEZONE", "TZID:Europe/Istanbul", "BEGIN:STANDARD", "DTSTART:19700101T000000", "SUMMARY:Not - AMatch", "END:STANDARD", "END:VTIMEZONE",
    "BEGIN:VTODO", "UID:todo", "DTSTART:20261218T170000Z", "SUMMARY:Task - Force", "END:VTODO",
    "BEGIN:VEVENT", "UID:real", "DTSTART:20261218T170000Z", "SUMMARY:Home - Away",
    "BEGIN:VALARM", "ACTION:DISPLAY", "SUMMARY:Alarm - Text", "DTSTART:20250101T000000Z", "END:VALARM",
    "END:VEVENT", "END:VCALENDAR",
  ].join("\r\n");
  const result = parseText(text);
  assert.deepEqual(ids(result.fixtures), ["real"]);
  assert.equal(result.fixtures[0].home, "Home");
  assert.equal(result.fixtures[0].kickoffUtc, "2026-12-18T17:00:00Z");
  assert.equal(result.skipped, 0);
});

test("an alarm inside an event does not replace its summary or start", () => {
  // testAnAlarmInsideAnEventDoesNotReplaceItsSummaryOrStart
  const text = [
    "BEGIN:VCALENDAR",
    "BEGIN:VEVENT", "UID:with-alarm",
    "BEGIN:VALARM", "ACTION:DISPLAY", "SUMMARY:Reminder - Soon", "DTSTART:20250101T000000Z", "END:VALARM",
    "SUMMARY:Real - Match", "DTSTART:20261218T170000Z",
    "END:VEVENT", "END:VCALENDAR",
  ].join("\r\n");
  const { fixtures } = parseText(text);
  assert.deepEqual(fixtures.map((f) => f.home), ["Real"]);
  assert.equal(fixtures[0].kickoffUtc, "2026-12-18T17:00:00Z");
  // a nested component that is never closed keeps hiding the lines after it, and END:VEVENT still ends the event
  assert.deepEqual(parseText("BEGIN:VEVENT\nUID:open\nBEGIN:VALARM\nSUMMARY:A - B\nDTSTART:20261218T170000Z\nEND:VEVENT\n").fixtures, []);
  // an END of a component that never began cannot make the depth negative
  assert.deepEqual(ids(parseText("BEGIN:VEVENT\nUID:neg\nEND:VALARM\nEND:VALARM\nSUMMARY:A - B\nDTSTART:20261218T170000Z\nEND:VEVENT\n").fixtures), ["neg"]);
});

test("a truncated last event is dropped and counted", () => {
  // testATruncatedLastEventIsDropped
  const whole = calendar([event("UID:a", "DTSTART:20261218T170000Z", "SUMMARY:A - B")]);
  const cut = `${whole.replace("END:VCALENDAR\r\n", "")}BEGIN:VEVENT\r\nUID:cut\r\nSUMMARY:C - D\r\nDTSTART:20261219T170000Z\r\n`;
  const result = parseText(cut);
  assert.deepEqual(ids(result.fixtures), ["a"]);
  assert.equal(result.skipped, 1);
});

test("empty and garbage text give no fixtures", () => {
  // testEmptyAndGarbageTextGivesNoFixtures
  for (const text of ["", "\r\n\r\n", "hello", "BEGIN:VCALENDAR", "\u0000\u0001:::;;;", "END:VEVENT\r\nEND:VEVENT", " \r\n \r\n", "\uFEFF", "BEGIN:VEVENT\r\nEND:VEVENT"]) {
    assert.deepEqual(parseText(text).fixtures, [], JSON.stringify(text));
  }
  // an event without lines counts as skipped
  assert.deepEqual(parseText("BEGIN:VEVENT\r\nEND:VEVENT"), { fixtures: [], skipped: 1 });
  assert.deepEqual(parseText(""), { fixtures: [], skipped: 0 });
});

test("text that is not a string gives an empty result and never throws", () => {
  for (const value of [undefined, null, 42, {}, [], Buffer.from("BEGIN:VEVENT")]) {
    assert.deepEqual(parseIcs(value, { competition: "x", uefa: true }), { fixtures: [], skipped: 0 });
  }
});

// ---- order, shape, stability --------------------------------------------------------------------------------------------------

test("sorted by kick-off, then home, away and id; a day-only event counts as midnight UTC", () => {
  // testSortedByKickoffThenHomeName
  const fixtures = parse(
    event("UID:o1", "DTSTART:20261219T170000Z", "SUMMARY:Zeta - Y"),
    event("UID:o2", "DTSTART:20261218T170000Z", "SUMMARY:Beta - Y"),
    event("UID:o3", "DTSTART:20261218T170000Z", "SUMMARY:Alfa - Y"),
    event("UID:o4", "DTSTART;VALUE=DATE:20261218", "SUMMARY:Gama - Y"),
    event("UID:o5", "DTSTART:20261218T000000Z", "SUMMARY:Alfa - Z"),
    event("UID:o6", "DTSTART:20261217T230000Z", "SUMMARY:Omega - Y"));
  // 17 Dec 23:00, then the day-only ones at 18 Dec 00:00 (Alfa, Gama), then 18 Dec 17:00 (Alfa, Beta), then 19 Dec
  assert.deepEqual(ids(fixtures), ["o6", "o5", "o4", "o3", "o2", "o1"]);
  // same time and home: away decides, then id
  const ties = parse(
    event("UID:t3", "DTSTART:20261218T170000Z", "SUMMARY:H - B"),
    event("UID:t2", "DTSTART:20261218T170000Z", "SUMMARY:H - A"),
    event("UID:t1", "DTSTART:20261218T170000Z", "SUMMARY:H - A"));
  assert.deepEqual(ids(ties), ["t1", "t2", "t3"]);
  // code unit order: upper case before lower case, no locale
  assert.deepEqual(parse(
    event("UID:c1", "DTSTART:20261218T170000Z", "SUMMARY:ab - X"),
    event("UID:c2", "DTSTART:20261218T170000Z", "SUMMARY:Zz - X")).map((f) => f.home), ["Zz", "ab"]);
});

test("the same text gives the same answer every time and the result is plain JSON", () => {
  const text = calendar([event("UID:j1", "DTSTART:20261218T170000Z", "SUMMARY:A - B (1-0)", "LOCATION:Saha\\, 1"), event("UID:j2", "DTSTART;VALUE=DATE:20261219", "SUMMARY:C - D")]);
  const first = parseIcs(text, { competition: "Süper Lig", uefa: false });
  const second = parseIcs(text, { competition: "Süper Lig", uefa: false });
  assert.deepEqual(second, first);
  assert.deepEqual(JSON.parse(JSON.stringify(first)), first);
  assert.notEqual(first.fixtures[0], second.fixtures[0]);
});

test("Unicode blanks are trimmed like Foundation does, U+FEFF is not a blank", () => {
  // trimmingCharacters(in: .whitespacesAndNewlines): Zs, tab, LF..CR, NEL, LS, PS (String.prototype.trim also takes U+FEFF)
  const fixtures = parse(
    event("UID:w1\u00A0", "DTSTART:20261218T170000Z", "SUMMARY:\u00A0Home\u2003 - \u3000Away\u0085", "LOCATION:\u2028Saha\u000B\u000C\u2029"),
    event("UID:w2", "DTSTART:20261218T180000Z", "SUMMARY:\uFEFFHome - Away\uFEFF"),
    event("UID:w3", "DTSTART:20261218T190000Z", "SUMMARY:Home\u00A0-\u00A0Away"),
    event("UID:w4", "DTSTART:20261218T200000Z", "SUMMARY:A\u200B - \u200BB"));
  assert.deepEqual(fixtures.map((f) => [f.id, f.home, f.away]), [["w1", "Home", "Away"], ["w2", "\uFEFFHome", "Away\uFEFF"], ["w4", "A\u200B", "\u200BB"]]);
  assert.equal(fixtures[0].venueName, "Saha");
  assert.equal(trimSpacesAndNewlines("\t \u00A0\u1680\u2000\u200A\u202F\u205F\u3000x\n\r\u000B\u000C\u0085\u2028\u2029"), "x");
  assert.equal(trimSpacesAndNewlines("\uFEFFx\uFEFF"), "\uFEFFx\uFEFF");
  assert.equal(trimSpacesAndNewlines(""), "");
  assert.equal(trimSpacesAndNewlines(" \t\n "), "");
  // BEGIN / END values are trimmed of blanks only: a CR (a line break) is not a blank
  assert.deepEqual(ids(parseText("BEGIN:\u00A0VEVENT\u3000\nUID:b\nSUMMARY:A - B\nDTSTART:20261218T170000Z\nEND:\tvevent \n").fixtures), ["b"]);
  assert.deepEqual(parseText("BEGIN:VEVENT\r\r\nUID:b\nSUMMARY:A - B\nDTSTART:20261218T170000Z\nEND:VEVENT\n").fixtures, []);
});

test("skipped counts every VEVENT block that gave no fixture", () => {
  const text = [
    event("UID:a", "DTSTART:20261218T170000Z", "SUMMARY:A - B"),
    event("UID:b", "DTSTART:20261218T170000Z", "SUMMARY:B"),
    "BEGIN:VEVENT\r\nUID:restart\r\nBEGIN:VEVENT\r\nUID:c\r\nDTSTART:20261218T170000Z\r\nSUMMARY:C - D\r\nEND:VEVENT\r\nEND:VEVENT",
    "BEGIN:VEVENT\r\nUID:cut\r\nSUMMARY:C - D",
  ].join("\r\n");
  // a, the restarted c = 2 fixtures; b, the abandoned "restart" and the cut-off one = 3 skipped
  const result = parseText(text);
  assert.deepEqual(ids(result.fixtures), ["a", "c"]);
  assert.equal(result.skipped, 3);
});

test("garbage never crashes", () => {
  // testGarbageNeverCrashes
  const inputs = ["", "\r\n\r\n", "BEGIN:VEVENT", "END:VEVENT", "no colon here\nSUMMARY", ":::\n;;;\n", "BEGIN:VEVENT\nSUMMARY:A - B",
    "BEGIN:VEVENT\nBEGIN:VEVENT\nUID:r\nDTSTART:20261218T170000Z\nSUMMARY:A - B\nEND:VEVENT\nEND:VEVENT",
    " leading fold\n continuation", "\uFEFFBEGIN:VEVENT\nUID:bom\nDTSTART:20261218T170000Z\nSUMMARY:A - B\nEND:VEVENT",
    "BEGIN:VEVENT\nDTSTART;TZID=\"Europe/Istanbul:20261218T170000\nSUMMARY:A - B\nEND:VEVENT",
    "BEGIN:VEVENT\nSUMMARY:A - B (\nDTSTART:20261218T170000Z\nEND:VEVENT", "BEGIN:VEVENT\nSUMMARY:\\\nDTSTART:20261218T170000Z\nEND:VEVENT"];
  for (const text of inputs) parseText(text);
  // an event that restarts (no END) is replaced by the next one; one that is cut off at the end is dropped
  assert.deepEqual(ids(parseText(inputs[7]).fixtures), ["r"]);
  assert.deepEqual(parseText(inputs[6]).fixtures, []);
  assert.deepEqual(ids(parseText(inputs[9]).fixtures), ["bom"]);
});

// ---- sample files --------------------------------------------------------------------------------------------------------

const readFixture = (name) => readFileSync(new URL(`./fixtures/${name}`, import.meta.url), "utf8").replaceAll("\r\n", "\n");

test("sample file: a Süper Lig calendar (LF and CRLF give the same answer)", () => {
  const lf = readFixture("superlig-sample.ics");
  const crlf = lf.replaceAll("\n", "\r\n");
  const a = parseIcs(lf, { competition: "Süper Lig", uefa: false });
  assert.deepEqual(parseIcs(crlf, { competition: "Süper Lig", uefa: false }), a);
  assert.deepEqual(parseIcs(`\uFEFF${crlf}`, { competition: "Süper Lig", uefa: false }), a);
  assert.equal(a.skipped, 2); // the floating time and the TZID time
  assert.deepEqual(a.fixtures.map((f) => [f.id, f.home, f.away, f.kickoffUtc, f.dateOnly, f.finished]), [
    ["sl-16-5@example.test", "Trabzonspor", "Bodrum-Spor", "2026-12-01T17:00:00Z", null, true],
    ["sl-17-1@example.test", "Kasımpaşa", "Fenerbahçe", "2026-12-18T17:00:00Z", null, false],
    ["sl-17-2@example.test", "Galatasaray", "Beşiktaş", "2026-12-19T17:00:00Z", null, false],
    ["sl-17-3@example.test", "Konyaspor", "Rizespor", null, "2026-12-20", false],
    ["sl-17-4@example.test", "Alanyaspor", "Antalyaspor", null, "2026-12-21", false],
    ["sl-17-8@example.test", "Gaziantep", "Eyüpspor", "2026-12-23T17:00:00Z", null, false],
  ]);
  assert.ok(a.fixtures.every((f) => f.competition === "Süper Lig" && f.uefa === false && f.venueName === null));
});

test("sample file: a UEFA calendar with venues, folded lines and an alarm", () => {
  const text = readFixture("uefa-sample.ics");
  const { fixtures, skipped } = parseIcs(text, { competition: "UEFA Şampiyonlar Ligi", uefa: true });
  assert.equal(skipped, 0);
  assert.deepEqual(fixtures.map((f) => [f.id, f.home, f.away, f.kickoffUtc, f.dateOnly, f.venueName, f.finished]), [
    ["uefa-4@example.test", "Arsenal", "Galatasaray", "2026-12-10T20:00:00Z", null, "Emirates Stadium", true],
    ["uefa-3@example.test", "Aston Villa", "Beşiktaş", "2027-01-21T20:00:00Z", null, "Villa Park", false],
    ["uefa-1@example.test", "Fenerbahçe", "Arsenal", "2027-01-21T20:00:00Z", null, "Ülker Stadyumu Şükrü Saracoğlu Spor Kompleksi, İstanbul, Türkiye", false],
    ["uefa-2@example.test", "Galatasaray", "Real Madrid", null, "2027-01-22", "RAMS Park", false],
  ]);
  assert.ok(fixtures.every((f) => f.uefa === true && f.competition === "UEFA Şampiyonlar Ligi"));
});

// ---- fuzz, checked against a plain line-by-line port ---------------------------------------------------------------------------

/**
 * A straightforward port of the Swift parser (physical lines, then logical lines, then one pass with the reader state;
 * strings are cut and trimmed the obvious way, DTSTART is read with regular expressions and dates.js): slow, but easy to
 * check against Swift. The real parser is an optimised one-pass scanner; the fuzz test holds them to the same answers.
 */
function referenceParse(text, competition, uefa) {
  const inline = new Set([0x09, 0x20, 0xA0, 0x1680, 0x202F, 0x205F, 0x3000]);
  for (let c = 0x2000; c <= 0x200A; c++) inline.add(c);
  const newlines = new Set([0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029]);
  const trim = (s, set, more) => {
    let a = 0;
    let b = s.length;
    const out = (c) => set.has(c) || (more !== undefined && more.has(c));
    while (a < b && out(s.charCodeAt(a))) a++;
    while (b > a && out(s.charCodeAt(b - 1))) b--;
    return s.slice(a, b);
  };
  const trimBlanks = (s) => trim(s, inline);
  const trimAll = (s) => trim(s, inline, newlines);

  const unescape = (s) => {
    let out = "";
    for (let i = 0; i < s.length; i++) {
      if (s[i] === "\\" && i + 1 < s.length) {
        const n = s[i + 1];
        if (n === "n" || n === "N") { out += "\n"; i++; continue; }
        if (n === "\\" || n === ";" || n === ",") { out += n; i++; continue; }
      }
      out += s[i];
    }
    return out;
  };

  const teamsOf = (raw) => {
    let t = trimAll(raw);
    let finished = false;
    const score = /\([0-9]+ *- *[0-9]+\)$/.exec(t);
    if (score !== null) {
      t = trimAll(t.slice(0, score.index));
      finished = true;
    }
    const split = t.indexOf(" - ");
    if (split < 0) return null;
    const home = trimAll(t.slice(0, split));
    const away = trimAll(t.slice(split + 3));
    return home === "" || away === "" ? null : { home, away, finished };
  };

  const startOf = (raw) => {
    const v = trimAll(raw);
    let m = /^([0-9]{4})([0-9]{2})([0-9]{2})$/.exec(v);
    if (m !== null) {
      const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
      return isValidDate(y, mo, d) ? { key: utcSeconds(y, mo, d), kickoffUtc: null, dateOnly: formatDate(y, mo, d) } : null;
    }
    m = /^([0-9]{4})([0-9]{2})([0-9]{2})T([0-9]{2})([0-9]{2})([0-9]{2})Z$/.exec(v);
    if (m === null) return null;
    const [y, mo, d, h, mi, s] = m.slice(1).map(Number);
    if (!isValidDate(y, mo, d) || h > 23 || mi > 59 || s > 59) return null;
    const seconds = utcSeconds(y, mo, d, h, mi, s);
    if (h === 0 && mi === 0 && s === 0) return { key: seconds, kickoffUtc: null, dateOnly: formatDate(y, mo, d) };
    return { key: seconds, kickoffUtc: formatInstant(seconds), dateOnly: null };
  };

  const body = text.charCodeAt(0) === 0xFEFF ? text.slice(1) : text;
  const physical = [];
  for (let pos = 0; pos < body.length;) {
    let end = body.indexOf("\n", pos);
    if (end < 0) end = body.length;
    const contentEnd = end > pos && body[end - 1] === "\r" ? end - 1 : end;
    physical.push(body.slice(pos, contentEnd));
    pos = end + 1;
  }
  const logical = [];
  for (const line of physical) {
    if (logical.length > 0 && line.length > 0 && (line[0] === " " || line[0] === "\t")) logical[logical.length - 1] += line.slice(1);
    else logical.push(line);
  }

  const found = [];
  let begun = 0;
  let inEvent = false;
  let nested = 0;
  let summary = null;
  let start = null;
  let location = null;
  let uid = null;
  const reset = () => { nested = 0; summary = null; start = null; location = null; uid = null; };
  const finish = () => {
    const [s, st, loc, u] = [summary, start, location, uid];
    reset();
    if (s === null || st === null) return;
    const teams = teamsOf(unescape(s));
    const when = teams === null ? null : startOf(st);
    if (teams === null || when === null) return;
    const venue = loc === null ? "" : trimAll(unescape(loc));
    const given = u === null ? "" : trimAll(u);
    found.push({
      key: when.key,
      fixture: {
        id: given === "" ? `${teams.home}|${teams.away}|${when.kickoffUtc !== null ? when.key : when.dateOnly}` : given,
        competition, uefa, home: teams.home, away: teams.away, kickoffUtc: when.kickoffUtc, dateOnly: when.dateOnly,
        venueName: venue === "" ? null : venue, finished: teams.finished,
      },
    });
  };

  for (const line of logical) {
    let nameEnd = -1;
    let colon = -1;
    let quoted = false;
    for (let i = 0; i < line.length; i++) {
      const ch = line[i];
      if (ch === "\"") quoted = !quoted;
      else if (!quoted) {
        if (ch === ";" && nameEnd < 0) nameEnd = i;
        else if (ch === ":") { colon = i; break; }
      }
    }
    if (colon <= 0) continue;
    if (nameEnd < 0) nameEnd = colon;
    const name = line.slice(0, nameEnd).toUpperCase();
    const value = line.slice(colon + 1);
    if (name === "BEGIN") {
      if (trimBlanks(value).toUpperCase() === "VEVENT") { begun++; reset(); inEvent = true; } else if (inEvent) nested++;
    } else if (name === "END") {
      if (!inEvent) continue;
      if (trimBlanks(value).toUpperCase() === "VEVENT") { finish(); inEvent = false; } else nested = Math.max(0, nested - 1);
    } else if (inEvent && nested === 0) {
      if (name === "SUMMARY" && summary === null) summary = value;
      else if (name === "LOCATION" && location === null) location = value;
      else if (name === "UID" && uid === null) uid = value;
      else if (name === "DTSTART" && start === null) start = value;
    }
  }
  found.sort((a, b) => {
    if (a.key !== b.key) return a.key < b.key ? -1 : 1;
    for (const field of ["home", "away", "id"]) {
      if (a.fixture[field] !== b.fixture[field]) return a.fixture[field] < b.fixture[field] ? -1 : 1;
    }
    return 0;
  });
  return { fixtures: found.map((e) => e.fixture), skipped: begun - found.length };
}

/** Shape rules every result has to follow, whatever the text was. */
function assertWellFormed(result, label) {
  assert.deepEqual(Object.keys(result), ["fixtures", "skipped"], label);
  assert.ok(Number.isInteger(result.skipped) && result.skipped >= 0, label);
  let previous = -Infinity;
  for (const f of result.fixtures) {
    assert.deepEqual(Object.keys(f), FIXTURE_KEYS, label);
    assert.ok(typeof f.id === "string" && f.id !== "", label);
    for (const name of [f.home, f.away]) assert.ok(name !== "" && trimSpacesAndNewlines(name) === name, label);
    assert.ok((f.kickoffUtc === null) !== (f.dateOnly === null), `${label}: exactly one of kickoffUtc and dateOnly`);
    assert.equal(typeof f.uefa, "boolean", label);
    assert.equal(typeof f.finished, "boolean", label);
    assert.ok(f.venueName === null || (typeof f.venueName === "string" && f.venueName !== "" && trimSpacesAndNewlines(f.venueName) === f.venueName), label);
    let key;
    if (f.kickoffUtc !== null) {
      key = parseInstant(f.kickoffUtc);
      assert.ok(key !== null && formatInstant(key) === f.kickoffUtc, `${label}: ${f.kickoffUtc}`);
      assert.notEqual(key % 86400, 0, `${label}: a midnight kick-off must be date only`);
    } else {
      const day = parseDateOnly(f.dateOnly);
      assert.ok(day !== null && formatDate(day.year, day.month, day.day) === f.dateOnly, `${label}: ${f.dateOnly}`);
      key = utcSeconds(day.year, day.month, day.day);
    }
    assert.ok(previous <= key, `${label}: not sorted`);
    previous = key;
  }
  assert.deepEqual(JSON.parse(JSON.stringify(result)), result, label);
}

/** Deterministic pseudo-random numbers (mulberry32). */
function randomSource(seed) {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6D2B79F5) >>> 0;
    let t = state;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const CONTROL = ["\u0000", "\u0001", "\u0007", "\u0008", "\u000B", "\u000C", "\u001B", "\u007F", "\u0085", "\u2028", "\u2029", "\uFEFF", "\u00A0", "\r", "\n", "\t"];
const POOL = [":", ";", "\"", "\\", "\r", "\n", " ", "\t", "(", ")", "-", "0", "9", "Z", "T", "\u0000", "\uFEFF", "\u0085", "é", "ı", "ſ", "\uD800", "\uDC00", "\uD83D\uDE00"];

function mutate(base, kind, random) {
  const pick = (n) => Math.floor(random() * n);
  const place = (text) => pick(text.length + 1);
  switch (kind) {
    case 0: return base.slice(0, place(base)); // truncate
    case 1: { // control characters
      let text = base;
      for (let n = 1 + pick(30); n > 0; n--) {
        const at = place(text);
        text = text.slice(0, at) + CONTROL[pick(CONTROL.length)] + text.slice(at);
      }
      return text;
    }
    case 2: // drop END:VEVENT lines (all, or every other one)
      return pick(2) === 0 ? base.replaceAll(/END:VEVENT\r?\n/g, "") : base.replaceAll(/END:VEVENT\r?\n/g, (m, offset) => (offset % 2 === 0 ? "" : m));
    case 3: { // a huge line: value, name, a run of separators or of quotes
      const huge = ["SUMMARY:" + "A".repeat(150000) + " - B", `${"X".repeat(150000)}:value`, `NAME${";".repeat(150000)}:v`, "\"".repeat(150001) + ":v", "(".repeat(150000), ` ${"-".repeat(150000)} `][pick(6)];
      const at = base.indexOf("BEGIN:VEVENT", place(base) % base.length);
      const cut = at < 0 ? base.length : at;
      return `${base.slice(0, cut)}${huge}\r\n${base.slice(cut)}`;
    }
    case 4: { // invalid UTF-16: lone surrogates, reversed pairs
      let text = base;
      for (let n = 1 + pick(10); n > 0; n--) {
        const at = place(text);
        text = text.slice(0, at) + ["\uD800", "\uDC00", "\uDC00\uD800", "\uDBFF", "\uD800\uD800"][pick(5)] + text.slice(at);
      }
      return text;
    }
    case 5: { // delete a span
      const a = place(base);
      return base.slice(0, a) + base.slice(a + pick(400));
    }
    case 6: { // duplicate a span
      const a = place(base);
      const b = a + pick(600);
      return base.slice(0, b) + base.slice(a, b) + base.slice(b);
    }
    case 7: { // shuffle lines
      const lines = base.split("\r\n");
      for (let i = lines.length - 1; i > 0; i--) {
        const j = pick(i + 1);
        [lines[i], lines[j]] = [lines[j], lines[i]];
      }
      return lines.join("\r\n");
    }
    case 8: { // substitute characters
      const chars = [...base];
      for (let n = 1 + pick(40); n > 0; n--) chars[pick(chars.length)] = POOL[pick(POOL.length)];
      return chars.join("");
    }
    case 9: // line endings
      return base.replaceAll("\r\n", () => ["\r\n", "\n", "\r", "\n\n", "\r\r\n", "\n "][pick(6)]);
    case 10: // events without their BEGIN
      return base.replaceAll(/BEGIN:VEVENT\r?\n/g, (m) => (random() < 0.4 ? "" : m));
    default: { // garbage lines between the lines
      const lines = base.split("\r\n");
      for (let n = 1 + pick(15); n > 0; n--) {
        const token = Array.from({ length: pick(30) }, () => POOL[pick(POOL.length)]).join("");
        lines.splice(pick(lines.length + 1), 0, token);
      }
      return lines.join("\r\n");
    }
  }
}

test("fuzz: 300 deterministic mutations never throw, stay well formed and match a plain line-by-line port", () => {
  const inner = (t) => t.replaceAll("\r\n", "\n").replaceAll("\n", "\r\n").replace(/^BEGIN:VCALENDAR\r\n/, "").replace(/END:VCALENDAR\r\n$/, "");
  const base = `BEGIN:VCALENDAR\r\n${inner(readFixture("superlig-sample.ics"))}${inner(readFixture("uefa-sample.ics"))}${inner(seasonIcs(30).text)}END:VCALENDAR\r\n`;

  // the unmutated sample is read as expected, by both
  const plain = parseIcs(base, { competition: "Süper Lig", uefa: false });
  assert.ok(plain.fixtures.length >= 30);
  assert.deepEqual(plain, referenceParse(base, "Süper Lig", false));

  const random = randomSource(0xC0FFEE);
  const stats = { readable: 0, skippedSome: 0, empty: 0 };
  for (let i = 0; i < 300; i++) {
    const kind = i % 12;
    const text = mutate(base, kind, random);
    const label = `mutation ${i} (kind ${kind})`;
    let result;
    assert.doesNotThrow(() => { result = parseIcs(text, { competition: "Süper Lig", uefa: i % 2 === 0 }); }, label);
    assertWellFormed(result, label);
    assert.deepEqual(result, referenceParse(text, "Süper Lig", i % 2 === 0), label);
    if (result.fixtures.length > 0) stats.readable++; else stats.empty++;
    if (result.skipped > 0) stats.skippedSome++;
  }
  // the mutations are harsh enough to matter and mild enough to leave something to read
  assert.ok(stats.readable >= 150, JSON.stringify(stats));
  assert.ok(stats.skippedSome >= 20, JSON.stringify(stats));
  assert.ok(stats.empty >= 1, JSON.stringify(stats));
});

test("fuzz: random printable noise and every prefix of a sample never throw and match the plain port", () => {
  const sample = readFixture("uefa-sample.ics").replaceAll("\n", "\r\n");
  for (let cut = 0; cut <= sample.length; cut += 7) {
    const text = sample.slice(0, cut);
    const result = parseIcs(text, { competition: null, uefa: false });
    assertWellFormed(result, `prefix ${cut}`);
    assert.deepEqual(result, referenceParse(text, null, false), `prefix ${cut}`);
  }
  const random = randomSource(12345);
  for (let i = 0; i < 100; i++) {
    const text = Array.from({ length: 200 }, () => POOL.concat(["BEGIN:VEVENT\n", "END:VEVENT\n", "SUMMARY:A - B\n", "DTSTART:20261218T170000Z\n", "UID:x\n", "\r\n", " \n"])[Math.floor(random() * (POOL.length + 7))]).join("");
    const result = parseIcs(text, { competition: null, uefa: false });
    assertWellFormed(result, `noise ${i}`);
    assert.deepEqual(result, referenceParse(text, null, false), `noise ${i}`);
  }
});

test("awkward lines (quotes, semicolons, colons first, long names) give the same answer as the plain port", () => {
  // the parser reads the common line shape with native searches and everything else character by character: both ways must agree
  const tail = ["UID:end", "DTSTART:20261218T170000Z", "SUMMARY:Home - Away"];
  const cases = {
    "quotes after the colon": ["BEGIN:VEVENT", "DESCRIPTION:He said \"hi: there\"", "X-Q:\"", ...tail, "END:VEVENT"],
    "a quote on an earlier line, then plain lines": ["X-FOO;BAR=\"a;b:c\":v", "BEGIN:VEVENT", ...tail, "END:VEVENT", "BEGIN:VEVENT", "UID:two", "DTSTART:20261219T170000Z", "SUMMARY:C - D", "END:VEVENT"],
    "colon first on a line": [":x", "BEGIN:VEVENT", ":UID:ignored", ...tail, ":SUMMARY:Wrong - Name", "END:VEVENT"],
    "semicolon first on a line": [";x:y", "BEGIN:VEVENT", ";UID:ignored", ...tail, "END:VEVENT"],
    "parameters and many semicolons": ["BEGIN:VEVENT", "UID;X=1:withparam", "DTSTART;;;;;:20261218T170000Z", "SUMMARY;LANGUAGE=tr:Home - Away", "END:VEVENT"],
    "a quoted colon in the parameter of a wanted property": ["BEGIN:VEVENT", "UID:q", "DTSTART;X=\"a:b\":20261218T170000Z", "SUMMARY;ALT=\"x:y\":Home - Away", "END:VEVENT"],
    "an odd number of quotes before the colon": ["BEGIN:VEVENT", "UID:q", "DTSTART;X=\"a:20261218T170000Z", "SUMMARY:Home - Away", "END:VEVENT"],
    "quotes in a folded value": ["BEGIN:VEVENT", "DESCRIPTION:abc", " \"q\" \":\"", "\t;x", ...tail, "END:VEVENT"],
    "a long name that starts like a property": ["BEGIN:VEVENT", "DTSTARTXX:20300101T000000Z", "SUMMARYS:No - Way", "LOCATIONS:Nowhere", ...tail, "END:VEVENT"],
    "short and empty names": ["BEGIN:VEVENT", "A:b", "AB:c", ":d", "E:f", "EN:g", ...tail, "END:VEVENT"],
    "lower case with parameters": ["begin:vevent", "uid;x=1:low", "dtstart;value=date:20261222", "summary;x=\"a:b\":A - B", "location;x=1:Saha", "end:vevent"],
    "a space before the colon": ["BEGIN :VEVENT", "UID:x", "SUMMARY:A - B", "DTSTART:20261218T170000Z", "END :VEVENT"],
    "CR inside lines": ["BEGIN:VEVENT", "UID:x\ry", "DTSTART:20261218T170000Z\r", "SUMMARY:A - B", "END:VEVENT"],
    "no colon anywhere": ["BEGIN", "VEVENT", "UID", "SUMMARY", "END"],
    "text after the last line break": ["BEGIN:VEVENT", ...tail, "END:VEVENT\r\nBEGIN:VEVENT\r\nUID:last\r\nDTSTART:20261220T170000Z\r\nSUMMARY:E - F\r\nEND:VEVENT"],
  };
  for (const [name, lines] of Object.entries(cases)) {
    for (const eol of ["\n", "\r\n"]) {
      const text = lines.join(eol) + eol;
      const parsed = parseIcs(text, { competition: "x", uefa: false });
      assertWellFormed(parsed, name);
      assert.deepEqual(parsed, referenceParse(text, "x", false), name);
    }
  }
  const read = (name) => parseIcs(`${cases[name].join("\n")}\n`, { competition: null, uefa: false });
  assert.deepEqual(ids(read("quotes after the colon").fixtures), ["end"]);
  assert.deepEqual(ids(read("a quote on an earlier line, then plain lines").fixtures), ["end", "two"]);
  assert.deepEqual(ids(read("colon first on a line").fixtures), ["end"]);
  assert.deepEqual(ids(read("parameters and many semicolons").fixtures), ["withparam"]);
  assert.deepEqual(ids(read("a quoted colon in the parameter of a wanted property").fixtures), ["q"]);
  assert.deepEqual(read("an odd number of quotes before the colon"), { fixtures: [], skipped: 1 });
  assert.deepEqual(ids(read("quotes in a folded value").fixtures), ["end"]);
  assert.deepEqual(ids(read("a long name that starts like a property").fixtures), ["end"]);
  assert.deepEqual(ids(read("lower case with parameters").fixtures), ["low"]);
  assert.deepEqual(read("a space before the colon"), { fixtures: [], skipped: 0 });
  assert.deepEqual(read("no colon anywhere"), { fixtures: [], skipped: 0 });
});
