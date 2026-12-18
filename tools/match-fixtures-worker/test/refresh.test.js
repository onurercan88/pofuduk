import test from "node:test";
import assert from "node:assert/strict";
import { DEFAULT_WINDOW_DAYS, MAX_UNMATCHED, UNCONFIGURED_LINE, capNames, parseWindowDays, refresh } from "../src/refresh.js";
import {
  FETCH_TIMEOUT_MS, ICS_FILES, MAX_ICS_BODY_BYTES, MAX_ODDS_BODY_BYTES, ODDS_SPORTS, QUOTA_GUARD_ERROR, QUOTA_STOPPED_ERROR, USER_AGENT, enabledSources,
} from "../src/sources.js";
import {
  KEY, NOW, ODDS_ENV, at, captureLog, clubIndex, fakeFetch, fakeKv, fakeParsers, jsonResponse, sourceFetch, statusResponse, textResponse,
} from "./core-support.js";

const DAY_MS = 24 * 3600 * 1000;
const E = (home, away, kickoffUtc, extra = {}) => ({ home, away, kickoffUtc, ...extra });
const FENER_GALA = E("Fenerbahçe", "Galatasaray", "2026-12-19T17:00:00Z");
const BJK_KSM = E("Beşiktaş", "Kasımpaşa", "2026-12-20T17:00:00Z");
const TS_ANK = E("Trabzonspor", "Ankaragücü", "2026-12-30T20:00:00Z");

const SPORT_KEYS = ODDS_SPORTS.map((s) => s.key);
const ICS_KEYS = ICS_FILES.map((f) => f.key);

/** One refresh run with the fakes; `kv` and `now` can be given. */
function run({ env = ODDS_ENV, kv = fakeKv(), fetch, now = NOW, parsers = fakeParsers } = {}) {
  return refresh({ env, kv, fetch, now, clubIndex, parsers });
}

/** The Odds API answers of one run: sport key -> events. */
const odds = (table) => sourceFetch({ odds: table });
/** A fresh KV holding the same data as `kv`. */
const copyOf = (kv) => fakeKv(Object.fromEntries(kv.data));
const fail = (status, headers = {}) => () => statusResponse(status, { "x-requests-last": "0", ...headers });

// ---------------------------------------------------------------------------------------------------------------------
// settings
// ---------------------------------------------------------------------------------------------------------------------

test("parseWindowDays: an integer 1..120, else 45", () => {
  assert.equal(DEFAULT_WINDOW_DAYS, 45);
  for (const [input, expected] of [
    ["45", 45], ["1", 1], ["120", 120], [" 30 ", 30], [30, 30], ["007", 7],
    ["0", 45], ["121", 45], ["-5", 45], ["4.5", 45], ["abc", 45], ["", 45], ["  ", 45], [undefined, 45], [null, 45], [45.5, 45],
    [{}, 45], ["1e2", 45], ["12345", 45], [0, 45], [121, 45], [true, 45],
  ]) assert.equal(parseWindowDays(input), expected, JSON.stringify(input));
});

test("capNames: distinct, sorted, at most 50", () => {
  assert.deepEqual(capNames(["b", "a", "b", "C"]), ["C", "a", "b"]);
  const many = Array.from({ length: 80 }, (_, i) => `Team ${String(79 - i).padStart(2, "0")}`);
  const capped = capNames([...many, ...many]);
  assert.equal(capped.length, MAX_UNMATCHED);
  assert.equal(capped[0], "Team 00");
  assert.equal(capped[49], "Team 49");
});

test("sources are switched on by the key and by FIXTURES_ICS = on, nothing else", () => {
  assert.deepEqual(enabledSources({ ODDS_API_KEY: "k" }), { oddsApi: true, fixturEs: false });
  assert.deepEqual(enabledSources({ FIXTURES_ICS: "on" }), { oddsApi: false, fixturEs: true });
  for (const env of [{}, { ODDS_API_KEY: "" }, { ODDS_API_KEY: "   " }, { ODDS_API_KEY: 5 }, { ODDS_API_KEY: null }, null, undefined]) {
    assert.equal(enabledSources(env).oddsApi, false, JSON.stringify(env));
  }
  for (const value of ["off", "ON", "On", "true", "1", "yes", "", " on", undefined, true]) {
    assert.equal(enabledSources({ FIXTURES_ICS: value }).fixturEs, false, JSON.stringify(value));
  }
});

// ---------------------------------------------------------------------------------------------------------------------
// nothing to do
// ---------------------------------------------------------------------------------------------------------------------

test("no source enabled: nothing fetched, read or written, one fixed log line, no error", async (t) => {
  for (const env of [{}, { ODDS_API_KEY: "" }, { ODDS_API_KEY: "  " }, { FIXTURES_ICS: "off" }, { FIXTURES_ICS: "ON" }, { WINDOW_DAYS: "10" }]) {
    const kv = fakeKv();
    const fetch = fakeFetch(() => { throw new Error("no request expected"); });
    let result;
    const lines = await captureLog(t, async () => { result = await run({ env, kv, fetch }); });
    assert.deepEqual(result, { status: "unconfigured" });
    assert.deepEqual(lines, [UNCONFIGURED_LINE], JSON.stringify(env));
    assert.equal(fetch.calls.length, 0);
    assert.equal(kv.gets.length, 0);
    assert.equal(kv.puts.length, 0);
    t.mock.restoreAll();
  }
});

// ---------------------------------------------------------------------------------------------------------------------
// the Odds API
// ---------------------------------------------------------------------------------------------------------------------

test("Odds API only: four sports one after the other, one state written, fixtur.es untouched", async () => {
  const fetch = odds({
    soccer_turkey_super_league: [FENER_GALA, BJK_KSM],
    soccer_uefa_champs_league: [TS_ANK],
  });
  const kv = fakeKv();
  const result = await run({ kv, fetch });

  assert.deepEqual(result, { status: "ok", matches: 3 });
  assert.equal(fetch.calls.length, 4);
  assert.deepEqual(fetch.calls.map((c) => c.url), SPORT_KEYS.map((key) =>
    `https://api.the-odds-api.com/v4/sports/${key}/events?apiKey=${KEY}&dateFormat=iso`));
  for (const call of fetch.calls) {
    assert.deepEqual(call.init.headers, { "User-Agent": "match-fixtures-worker/1.0", Accept: "application/json" });
    assert.equal(call.init.method, "GET");
    assert.equal(call.init.cache, "no-store");
    assert.equal(call.init.redirect, "manual");
    assert.ok(call.init.signal instanceof AbortSignal);
  }
  assert.equal(FETCH_TIMEOUT_MS, 20000);

  assert.equal(kv.puts.length, 1);
  assert.equal(kv.puts[0].key, "state:v1");
  assert.deepEqual(kv.puts[0].options, { expirationTtl: 14 * 24 * 3600 });
  const state = kv.state();
  assert.equal(state.version, 1);
  assert.equal(state.generatedAt, "2026-12-18T10:00:00Z");
  assert.equal(state.windowDays, 45);
  assert.equal(state.dropped, 0);
  assert.deepEqual(state.unmatched, []);
  assert.deepEqual(state.matches.map((m) => [m.home, m.away, m.competition, m.uefa, m.homeId, m.awayId, m.finished]), [
    ["Fenerbahçe", "Galatasaray", "Süper Lig", false, "Q1", "Q2", false],
    ["Beşiktaş", "Kasımpaşa", "Süper Lig", false, "Q3", "Q4", false],
    ["Trabzonspor", "Ankaragücü", "UEFA Şampiyonlar Ligi", true, "Q5", "Q6", false],
  ]);
  assert.deepEqual(Object.keys(state.sources), ["oddsApi"]);
  const source = state.sources.oddsApi;
  assert.equal(source.ok, true);
  assert.equal(source.fetchedAt, "2026-12-18T10:00:00Z");
  assert.equal(source.count, 3);
  assert.equal(source.skipped, 0);
  assert.equal(source.error, null);
  assert.deepEqual(source.validators, {});
  assert.equal(source.fixtures.length, 3);
  assert.deepEqual(Object.keys(source.units), SPORT_KEYS);
  assert.equal(source.units.soccer_turkey_super_league.count, 2);
  assert.equal(source.units.soccer_uefa_europa_league.count, 0);
  assert.equal(source.units.soccer_uefa_europa_league.ok, true);
});

test("the Odds API request: the key is URL-encoded in the query by default; the header form is optional", async () => {
  const key = "a b&c=d/é";
  const query = odds({});
  await run({ env: { ODDS_API_KEY: ` ${key} ` }, fetch: query });
  assert.ok(query.calls[0].url.endsWith(`/events?apiKey=${encodeURIComponent(key)}&dateFormat=iso`), query.calls[0].url);
  assert.equal(query.calls[0].init.headers["x-api-key"], undefined);

  const header = odds({});
  await run({ env: { ODDS_API_KEY: KEY, ODDS_API_AUTH: "header" }, fetch: header });
  for (const call of header.calls) {
    assert.equal(call.url.includes("apiKey"), false);
    assert.equal(call.url.includes(KEY), false);
    assert.ok(call.url.endsWith("/events?dateFormat=iso"));
    assert.equal(call.init.headers["x-api-key"], KEY);
  }
  const other = odds({});
  await run({ env: { ODDS_API_KEY: KEY, ODDS_API_AUTH: "anything else" }, fetch: other });
  assert.ok(other.calls[0].url.includes(`apiKey=${KEY}`));
});

test("outgoing requests carry the generic User-Agent and nothing that names the project or its owner", async () => {
  const fetch = sourceFetch();
  await run({ env: { ...ODDS_ENV, FIXTURES_ICS: "on" }, fetch });
  assert.equal(fetch.calls.length, 4 + 5);
  assert.equal(USER_AGENT, "match-fixtures-worker/1.0");
  for (const call of fetch.calls) {
    assert.equal(call.init.headers["User-Agent"], "match-fixtures-worker/1.0");
    assert.doesNotMatch(JSON.stringify(call.init), /pofuduk|onurer|weathertalking|@|cookie|authorization/i);
    assert.doesNotMatch(call.url.replace(KEY, ""), /pofuduk|onurer|weathertalking|@/i);
  }
});

test("a fixture the parser could not use is counted as skipped", async () => {
  const parsers = {
    ...fakeParsers,
    parseOddsEvents: (value, options) => {
      const out = fakeParsers.parseOddsEvents(value, options);
      return { fixtures: [...out.fixtures, null, { id: 5 }, { id: "x", home: "A", away: "B" }], skipped: out.skipped };
    },
  };
  const kv = fakeKv();
  await run({ kv, parsers, fetch: odds({ soccer_turkey_super_league: [FENER_GALA, { bad: true }] }) });
  const source = kv.state().sources.oddsApi;
  assert.equal(source.units.soccer_turkey_super_league.skipped, 1 + 3 + 0); // one bad event, three unusable results
  assert.equal(source.count, 1);
  assert.ok(source.skipped >= 4);
});

// ---------------------------------------------------------------------------------------------------------------------
// window, finished, club resolution
// ---------------------------------------------------------------------------------------------------------------------

const day = (offsetMs) => new Date(NOW.getTime() + offsetMs).toISOString().replace(".000Z", "Z");

test("only fixtures from 24 hours ago to the window's end are kept; finished ones never", async () => {
  const kv = fakeKv();
  const events = [
    E("Fenerbahçe", "Galatasaray", day(-24 * 3600 * 1000), { id: "edge-in" }),
    E("Fenerbahçe", "Galatasaray", day(-24 * 3600 * 1000 - 1000), { id: "edge-out" }),
    E("Beşiktaş", "Kasımpaşa", day(10 * DAY_MS), { id: "end-in" }),
    E("Beşiktaş", "Kasımpaşa", day(10 * DAY_MS + 1000), { id: "end-out" }),
    E("Trabzonspor", "Ankaragücü", day(2 * DAY_MS), { id: "done", finished: true }),
    E("Trabzonspor", "Ankaragücü", "2026-12-17", { id: "day-in", kickoffUtc: undefined, dateOnly: "2026-12-17" }),
    E("Trabzonspor", "Ankaragücü", "2026-12-16", { id: "day-out", kickoffUtc: undefined, dateOnly: "2026-12-16" }),
  ];
  await run({ env: { ...ODDS_ENV, WINDOW_DAYS: "10" }, kv, fetch: odds({ soccer_turkey_super_league: events }) });
  const state = kv.state();
  assert.equal(state.windowDays, 10);
  assert.deepEqual(state.matches.map((m) => m.id).sort(), ["day-in", "edge-in", "end-in"]);
  assert.equal(state.dropped, 0); // out-of-window and finished fixtures are not "dropped" (that count is for unknown clubs)
});

test("an invalid WINDOW_DAYS means 45", async () => {
  for (const value of ["abc", "0", "121", "", "4.5", undefined]) {
    const kv = fakeKv();
    const events = [E("Fenerbahçe", "Galatasaray", day(44 * DAY_MS), { id: "in" }), E("Fenerbahçe", "Galatasaray", day(46 * DAY_MS), { id: "out" })];
    await run({ env: { ...ODDS_ENV, WINDOW_DAYS: value }, kv, fetch: odds({ soccer_turkey_super_league: events }) });
    assert.equal(kv.state().windowDays, 45, String(value));
    assert.deepEqual(kv.state().matches.map((m) => m.id), ["in"], String(value));
  }
});

test("teams are resolved through the catalog; a fixture of two unknown teams is dropped and counted", async () => {
  const kv = fakeKv();
  const events = [
    E("Fenerbahce SK", "Galatasaray A.Ş.", "2026-12-19T17:00:00Z"),
    E("Fenerbahçe", "Foo United", "2026-12-20T17:00:00Z"),
    E("Bar Town", "Galatasaray", "2026-12-21T17:00:00Z"),
    E("Foo United", "Bar Town", "2026-12-22T17:00:00Z"),
    E("Foo United", "Baz Rovers", "2026-12-23T17:00:00Z"),
  ];
  await run({ kv, fetch: odds({ soccer_turkey_super_league: events }) });
  const state = kv.state();
  assert.deepEqual(state.matches.map((m) => [m.home, m.homeId, m.away, m.awayId]), [
    ["Fenerbahce SK", "Q1", "Galatasaray A.Ş.", "Q2"],
    ["Fenerbahçe", "Q1", "Foo United", null],
    ["Bar Town", null, "Galatasaray", "Q2"],
  ]);
  assert.equal(state.dropped, 2);
  assert.deepEqual(state.unmatched, ["Bar Town", "Baz Rovers", "Foo United"]);
  assert.equal(state.sources.oddsApi.units.soccer_turkey_super_league.dropped, 2);
});

test("unmatched names: distinct, sorted, at most 50", async () => {
  const kv = fakeKv();
  const events = Array.from({ length: 60 }, (_, i) => E(`Team ${String(59 - i).padStart(2, "0")}`, "Fenerbahçe", "2026-12-19T17:00:00Z", { id: `e${i}` }));
  await run({ kv, fetch: odds({ soccer_turkey_super_league: events }) });
  const { unmatched, matches } = kv.state();
  assert.equal(matches.length, 60);
  assert.equal(unmatched.length, 50);
  assert.equal(unmatched[0], "Team 00");
  assert.deepEqual(unmatched, [...unmatched].sort());
});

test("the club of a fixture resolves once per name per run", async () => {
  let lookups = 0;
  const counting = { match: (name) => { lookups += 1; return clubIndex.match(name); } };
  const events = Array.from({ length: 20 }, (_, i) => E("Fenerbahçe", "Galatasaray", day((i + 1) * 3600 * 1000), { id: `e${i}` }));
  await refresh({ env: ODDS_ENV, kv: fakeKv(), fetch: odds({ soccer_turkey_super_league: events }), now: NOW, clubIndex: counting, parsers: fakeParsers });
  assert.equal(lookups, 2);
});

// ---------------------------------------------------------------------------------------------------------------------
// both sources: merge
// ---------------------------------------------------------------------------------------------------------------------

test("fixtur.es is asked only with FIXTURES_ICS = on, file by file, in order", async () => {
  const fetch = sourceFetch({
    ics: {
      superlig: [{ ...FENER_GALA, venueName: "Şükrü Saracoğlu" }],
      "turkish-cup": [BJK_KSM],
      "champions-league": [TS_ANK],
    },
  });
  const kv = fakeKv();
  await run({ env: { FIXTURES_ICS: "on" }, kv, fetch });
  assert.deepEqual(fetch.calls.map((c) => c.url), ICS_KEYS.map((key) => `https://ics.fixtur.es/v2/league/${key}.ics`));
  const state = kv.state();
  assert.deepEqual(Object.keys(state.sources), ["fixturEs"]);
  assert.deepEqual(state.matches.map((m) => [m.competition, m.uefa, m.venueName]), [
    ["Süper Lig", false, "Şükrü Saracoğlu"],
    ["Türkiye Kupası", false, null],
    ["UEFA Şampiyonlar Ligi", true, null],
  ]);
  assert.deepEqual(Object.keys(state.sources.fixturEs.units), ICS_KEYS);
});

test("both sources: the same match is merged, the real kick-off and the venue are kept", async () => {
  const fetch = sourceFetch({
    odds: { soccer_turkey_super_league: [{ home: "Fenerbahçe", away: "Galatasaray", dateOnly: "2026-12-19", id: "odds:1" }] },
    ics: { superlig: [{ ...FENER_GALA, id: "uid-1", venueName: "Kadıköy" }] },
  });
  const kv = fakeKv();
  const result = await run({ env: { ...ODDS_ENV, FIXTURES_ICS: "on" }, kv, fetch });
  assert.equal(result.matches, 1);
  const [match] = kv.state().matches;
  assert.equal(match.id, "uid-1");
  assert.equal(match.kickoffUtc, "2026-12-19T17:00:00Z");
  assert.equal(match.dateOnly, null);
  assert.equal(match.venueName, "Kadıköy");
  assert.deepEqual(Object.keys(kv.state().sources), ["oddsApi", "fixturEs"]);
  assert.equal(kv.state().sources.oddsApi.count, 1);
  assert.equal(kv.state().sources.fixturEs.count, 1);
});

test("a tie between the sources goes to the Odds API", async () => {
  const fetch = sourceFetch({
    odds: { soccer_turkey_super_league: [{ ...FENER_GALA, id: "odds:1" }] },
    ics: { superlig: [{ ...FENER_GALA, id: "uid-1" }] },
  });
  const kv = fakeKv();
  await run({ env: { ...ODDS_ENV, FIXTURES_ICS: "on" }, kv, fetch });
  assert.deepEqual(kv.state().matches.map((m) => m.id), ["odds:1"]);
});

test("running twice with the same input writes the same state", async () => {
  const fetch = () => sourceFetch({ odds: { soccer_turkey_super_league: [FENER_GALA, BJK_KSM] } });
  const first = fakeKv();
  const second = fakeKv();
  await run({ kv: first, fetch: fetch() });
  await run({ kv: second, fetch: fetch() });
  assert.equal(first.puts[0].value, second.puts[0].value);
  await run({ kv: first, fetch: fetch() }); // with its own result as the previous state
  assert.equal(first.puts[1].value, first.puts[0].value);
});

// ---------------------------------------------------------------------------------------------------------------------
// failures and carry-over
// ---------------------------------------------------------------------------------------------------------------------

const T0 = at("2026-12-17T22:00:00Z");

/** A KV with the state of a first, fully successful Odds run at T0. */
async function afterFirstRun() {
  const kv = fakeKv();
  await run({
    kv, now: T0,
    fetch: odds({ soccer_turkey_super_league: [FENER_GALA], soccer_uefa_champs_league: [TS_ANK] }),
  });
  return kv;
}

test("a failed sport keeps its previous fixtures; the other sports are replaced", async () => {
  const kv = await afterFirstRun();
  const fetch = odds({ soccer_turkey_super_league: [BJK_KSM], soccer_uefa_champs_league: fail(429) });
  const result = await run({ kv, fetch });
  assert.equal(result.status, "ok");
  assert.equal(kv.puts.length, 2);
  const state = kv.state();
  assert.deepEqual(state.matches.map((m) => [m.home, m.competition]), [["Beşiktaş", "Süper Lig"], ["Trabzonspor", "UEFA Şampiyonlar Ligi"]]);
  const source = state.sources.oddsApi;
  assert.equal(source.ok, false);
  assert.equal(source.error, "HTTP 429 (soccer_uefa_champs_league)");
  assert.equal(source.fetchedAt, "2026-12-18T10:00:00Z"); // another sport did succeed
  assert.deepEqual(source.units.soccer_uefa_champs_league, {
    ok: false, fetchedAt: "2026-12-17T22:00:00Z", count: 1, skipped: 0, error: "HTTP 429", dropped: 0, unmatched: [],
  });
  assert.equal(source.units.soccer_turkey_super_league.ok, true);
  assert.equal(source.units.soccer_turkey_super_league.fetchedAt, "2026-12-18T10:00:00Z");
});

test("carry-over lasts 3 days after the last good fetch, to the second", async () => {
  const kv = await afterFirstRun();
  const failing = () => odds({ soccer_turkey_super_league: [BJK_KSM], soccer_uefa_champs_league: fail(500) });

  const exactly = copyOf(kv);
  await run({ kv: exactly, now: at("2026-12-20T22:00:00Z"), fetch: failing() }); // T0 + 3 days
  assert.deepEqual(exactly.state().matches.map((m) => m.home), ["Beşiktaş", "Trabzonspor"]);

  const later = copyOf(kv);
  await run({ kv: later, now: at("2026-12-20T22:00:01Z"), fetch: failing() }); // one second more
  assert.deepEqual(later.state().matches.map((m) => m.home), ["Beşiktaş"]);
  const unit = later.state().sources.oddsApi.units.soccer_uefa_champs_league;
  assert.equal(unit.count, 0);
  assert.equal(unit.fetchedAt, "2026-12-17T22:00:00Z");
  assert.equal(unit.error, "HTTP 500");
});

test("carry-over does not renew itself: a sport failing run after run is dropped 3 days after its last success", async () => {
  const kv = await afterFirstRun();
  for (const [when, expected] of [["2026-12-18T10:00:00Z", 2], ["2026-12-19T22:00:00Z", 2], ["2026-12-20T22:00:00Z", 2], ["2026-12-21T10:00:00Z", 1]]) {
    await run({ kv, now: at(when), fetch: odds({ soccer_turkey_super_league: [BJK_KSM], soccer_uefa_champs_league: fail(503) }) });
    assert.equal(kv.state().matches.length, expected, when);
  }
});

test("a carried fixture that has left the window is dropped", async () => {
  const kv = fakeKv();
  await run({ kv, now: T0, fetch: odds({ soccer_uefa_champs_league: [E("Trabzonspor", "Ankaragücü", "2026-12-18T09:00:00Z")], soccer_turkey_super_league: [BJK_KSM] }) });
  assert.equal(kv.state().matches.length, 2);
  // 2026-12-19T09:00Z is 24 h after the carried fixture's kick-off: still in; a minute later it is out
  const edge = copyOf(kv);
  await run({ kv: edge, now: at("2026-12-19T09:00:00Z"), fetch: odds({ soccer_turkey_super_league: [BJK_KSM], soccer_uefa_champs_league: fail(500) }) });
  assert.deepEqual(edge.state().matches.map((m) => m.home), ["Trabzonspor", "Beşiktaş"]);
  const out = copyOf(kv);
  await run({ kv: out, now: at("2026-12-19T09:01:00Z"), fetch: odds({ soccer_turkey_super_league: [BJK_KSM], soccer_uefa_champs_league: fail(500) }) });
  assert.deepEqual(out.state().matches.map((m) => m.home), ["Beşiktaş"]);
});

test("a whole source failing keeps its fixtures; the other source's fresh ones are used", async () => {
  const firstKv = fakeKv();
  const env = { ...ODDS_ENV, FIXTURES_ICS: "on" };
  await run({
    env, kv: firstKv, now: T0,
    fetch: sourceFetch({ odds: { soccer_turkey_super_league: [FENER_GALA] }, ics: { "turkish-cup": [BJK_KSM] } }),
  });
  assert.equal(firstKv.state().matches.length, 2);

  const offline = fakeFetch((url) => {
    if (url.includes("fixtur.es")) throw new TypeError(`fetch failed for ${url}`);
    return url.includes("soccer_turkey_super_league") ? jsonResponse([E("Trabzonspor", "Ankaragücü", "2026-12-21T17:00:00Z")]) : jsonResponse([]);
  });
  await run({ env, kv: firstKv, fetch: offline });
  const state = firstKv.state();
  assert.deepEqual(state.matches.map((m) => m.home), ["Beşiktaş", "Trabzonspor"]);
  assert.equal(state.sources.fixturEs.ok, false);
  assert.equal(state.sources.fixturEs.error, `network error (${ICS_KEYS.join(", ")})`);
  assert.equal(state.sources.fixturEs.count, 1);
  assert.equal(state.sources.oddsApi.ok, true);
});

test("every source failed but something can be carried over: the state is written with the old fixtures, no error", async () => {
  const kv = await afterFirstRun();
  const result = await run({ kv, now: at("2026-12-18T22:00:00Z"), fetch: sourceFetch({ odds: Object.fromEntries(SPORT_KEYS.map((key) => [key, fail(500)])) }) });
  assert.deepEqual(result, { status: "ok", matches: 2 });
  assert.equal(kv.puts.length, 2);
  const state = kv.state();
  assert.equal(state.generatedAt, "2026-12-18T22:00:00Z");
  assert.equal(state.sources.oddsApi.ok, false);
  assert.equal(state.sources.oddsApi.fetchedAt, "2026-12-17T22:00:00Z"); // the last good fetch, not now
  assert.equal(state.sources.oddsApi.error, `HTTP 500 (${SPORT_KEYS.join(", ")})`);
});

test("every source failed and nothing can be carried over: the good previous state is kept and the run throws", async () => {
  const kv = await afterFirstRun();
  const before = kv.data.get("state:v1");
  const all500 = () => sourceFetch({ odds: Object.fromEntries(SPORT_KEYS.map((key) => [key, fail(500)])) });
  await assert.rejects(
    run({ kv, now: at("2026-12-21T22:00:00Z"), fetch: all500() }), // 4 days after the last good fetch
    (error) => {
      assert.match(error.message, /every enabled source failed/);
      assert.match(error.message, /HTTP 500/);
      assert.doesNotMatch(error.message, new RegExp(KEY));
      return true;
    },
  );
  assert.equal(kv.puts.length, 1); // only the first run wrote
  assert.equal(kv.data.get("state:v1"), before);
});

test("every source failed, and the last good run had nothing: nothing to carry over, so it throws", async () => {
  const kv = fakeKv();
  await run({ kv, now: T0, fetch: odds({}) }); // all four sports answered, with empty lists: a good run
  assert.equal(kv.state().matches.length, 0);
  await assert.rejects(run({ kv, fetch: sourceFetch({ odds: Object.fromEntries(SPORT_KEYS.map((key) => [key, fail(401)])) }) }), /every enabled source failed/);
  assert.equal(kv.puts.length, 1);
});

test("every source failed and there is no previous state: nothing is written, the run throws", async () => {
  const kv = fakeKv();
  await assert.rejects(run({ kv, fetch: sourceFetch({ odds: Object.fromEntries(SPORT_KEYS.map((key) => [key, fail(401)])) }) }), /HTTP 401/);
  assert.equal(kv.puts.length, 0);
  assert.equal(kv.state(), null);
});

test("an empty answer is a good answer: no failure, no carry-over", async () => {
  const kv = await afterFirstRun();
  await run({ kv, fetch: odds({}) }); // the season is over: four empty lists
  assert.equal(kv.state().matches.length, 0);
  assert.equal(kv.state().sources.oddsApi.ok, true);
});

test("a corrupt or foreign previous state counts as none", async () => {
  for (const junk of ["junk {", "", "[]", JSON.stringify({ version: 9 }), JSON.stringify({ version: 1, generatedAt: "x" })]) {
    const kv = fakeKv({ "state:v1": junk });
    await run({ kv, fetch: odds({ soccer_turkey_super_league: [FENER_GALA] }) });
    assert.equal(kv.state().matches.length, 1, junk);
  }
  const kv = fakeKv({ "state:v1": JSON.stringify({ version: 1, generatedAt: "2026-12-18T06:00:00Z", matches: [], sources: { oddsApi: { fixtures: "x", units: 5, validators: [] } } }) });
  await assert.rejects(run({ kv, fetch: sourceFetch({ odds: Object.fromEntries(SPORT_KEYS.map((key) => [key, fail(500)])) }) }), /every enabled source failed/);
});

test("a KV error stops the run without a write", async () => {
  const unreadable = fakeKv();
  unreadable.failGet = new Error("KV read failed");
  const fetch = odds({});
  await assert.rejects(run({ kv: unreadable, fetch }), /KV read failed/);
  assert.equal(fetch.calls.length, 0);

  const unwritable = fakeKv();
  unwritable.failPut = new Error("KV write failed");
  await assert.rejects(run({ kv: unwritable, fetch: odds({}) }), /KV write failed/);
});

// ---------------------------------------------------------------------------------------------------------------------
// error text: statuses and fixed phrases only
// ---------------------------------------------------------------------------------------------------------------------

test("an HTTP error is recorded as its status code only", async () => {
  for (const status of [401, 422, 429, 500, 503]) {
    const kv = fakeKv();
    await run({ kv, fetch: odds({ soccer_turkey_super_league: [FENER_GALA], soccer_uefa_champs_league: () => new Response("secret body " + KEY, { status }) }) });
    const unit = kv.state().sources.oddsApi.units.soccer_uefa_champs_league;
    assert.equal(unit.error, `HTTP ${status}`);
    assert.doesNotMatch(kv.puts[0].value, /secret body/);
  }
});

test("a fetch error whose message holds the URL and the key is stored as a fixed phrase", async () => {
  const kv = fakeKv();
  const fetch = fakeFetch((url) => {
    if (url.includes("soccer_turkey_super_league")) return jsonResponse([FENER_GALA]);
    throw new TypeError(`fetch failed: ${url} (apiKey=${KEY})`);
  });
  await run({ kv, fetch });
  const text = kv.puts[0].value;
  assert.doesNotMatch(text, new RegExp(KEY));
  assert.doesNotMatch(text, /apiKey|the-odds-api|fetch failed/);
  assert.equal(kv.state().sources.oddsApi.error, "network error (soccer_uefa_champs_league, soccer_uefa_europa_league, soccer_uefa_europa_conference_league)");
});

test("when every call fails with such an error the thrown message holds no key either", async (t) => {
  const fetch = fakeFetch((url) => { throw new Error(`boom ${url}`); });
  const lines = [];
  t.mock.method(console, "log", (...a) => lines.push(a.join(" ")));
  t.mock.method(console, "error", (...a) => lines.push(a.join(" ")));
  await assert.rejects(run({ fetch }), (error) => {
    assert.doesNotMatch(String(error.message) + String(error.stack ?? "").split("\n")[0], new RegExp(KEY));
    assert.match(error.message, /network error/);
    return true;
  });
  assert.deepEqual(lines, []);
});

test("a timeout is recorded as 'timeout'", async () => {
  const kv = fakeKv();
  const fetch = fakeFetch((url) => {
    if (url.includes("soccer_uefa_champs_league")) throw Object.assign(new Error("The operation was aborted due to timeout"), { name: "TimeoutError" });
    return jsonResponse([]);
  });
  await run({ kv, fetch });
  assert.equal(kv.state().sources.oddsApi.units.soccer_uefa_champs_league.error, "timeout");
});

test("an answer that is not JSON, or not a list, or a parser that throws, is 'invalid response'", async () => {
  const kv = fakeKv();
  await run({
    kv,
    fetch: odds({
      soccer_turkey_super_league: [FENER_GALA],
      soccer_uefa_champs_league: () => textResponse("<html>maintenance</html>", { "x-requests-last": "0" }),
      soccer_uefa_europa_league: () => jsonResponse({ message: `key ${KEY} is bad` }),
    }),
  });
  const units = kv.state().sources.oddsApi.units;
  assert.equal(units.soccer_uefa_champs_league.error, "invalid response");
  assert.equal(units.soccer_uefa_europa_league.error, "invalid response");
  assert.doesNotMatch(kv.puts[0].value, new RegExp(KEY));

  const throwing = fakeKv();
  const parsers = { ...fakeParsers, parseOddsEvents: () => { throw new Error(`parser blew up on ${KEY}`); } };
  await assert.rejects(run({ kv: throwing, parsers, fetch: odds({}) }), (error) => /invalid response/.test(error.message) && !error.message.includes(KEY));
});

// ---------------------------------------------------------------------------------------------------------------------
// quota guard
// ---------------------------------------------------------------------------------------------------------------------

test("quota guard: x-requests-last other than 0 stops all further Odds calls of the run", async () => {
  const kv = await afterFirstRun();
  const fetch = odds({
    soccer_turkey_super_league: [BJK_KSM],
    soccer_uefa_champs_league: () => jsonResponse([E("Galatasaray", "Beşiktaş", "2026-12-25T17:00:00Z")], { "x-requests-last": "1" }),
  });
  await run({ kv, fetch });
  assert.equal(fetch.calls.length, 2); // the third and fourth sport are never asked
  const source = kv.state().sources.oddsApi;
  assert.equal(source.ok, false);
  assert.equal(source.units.soccer_uefa_champs_league.error, QUOTA_GUARD_ERROR);
  assert.equal(source.units.soccer_uefa_europa_league.error, QUOTA_STOPPED_ERROR);
  assert.equal(source.units.soccer_uefa_europa_conference_league.error, QUOTA_STOPPED_ERROR);
  assert.match(source.error, /x-requests-last was not 0/);
  // the answer that cost a credit is not used; the sport keeps what it had; the free answer of the first sport is used
  assert.deepEqual(kv.state().matches.map((m) => m.home), ["Beşiktaş", "Trabzonspor"]);
});

test("quota guard values: 0 passes (also ' 0 ' and '0.0' and a missing header); anything else stops", async () => {
  const callsFor = async (headers) => {
    const fetch = odds(Object.fromEntries(SPORT_KEYS.map((key) => [key, () => new Response("[]", { status: 200, headers })])));
    const kv = fakeKv();
    await run({ kv, fetch }).catch(() => {});
    return fetch.calls.length;
  };
  for (const value of ["0", " 0 ", "0.0", "00"]) assert.equal(await callsFor({ "x-requests-last": value }), 4, `"${value}"`);
  assert.equal(await callsFor({}), 4, "no header");
  for (const value of ["1", "2", "0.5", "-1", "abc", "", "  ", "NaN", "0x", "1e1"]) assert.equal(await callsFor({ "x-requests-last": value }), 1, `"${value}"`);
});

test("quota guard: also on an error response, and a run that only trips the guard throws without leaking the key", async (t) => {
  const kv = fakeKv();
  const fetch = fakeFetch(() => new Response("{}", { status: 500, headers: { "x-requests-last": "3" } }));
  const lines = [];
  t.mock.method(console, "log", (...a) => lines.push(a.join(" ")));
  await assert.rejects(run({ kv, fetch }), (error) => {
    assert.match(error.message, /x-requests-last was not 0/);
    assert.doesNotMatch(error.message, new RegExp(KEY));
    return true;
  });
  assert.equal(fetch.calls.length, 1);
  assert.equal(kv.puts.length, 0);
  assert.deepEqual(lines, []);
});

test("quota guard: the key is in no stored text, ever", async () => {
  const kv = await afterFirstRun();
  await run({
    kv,
    fetch: odds({ soccer_turkey_super_league: () => jsonResponse([], { "x-requests-last": "1" }) }),
  });
  for (const put of kv.puts) assert.equal(put.value.includes(KEY), false);
});

// ---------------------------------------------------------------------------------------------------------------------
// fixtur.es: conditional GET and size limit
// ---------------------------------------------------------------------------------------------------------------------

const ICS_ENV = { FIXTURES_ICS: "on" };
const LAST_MODIFIED = "Fri, 18 Dec 2026 05:00:00 GMT";

/** A fixtur.es answer with validators for every file. */
function validated(events, etag = '"v1"') {
  return () => textResponse(JSON.stringify(events), { etag, "last-modified": LAST_MODIFIED });
}

/** The same answer for every fixtur.es file. */
const allFiles = (answer) => Object.fromEntries(ICS_KEYS.map((key) => [key, answer]));

test("conditional GET: the stored ETag and Last-Modified are sent, a 304 reuses the file's previous fixtures", async () => {
  const kv = fakeKv();
  const old = E("Fenerbahçe", "Galatasaray", day(-23 * 3600 * 1000), { id: "old" }); // in the window now, out of it 12 hours later
  const next = E("Beşiktaş", "Kasımpaşa", day(3 * DAY_MS), { id: "next" });
  await run({ env: ICS_ENV, kv, fetch: sourceFetch({ ics: { ...allFiles(validated([])), superlig: validated([old, next]) } }) });
  const first = kv.state();
  assert.deepEqual(first.matches.map((m) => m.id), ["old", "next"]);
  assert.deepEqual(first.sources.fixturEs.validators.superlig, { etag: '"v1"', lastModified: LAST_MODIFIED, at: "2026-12-18T10:00:00Z" });

  const later = at("2026-12-18T22:00:00Z"); // 12 hours on
  const fetch = sourceFetch({
    ics: Object.fromEntries(ICS_KEYS.map((key) => [key, (url, init) => {
      assert.equal(init.headers["If-None-Match"], '"v1"', key);
      assert.equal(init.headers["If-Modified-Since"], LAST_MODIFIED, key);
      return statusResponse(304);
    }])),
  });
  const result = await run({ env: ICS_ENV, kv, fetch, now: later });
  assert.equal(result.status, "ok");
  assert.equal(fetch.calls.length, 5);
  const second = kv.state();
  assert.deepEqual(second.matches.map((m) => m.id), ["next"]); // "old" has left the window
  assert.equal(second.sources.fixturEs.ok, true);
  assert.equal(second.sources.fixturEs.units.superlig.fetchedAt, "2026-12-18T22:00:00Z");
  assert.equal(second.sources.fixturEs.validators.superlig.at, "2026-12-18T10:00:00Z"); // the full download is still the old one
  assert.equal(second.sources.fixturEs.validators.superlig.etag, '"v1"');
});

test("conditional GET: a 304 that brings a new ETag updates it", async () => {
  const kv = fakeKv();
  await run({ env: ICS_ENV, kv, fetch: sourceFetch({ ics: { ...allFiles(validated([])), superlig: validated([FENER_GALA]) } }) });
  const fetch = sourceFetch({ ics: allFiles(() => statusResponse(304, { etag: '"v2"' })) });
  await run({ env: ICS_ENV, kv, fetch, now: at("2026-12-18T12:00:00Z") });
  assert.equal(kv.state().sources.fixturEs.validators.superlig.etag, '"v2"');
  assert.equal(kv.state().sources.fixturEs.validators.superlig.lastModified, LAST_MODIFIED);
  assert.equal(kv.state().matches.length, 1);
});

test("conditional GET: after 20 hours the file is downloaded in full, so matches that came into the window are not missed", async () => {
  const kv = fakeKv();
  await run({ env: ICS_ENV, kv, fetch: sourceFetch({ ics: { superlig: validated([FENER_GALA]) } }) });
  const headersAt = async (now) => {
    const fetch = sourceFetch({ ics: { superlig: validated([FENER_GALA, BJK_KSM], '"v2"') } });
    await run({ env: ICS_ENV, kv: copyOf(kv), fetch, now });
    return fetch.calls[0].init.headers;
  };
  assert.equal((await headersAt(at("2026-12-19T05:59:59Z")))["If-None-Match"], '"v1"'); // 19 h 59 min 59 s after the download
  assert.equal((await headersAt(at("2026-12-19T06:00:00Z")))["If-None-Match"], '"v1"'); // exactly 20 h
  const plain = await headersAt(at("2026-12-19T06:00:01Z"));
  assert.equal(plain["If-None-Match"], undefined);
  assert.equal(plain["If-Modified-Since"], undefined);
});

test("conditional GET: no validators in the answer, none stored, none sent next time", async () => {
  const kv = fakeKv();
  await run({ env: ICS_ENV, kv, fetch: sourceFetch({ ics: { ...allFiles(() => textResponse("[]")), superlig: () => textResponse(JSON.stringify([FENER_GALA])) } }) });
  assert.deepEqual(kv.state().sources.fixturEs.validators, {});
  const fetch = sourceFetch();
  await run({ env: ICS_ENV, kv, fetch, now: at("2026-12-18T12:00:00Z") });
  assert.equal(fetch.calls[0].init.headers["If-None-Match"], undefined);
});

test("conditional GET: a file that failed loses its validators (the next run downloads it in full)", async () => {
  const kv = fakeKv();
  await run({ env: ICS_ENV, kv, fetch: sourceFetch({ ics: { ...allFiles(validated([])), superlig: validated([FENER_GALA]), "turkish-cup": validated([BJK_KSM]) } }) });
  await run({
    env: ICS_ENV, kv, now: at("2026-12-18T12:00:00Z"),
    fetch: sourceFetch({ ics: { ...allFiles(() => statusResponse(304)), superlig: fail(500) } }),
  });
  const state = kv.state();
  assert.equal(state.sources.fixturEs.validators.superlig, undefined);
  assert.notEqual(state.sources.fixturEs.validators["turkish-cup"], undefined);
  assert.equal(state.matches.length, 2); // superlig carried over, cup reused
  const fetch = sourceFetch();
  await run({ env: ICS_ENV, kv, fetch, now: at("2026-12-18T13:00:00Z") });
  assert.equal(fetch.calls[0].init.headers["If-None-Match"], undefined); // superlig: in full
  assert.equal(fetch.calls[1].init.headers["If-None-Match"], '"v1"'); // cup: still conditional
});

test("a 304 nobody asked for is an error, and it does not become fixtures", async () => {
  const kv = fakeKv();
  await run({ env: { ...ICS_ENV, ...ODDS_ENV }, kv, fetch: sourceFetch({ odds: { soccer_turkey_super_league: [FENER_GALA] }, ics: { superlig: () => statusResponse(304) } }) });
  const state = kv.state();
  assert.equal(state.sources.fixturEs.units.superlig.error, "HTTP 304");
  assert.equal(state.matches.length, 1);
});

test("a stored validator is not used when the file's last run was not good", async () => {
  const stateWith = (unitOk) => ({
    version: 1, generatedAt: "2026-12-18T09:00:00Z", windowDays: 45, matches: [], unmatched: [], dropped: 0,
    sources: {
      fixturEs: {
        ok: unitOk, fetchedAt: "2026-12-18T09:00:00Z", count: 0, skipped: 0, error: null, fixtures: [],
        validators: { superlig: { etag: '"v1"', lastModified: null, at: "2026-12-18T09:00:00Z" } },
        units: { superlig: { ok: unitOk, fetchedAt: "2026-12-18T09:00:00Z", count: 0, skipped: 0, error: null, dropped: 0, unmatched: [] } },
      },
    },
  });
  for (const [ok, expected] of [[true, '"v1"'], [false, undefined]]) {
    const kv = fakeKv({ "state:v1": JSON.stringify(stateWith(ok)) });
    const fetch = sourceFetch();
    await run({ env: ICS_ENV, kv, fetch });
    assert.equal(fetch.calls[0].init.headers["If-None-Match"], expected, String(ok));
  }
});

test("a fixtur.es file over 1.5 MB is refused, by its declared size without reading it, or while it streams in", async () => {
  assert.equal(MAX_ICS_BODY_BYTES, 1536 * 1024);
  const ignoring = { ...fakeParsers, parseIcs: () => ({ fixtures: [], skipped: 0 }) };

  const declared = fakeFetch(() => ({
    status: 200, ok: true, headers: new Headers({ "content-length": String(MAX_ICS_BODY_BYTES + 1) }),
    text: async () => { throw new Error("the body must not be read"); },
    body: { getReader: () => { throw new Error("the body must not be read"); } },
  }));
  const kv = fakeKv();
  await run({ env: { ...ICS_ENV, ...ODDS_ENV }, kv, parsers: ignoring, fetch: fakeFetch((url, init, n) => (url.includes("fixtur.es") ? declared(url, init) : jsonResponse([FENER_GALA]))) });
  assert.equal(kv.state().sources.fixturEs.units.superlig.error, "response too large");

  const big = (length) => () => textResponse("x".repeat(length));
  const withText = fakeKv();
  await run({ env: { ...ICS_ENV, ...ODDS_ENV }, kv: withText, parsers: ignoring, fetch: sourceFetch({ odds: { soccer_turkey_super_league: [FENER_GALA] }, ics: { superlig: big(MAX_ICS_BODY_BYTES + 1), "turkish-cup": big(MAX_ICS_BODY_BYTES) } }) });
  assert.equal(withText.state().sources.fixturEs.units.superlig.error, "response too large");
  assert.equal(withText.state().sources.fixturEs.units["turkish-cup"].error, null); // exactly the limit is allowed
});

test("Odds API answers over 256 KB are refused as well, counted in bytes", async () => {
  assert.equal(MAX_ODDS_BODY_BYTES, 256 * 1024);
  const kv = fakeKv();
  const over = () => new Response(" ".repeat(MAX_ODDS_BODY_BYTES + 1), { headers: { "x-requests-last": "0" } });
  await run({ kv, fetch: odds({ soccer_turkey_super_league: [FENER_GALA], soccer_uefa_champs_league: over }) });
  assert.equal(kv.state().sources.oddsApi.units.soccer_uefa_champs_league.error, "response too large");
  // multi-byte characters count by their bytes: 90,000 "ş" are 180,000 bytes (fine), 140,000 of them are 280,000 (too many)
  const wide = (count) => () => new Response(JSON.stringify([]) + " ".repeat(2) + "ş".repeat(count), { headers: { "x-requests-last": "0" } });
  const kv2 = fakeKv();
  await run({ kv: kv2, fetch: odds({ soccer_turkey_super_league: [FENER_GALA], soccer_uefa_champs_league: wide(140000), soccer_uefa_europa_league: wide(90000) }) });
  assert.equal(kv2.state().sources.oddsApi.units.soccer_uefa_champs_league.error, "response too large");
  assert.notEqual(kv2.state().sources.oddsApi.units.soccer_uefa_europa_league.error, "response too large");
});

test("a body that streams in and is then too long is cancelled (the rest is never read), and a broken stream is a network error", async () => {
  let pulled = 0;
  let cancelled = false;
  const endless = () => {
    const stream = new ReadableStream({
      pull(controller) { pulled += 1; controller.enqueue(new TextEncoder().encode("y".repeat(64 * 1024))); },
      cancel() { cancelled = true; },
    });
    return new Response(stream, { headers: { "x-requests-last": "0" } });
  };
  const kv = fakeKv();
  await run({ kv, fetch: odds({ soccer_turkey_super_league: [FENER_GALA], soccer_uefa_champs_league: endless }) });
  assert.equal(kv.state().sources.oddsApi.units.soccer_uefa_champs_league.error, "response too large");
  assert.ok(pulled <= 8, `read ${pulled} chunks of 64 KB from an endless body`);
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(cancelled, true);

  const broken = () => new Response(new ReadableStream({ pull() { throw new Error(`stream failed for ${KEY}`); } }), { headers: { "x-requests-last": "0" } });
  const kv2 = fakeKv();
  await run({ kv: kv2, fetch: odds({ soccer_turkey_super_league: [FENER_GALA], soccer_uefa_champs_league: broken }) });
  assert.equal(kv2.state().sources.oddsApi.units.soccer_uefa_champs_league.error, "network error");
  assert.equal(JSON.stringify(kv2.data).includes(KEY), false);
});

test("a redirect from the Odds API is an error and is never followed (the key would travel on); fixtur.es redirects are followed", async () => {
  const redirect = (status) => () => new Response(null, { status, headers: { Location: "https://elsewhere.example/steal", "x-requests-last": "0" } });
  const kv = fakeKv();
  const fetch = odds({ soccer_turkey_super_league: [FENER_GALA], soccer_uefa_champs_league: redirect(301), soccer_uefa_europa_league: redirect(307) });
  await run({ kv, fetch });
  const units = kv.state().sources.oddsApi.units;
  assert.equal(units.soccer_uefa_champs_league.error, "HTTP 301");
  assert.equal(units.soccer_uefa_europa_league.error, "HTTP 307");
  assert.equal(fetch.calls.length, 4, "no second request to the Location address");
  assert.equal(fetch.calls.every((call) => call.init.redirect === "manual"), true);
  const ics = sourceFetch({ ics: {} });
  await run({ env: ICS_ENV, kv: fakeKv(), fetch: ics });
  assert.equal(ics.calls.every((call) => call.init.redirect === "follow"), true);
});

// ---------------------------------------------------------------------------------------------------------------------
// with the real parsers (src/ics.js, src/odds.js)
// ---------------------------------------------------------------------------------------------------------------------

test("the real parsers work through the refresh", async () => {
  const ics = [
    "BEGIN:VCALENDAR", "VERSION:2.0",
    "BEGIN:VEVENT", "UID:abc-1", "SUMMARY:Fenerbahçe - Galatasaray", "DTSTART:20261219T170000Z", "LOCATION:Kadıköy", "END:VEVENT",
    "BEGIN:VEVENT", "UID:abc-2", "SUMMARY:Trabzonspor - Ankaragücü (2-1)", "DTSTART:20261219T170000Z", "END:VEVENT",
    "END:VCALENDAR", "",
  ].join("\r\n");
  const fetch = fakeFetch((url) => {
    if (url.includes("fixtur.es")) return url.includes("/superlig.ics") ? textResponse(ics) : textResponse("BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n");
    return url.includes("soccer_turkey_super_league")
      ? jsonResponse([{ id: "o1", sport_key: "x", commence_time: "2026-12-19T17:00:00Z", home_team: "Fenerbahce", away_team: "Galatasaray" }, { id: "o2", commence_time: "2026-12-20T00:00:00Z", home_team: "Besiktas JK", away_team: "Kasimpasa SK" }])
      : jsonResponse([]);
  });
  const kv = fakeKv();
  const real = await refresh({ env: { ...ODDS_ENV, ...ICS_ENV }, kv, fetch, now: NOW, clubIndex }); // no parsers given: the real ones
  assert.equal(real.status, "ok");
  const state = kv.state();
  assert.deepEqual(state.matches.map((m) => [m.id, m.home, m.kickoffUtc, m.dateOnly, m.venueName]), [
    ["odds:o1", "Fenerbahce", "2026-12-19T17:00:00Z", null, "Kadıköy"],
    ["odds:o2", "Besiktas JK", null, "2026-12-20", null],
  ]);
  assert.equal(state.sources.fixturEs.count, 1); // the finished match is gone
  assert.equal(state.sources.oddsApi.count, 2);
});
