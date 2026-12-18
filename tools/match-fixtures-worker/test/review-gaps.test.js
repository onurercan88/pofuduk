// Tests that close the gaps a mutation review found: behaviour that was true but that no test pinned down.
import test from "node:test";
import assert from "node:assert/strict";
import { handleRequest } from "../src/index.js";
import { refresh } from "../src/refresh.js";
import {
  ICS_FILES, ODDS_SPORTS, SourceError, DEFAULT_PARSERS, safeMessage, enabledSources,
} from "../src/sources.js";
import { parseOddsEvents } from "../src/odds.js";
import { parseIcs } from "../src/ics.js";
import { createClubIndex } from "../src/clubs.js";
import { daysInMonth, isValidDate, parseDateOnly, parseInstant } from "../src/dates.js";
import {
  KEY, NOW, ODDS_ENV, at, catalogOf, clubIndex, fakeFetch, fakeKv, fakeParsers, sourceFetch, statusResponse,
} from "./core-support.js";

const SPORT_KEYS = ODDS_SPORTS.map((s) => s.key);
const ICS_KEYS = ICS_FILES.map((f) => f.key);

// ---------------------------------------------------------------------------------------------------------------------
// competition labels and the uefa flag (the kick-off rule of the apps depends on it)
// ---------------------------------------------------------------------------------------------------------------------

test("the competition table: label and uefa flag of every Odds API sport and fixtur.es file", () => {
  assert.deepEqual(ODDS_SPORTS.map((s) => [s.key, s.competition, s.uefa]), [
    ["soccer_turkey_super_league", "Süper Lig", false],
    ["soccer_uefa_champs_league", "UEFA Şampiyonlar Ligi", true],
    ["soccer_uefa_europa_league", "UEFA Avrupa Ligi", true],
    ["soccer_uefa_europa_conference_league", "UEFA Konferans Ligi", true],
  ]);
  assert.deepEqual(ICS_FILES.map((f) => [f.key, f.competition, f.uefa]), [
    ["superlig", "Süper Lig", false],
    ["turkish-cup", "Türkiye Kupası", false],
    ["champions-league", "UEFA Şampiyonlar Ligi", true],
    ["europa-league", "UEFA Avrupa Ligi", true],
    ["uefa-conference-league", "UEFA Konferans Ligi", true],
  ]);
});

test("each unit's label and flag reach the stored fixtures (all sports, all files)", async () => {
  const teams = [["Fenerbahçe", "Galatasaray"], ["Beşiktaş", "Kasımpaşa"], ["Trabzonspor", "Ankaragücü"]];
  const event = (n, day) => ({ home: teams[n % 3][0], away: teams[n % 3][1], kickoffUtc: `2026-12-${day}T17:00:00Z` });
  const kv = fakeKv();
  // Different days so the units' matches never merge into one.
  const odds = Object.fromEntries(SPORT_KEYS.map((key, i) => [key, [event(0, 20 + i)]]));
  const ics = Object.fromEntries(ICS_KEYS.map((key, i) => [key, [event(1, 20 + i)]]));
  await refresh({
    env: { ...ODDS_ENV, FIXTURES_ICS: "on" }, kv, fetch: sourceFetch({ odds, ics }), now: NOW, clubIndex, parsers: fakeParsers,
  });
  const byCompetition = new Map();
  for (const m of kv.state().matches) byCompetition.set(`${m.competition}|${m.home}`, m.uefa);
  for (const sport of ODDS_SPORTS) assert.equal(byCompetition.get(`${sport.competition}|Fenerbahçe`), sport.uefa, sport.key);
  for (const file of ICS_FILES) assert.equal(byCompetition.get(`${file.competition}|Beşiktaş`), file.uefa, file.key);
});

test("the real parsers carry the flag and the label: Odds API events and an ICS feed of the Conference League", () => {
  const sport = ODDS_SPORTS.find((s) => s.key === "soccer_uefa_europa_conference_league");
  const events = [{ id: "e1", commence_time: "2026-12-20T17:45:00Z", home_team: "Fenerbahçe", away_team: "Rapid Wien" }];
  const odds = parseOddsEvents(events, { competition: sport.competition, uefa: sport.uefa });
  assert.equal(odds.fixtures[0].uefa, true);
  assert.equal(odds.fixtures[0].competition, "UEFA Konferans Ligi");
  assert.equal(parseOddsEvents(events, { competition: "Süper Lig", uefa: false }).fixtures[0].uefa, false);
  assert.equal(parseOddsEvents(events, { competition: "Süper Lig" }).fixtures[0].uefa, false);

  const file = ICS_FILES.find((f) => f.key === "uefa-conference-league");
  const ics = [
    "BEGIN:VCALENDAR", "VERSION:2.0", "BEGIN:VEVENT", "UID:abc@fixtur.es", "DTSTART:20261220T174500Z",
    "SUMMARY:Fenerbahçe - Rapid Wien", "LOCATION:Ülker Stadyumu", "END:VEVENT", "END:VCALENDAR", "",
  ].join("\r\n");
  const parsed = parseIcs(ics, { competition: file.competition, uefa: file.uefa });
  assert.equal(parsed.fixtures.length, 1);
  assert.equal(parsed.fixtures[0].uefa, true);
  assert.equal(parsed.fixtures[0].competition, "UEFA Konferans Ligi");
  assert.equal(parseIcs(ics, { competition: "Süper Lig", uefa: false }).fixtures[0].uefa, false);
  assert.equal(DEFAULT_PARSERS.parseIcs, parseIcs);
  assert.equal(DEFAULT_PARSERS.parseOddsEvents, parseOddsEvents);
});

// ---------------------------------------------------------------------------------------------------------------------
// error phrases and the all-failed rule
// ---------------------------------------------------------------------------------------------------------------------

test("safeMessage: only a SourceError's own text is passed on; anything else is a fixed phrase", () => {
  assert.equal(safeMessage(new SourceError("HTTP 429")), "HTTP 429");
  for (const other of [new Error(`boom ${KEY}`), new TypeError("x"), "text", null, undefined, 42, { message: "HTTP 500" }]) {
    assert.equal(safeMessage(other), "unexpected error");
  }
  assert.equal(enabledSources({}).oddsApi, false);
});

test("a parser that throws is recorded as a fixed 'invalid response' phrase, never its own text", async () => {
  const kv = fakeKv();
  const parsers = { ...fakeParsers, parseOddsEvents: () => { throw new Error(`secret ${KEY} http://x/?apiKey=${KEY}`); } };
  await assert.rejects(
    refresh({ env: ODDS_ENV, kv, fetch: sourceFetch({ odds: {} }), now: NOW, clubIndex, parsers }),
    (error) => {
      assert.match(error.message, /invalid response/);
      assert.equal(error.message.includes(KEY), false);
      assert.equal(error.message.includes("secret"), false);
      return true;
    },
  );
  assert.equal(kv.puts.length, 0);
});

test("all-failed: carried-over fixtures of ONE source are enough to write, even when the other source has nothing at all", async () => {
  const kv = fakeKv();
  const E = (home, away, kickoffUtc) => ({ home, away, kickoffUtc });
  const T0 = at("2026-12-17T22:00:00Z");
  await refresh({
    env: ODDS_ENV, kv, now: T0, clubIndex, parsers: fakeParsers,
    fetch: sourceFetch({ odds: { soccer_turkey_super_league: [E("Fenerbahçe", "Galatasaray", "2026-12-19T17:00:00Z")] } }),
  });
  assert.equal(kv.puts.length, 1);
  // Two hours later: both sources enabled, both fail; the Odds API has a carried fixture, fixtur.es has never had any.
  const failing = sourceFetch({
    odds: Object.fromEntries(SPORT_KEYS.map((key) => [key, () => statusResponse(500, { "x-requests-last": "0" })])),
    ics: Object.fromEntries(ICS_KEYS.map((key) => [key, () => statusResponse(503)])),
  });
  const result = await refresh({
    env: { ...ODDS_ENV, FIXTURES_ICS: "on" }, kv, now: at("2026-12-18T00:00:00Z"), clubIndex, parsers: fakeParsers, fetch: failing,
  });
  assert.equal(result.status, "ok");
  assert.equal(kv.puts.length, 2);
  assert.deepEqual(kv.state().matches.map((m) => m.home), ["Fenerbahçe"]);
});

test("header mode (ODDS_API_AUTH = header): a failing run leaks the key nowhere either", async (t) => {
  const kv = fakeKv();
  const leaky = fakeFetch(async (url, init) => {
    throw new Error(`fetch failed for ${url} with ${JSON.stringify(init.headers)} ${KEY}`);
  });
  const lines = [];
  t.mock.method(console, "log", (...args) => lines.push(args.join(" ")));
  t.mock.method(console, "warn", (...args) => lines.push(args.join(" ")));
  t.mock.method(console, "error", (...args) => lines.push(args.join(" ")));
  await assert.rejects(
    refresh({ env: { ...ODDS_ENV, ODDS_API_AUTH: "header" }, kv, fetch: leaky, now: NOW, clubIndex, parsers: fakeParsers }),
    (error) => {
      assert.equal(error.message.includes(KEY), false);
      assert.equal(String(error.stack).includes(KEY), false);
      return true;
    },
  );
  assert.equal(JSON.stringify([...kv.data.values(), lines]).includes(KEY), false);
  assert.equal(leaky.calls.length, SPORT_KEYS.length);
  for (const call of leaky.calls) assert.equal(call.url.includes(KEY), false);
});

// ---------------------------------------------------------------------------------------------------------------------
// the answer is text the apps' decoders accept
// ---------------------------------------------------------------------------------------------------------------------

test("GET /next: a lone surrogate in a name is answered as U+FFFD (Swift's JSONDecoder refuses the escape)", async () => {
  const stored = { id: "x\uD800y", competition: "Lig\uDC00", uefa: false, home: "Fener\uD83D", away: "Gala", kickoffUtc: "2026-12-19T17:00:00Z", dateOnly: null, venueName: "Park\uDE00", finished: false, homeId: "Q1", awayId: "Q2" };
  const kv = fakeKv({ "state:v1": JSON.stringify({ version: 1, generatedAt: "2026-12-18T06:00:00Z", windowDays: 45, matches: [stored], sources: {}, unmatched: [], dropped: 0 }) });
  const response = await handleRequest(new Request("https://example.test/next?club=Q1"), { FIXTURES: kv }, { now: NOW, clubIndex });
  const text = await response.text();
  assert.equal(/\\ud[89a-f][0-9a-f]{2}/i.test(text), false, "no surrogate escape left in the JSON text");
  const match = JSON.parse(text).match;
  assert.equal(match.id, "x\uFFFDy");
  assert.equal(match.competition, "Lig\uFFFD");
  assert.equal(match.home, "Fener\uFFFD");
  assert.equal(match.venueName, "Park\uFFFD");
  assert.equal(match.away, "Gala");
  // a pair (an emoji) is kept
  const emoji = { ...stored, id: "e", home: "Fener ⚽ \uD83D\uDE00", competition: null, venueName: null };
  const kv2 = fakeKv({ "state:v1": JSON.stringify({ version: 1, generatedAt: "2026-12-18T06:00:00Z", windowDays: 45, matches: [emoji], sources: {}, unmatched: [], dropped: 0 }) });
  const second = await (await handleRequest(new Request("https://example.test/next?club=Q1"), { FIXTURES: kv2 }, { now: NOW, clubIndex })).json();
  assert.equal(second.match.home, "Fener ⚽ \uD83D\uDE00");
});

// ---------------------------------------------------------------------------------------------------------------------
// dates
// ---------------------------------------------------------------------------------------------------------------------

test("dates: the 31st of a 30-day month is no date; offsets with minutes are read", () => {
  for (const month of [4, 6, 9, 11]) {
    assert.equal(daysInMonth(2026, month), 30, `month ${month}`);
    assert.equal(isValidDate(2026, month, 30), true);
    assert.equal(isValidDate(2026, month, 31), false);
    assert.equal(parseDateOnly(`2026-${String(month).padStart(2, "0")}-31`), null);
    assert.equal(parseInstant(`2026-${String(month).padStart(2, "0")}-31T10:00:00Z`), null);
  }
  for (const month of [1, 3, 5, 7, 8, 10, 12]) assert.equal(isValidDate(2026, month, 31), true, `month ${month}`);
  assert.equal(parseInstant("2026-12-18T22:30:00+05:30"), 1797613200); // 17:00 UTC
  assert.equal(parseInstant("2026-12-18T22:30:00+0530"), 1797613200);
  assert.equal(parseInstant("2026-12-18T11:30:00-05:30"), 1797613200);
  assert.equal(parseInstant("2026-12-18T22:30:00+05:60"), null);
});

// ---------------------------------------------------------------------------------------------------------------------
// club names
// ---------------------------------------------------------------------------------------------------------------------

test("a prefix must be the START of the club's name: the middle or the end of a name never matches", () => {
  const index = createClubIndex(catalogOf([["A", "Fenerbahçe"], ["B", "Galatasaray"]]));
  assert.equal(index.match("Fenerb"), "A");
  assert.equal(index.match("nerbahce"), null);
  assert.equal(index.match("tasaray"), null);
  assert.equal(index.match("alatasaray"), null);
  assert.equal(index.lookup("Galata").approximate, true);
});

test("the length counts characters, not UTF-16 units (astral characters)", () => {
  const index = createClubIndex(catalogOf([["X", "日本代表チーム"], ["Y", "𝒜𝒷𝒸𝒹 Club"]]));
  // 𝒜𝒷𝒸 are three characters (six UTF-16 units): too short for a prefix; four characters are enough.
  assert.equal(index.match("𝒜𝒷𝒸"), null);
  assert.deepEqual(index.lookup("𝒜𝒷𝒸𝒹"), { id: "Y", approximate: true });
});
