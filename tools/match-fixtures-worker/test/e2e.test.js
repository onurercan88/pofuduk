// End to end: the Worker's real default export (scheduled + fetch), the real parsers, the real club catalog, synthetic but
// faithful feeds (fixtur.es-style ICS for the five competitions, Odds API style JSON for the four sports), a fake KV, a
// fake network and a frozen clock. Nothing here touches the network or the real clock.
//
// Golden files: the exact /next answers go to test/golden/next-<name>.json (pretty printed, trailing newline). The Swift
// and Kotlin NextMatchResponse decoders are tested against these files, so they ARE the contract. A normal run compares;
//   UPDATE_GOLDEN=1 node --test test/e2e.test.js
// rewrites them (then read the diff: a changed golden file is a changed contract).

import test from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { HAND_KEPT } from "../src/hand-kept.js";
import worker from "../src/index.js";
import { fakeKv } from "./core-support.js";

// This world has only its synthetic matches: the real cup rows change with every round (test/hand-kept.test.js has them).
HAND_KEPT.length = 0;

// ---------------------------------------------------------------------------------------------------------------------
// The world: frozen clock, fake network, fake KV
// ---------------------------------------------------------------------------------------------------------------------

const ODDS_KEY = "e2e-odds-key-9f8e7d6c5b4a39281706"; // fake; the tests look for it everywhere it must not be
const TOKEN = "e2e-refresh-token-0a1b2c3d4e5f60718293";
const BASE = "https://match-fixtures-worker.e2e.workers.dev";
const T0 = "2026-12-18T06:10:00Z"; // the first cron run
const ASK = "2026-12-18T08:00:00Z"; // when the apps ask, unless a test says otherwise
const hours = (text, h) => new Date(Date.parse(text) + h * 3600 * 1000).toISOString().replace(/\.\d{3}Z$/, "Z");

const RealDate = Date;

/** Replaces Date for the test: `new Date()` and Date.now() answer the frozen time; restored when the test ends. */
function freezeClock(t, startText) {
  let now = RealDate.parse(startText);
  globalThis.Date = class extends RealDate {
    constructor(...args) { super(...(args.length === 0 ? [now] : args)); }
    static now() { return now; }
  };
  t.after(() => { globalThis.Date = RealDate; });
  return (text) => { now = RealDate.parse(text); };
}

const ICS_ETAG = (file) => `"${file}-2026-12-18"`;
const ICS_MODIFIED = "Fri, 18 Dec 2026 05:30:00 GMT";

/**
 * A fresh world. `feeds.odds` maps a sport key, `feeds.ics` a file key, to the answer: the feed text/events, or
 * {status} / "network" to fail. `calls` records every outgoing request.
 */
function createWorld(t, { fixturEs = "on", odds = ODDS_EVENTS, ics = ICS_FILES, env: extraEnv = {} } = {}) {
  const setClock = freezeClock(t, T0);
  const kv = fakeKv();
  const env = { FIXTURES: kv, ODDS_API_KEY: ODDS_KEY, FIXTURES_ICS: fixturEs, WINDOW_DAYS: "45", ...extraEnv };
  const feeds = { odds: { ...odds }, ics: { ...ics } };
  const calls = [];
  const console_ = [];
  for (const name of ["log", "info", "warn", "error", "debug"]) t.mock.method(console, name, (...args) => console_.push(args.map(String).join(" ")));

  t.mock.method(globalThis, "fetch", async (url, init = {}) => {
    const headers = Object.fromEntries(Object.entries(init.headers ?? {}).map(([k, v]) => [k.toLowerCase(), v]));
    calls.push({ url: String(url), headers, cache: init.cache, redirect: init.redirect, method: init.method ?? "GET" });
    const target = new URL(url);
    if (target.host === "api.the-odds-api.com") {
      const sport = /^\/v4\/sports\/([a-z_]+)\/events$/.exec(target.pathname)?.[1];
      const entry = feeds.odds[sport];
      if (entry === "network") throw new TypeError(`fetch failed for ${url}`); // a real error message carries the URL, key included
      if (entry?.status) return new Response(JSON.stringify({ message: "denied", error_code: "NOPE" }), { status: entry.status });
      const given = target.searchParams.get("apiKey") ?? headers["x-api-key"];
      if (given !== env.ODDS_API_KEY) return new Response("{}", { status: 401 });
      if (!Array.isArray(entry)) throw new Error(`the test has no events for ${sport}`);
      return new Response(JSON.stringify(entry), {
        status: 200,
        headers: { "content-type": "application/json", "x-requests-last": "0", "x-requests-remaining": "500", "x-requests-used": "0" },
      });
    }
    if (target.host === "ics.fixtur.es") {
      const file = /^\/v2\/league\/([a-z-]+)\.ics$/.exec(target.pathname)?.[1];
      const entry = feeds.ics[file];
      if (entry === "network") throw new TypeError(`fetch failed for ${url}`);
      if (entry?.status) return new Response("unavailable", { status: entry.status });
      if (typeof entry !== "string") throw new Error(`the test has no file ${file}`);
      if (headers["if-none-match"] === ICS_ETAG(file)) return new Response(null, { status: 304, headers: { etag: ICS_ETAG(file) } });
      return new Response(entry, { status: 200, headers: { "content-type": "text/calendar; charset=utf-8", etag: ICS_ETAG(file), "last-modified": ICS_MODIFIED } });
    }
    throw new Error(`unexpected request to ${target.host}`);
  });

  return {
    env, kv, feeds, calls, console: console_, setClock,
    /** One cron run at `at` (through the default export, as Cloudflare would). */
    async cron(at) {
      setClock(at);
      calls.length = 0;
      await worker.scheduled({ cron: "10 6,18 * * *", scheduledTime: RealDate.parse(at) }, env);
    },
    /** One HTTP request at `at` (default: ASK) through the default export. */
    async get(path, { at = ASK, method = "GET", headers } = {}) {
      setClock(at);
      const response = await worker.fetch(new Request(BASE + path, { method, headers }), env);
      const text = await response.text();
      return { status: response.status, headers: response.headers, text, json: text === "" ? null : JSON.parse(text) };
    },
    state: () => kv.state(),
  };
}

// ---------------------------------------------------------------------------------------------------------------------
// The feeds
// ---------------------------------------------------------------------------------------------------------------------

const oid = (n) => `5e11${n.toString(16).padStart(28, "0")}`; // 32 hex characters, like the vendor's ids
const odd = (n, sport, commence_time, home_team, away_team) => ({ id: oid(n), sport_key: sport, sport_title: "Synthetic", commence_time, home_team, away_team });
const SL = "soccer_turkey_super_league";
const CL = "soccer_uefa_champs_league";
const EL = "soccer_uefa_europa_league";
const CF = "soccer_uefa_europa_conference_league";

const ODDS_EVENTS = {
  [SL]: [
    odd(1, SL, "2026-12-18T17:00:00Z", "Kasimpasa SK", "Fenerbahce"), // also in the ICS file, spelled with Turkish letters
    odd(2, SL, "2026-12-19T17:00:00Z", "Galatasaray", "Besiktas JK"),
    odd(3, SL, "2026-12-21T00:00:00Z", "Alanyaspor", "Antalyaspor"), // midnight: a placeholder
    odd(4, SL, "2026-12-26T17:00:00Z", "Gaziantep", "Eyupspor"), // the ICS file knows only the day
    odd(5, SL, "2027-01-03T17:00:00Z", "Fenerbahce", "Galatasaray"), // the derby, Fenerbahce listed home
    { id: oid(6), sport_key: SL, sport_title: "Synthetic", commence_time: "2026-12-30T17:00:00Z", home_team: null, away_team: null }, // an outright: skipped
    odd(7, SL, "2027-03-01T17:00:00Z", "Trabzonspor", "Konyaspor"), // beyond the 45 days: not kept
  ],
  [CL]: [
    odd(10, CL, "2027-01-20T20:00:00Z", "Galatasaray", "VfB Stuttgart"),
    odd(11, CL, "2027-01-20T17:45:00Z", "Sporting Lisbon", "Salzburg"), // both names need an alias
  ],
  [EL]: [
    odd(20, EL, "2027-01-21T20:00:00Z", "Aston Villa", "Besiktas JK"),
    odd(21, EL, "2027-01-22T17:45:00Z", "Olympiakos Piraeus", "Stade Rennais"), // aliases
  ],
  [CF]: [
    odd(30, CF, "2027-01-22T20:00:00Z", "FSV Mainz", "Zrinjski"), // both names resolve by prefix
    odd(31, CF, "2027-01-22T17:45:00Z", "Leicester City", "Rapid Vienna"), // one side is not in the catalog
    odd(32, CF, "2027-01-22T17:45:00Z", "Heidenheim", "PAOK Salonica"), // neither is: dropped
  ],
};

/** An ICS calendar the way fixtur.es writes it: CRLF lines; `events` are arrays of physical lines. */
const calendar = (name, events, { bom = false } = {}) =>
  `${bom ? "\uFEFF" : ""}${["BEGIN:VCALENDAR", "VERSION:2.0", `PRODID:-//Synthetic fixtures//${name}//EN`, "CALSCALE:GREGORIAN", "METHOD:PUBLISH",
    `X-WR-CALNAME:${name}`, ...events.flat(), "END:VCALENDAR"].join("\r\n")}\r\n`;
const vevent = (uid, start, summary, ...extra) => [
  "BEGIN:VEVENT", `UID:${uid}@fixtur.test`, "DTSTAMP:20261201T000000Z", start, ...(Array.isArray(summary) ? summary : [`SUMMARY:${summary}`]), ...extra, "STATUS:CONFIRMED", "END:VEVENT",
];
const utc = (stamp) => `DTSTART:${stamp}`;
const alarm = ["BEGIN:VALARM", "ACTION:DISPLAY", "SUMMARY:Reminder - Soon", "DTSTART:20250101T000000Z", "DESCRIPTION:Not a match", "END:VALARM"];

const ICS_FILES = {
  superlig: calendar("Süper Lig", [
    vevent("sl-18-1", utc("20261218T170000Z"), "Kasımpaşa - Fenerbahçe", "DTEND:20261218T190000Z"),
    vevent("sl-18-2", utc("20261219T170000Z"), "Galatasaray - Beşiktaş"),
    vevent("sl-18-3", "DTSTART;VALUE=DATE:20261220", "Konyaspor - Rizespor"), // day only
    vevent("sl-18-4", utc("20261221T000000Z"), "Alanyaspor - Antalyaspor"), // midnight placeholder
    vevent("sl-17-9", utc("20261217T170000Z"), "Trabzonspor - Bodrum-Spor (2-1)"), // played yesterday
    vevent("sl-18-5", utc("20261222T170000Z"), "Samsunspor - Trabzonspor"),
    vevent("sl-18-6", "DTSTART;TZID=Europe/Istanbul:20261222T200000", "Sivasspor - Kayserispor"), // local time: skipped
    vevent("sl-18-7", utc("20261223T200000"), "Başakşehir - Samsunspor"), // floating: skipped
    vevent("sl-18-8", "DTSTART;VALUE=DATE:20261226", "Gaziantep - Eyüpspor"), // Odds knows the time
    vevent("sl-18-9", utc("20261227T170000Z"), "Antalyaspor - Misafir Spor"), // one side unknown
    vevent("sl-18-10", utc("20261227T170000Z"), "Nowhere FC - Neverland Spor"), // neither side known
    vevent("sl-18-11", utc("20261228T170000Z"), "Kocaelispor - Samsunspor",
      "DESCRIPTION:Synthetic round 18 match. This text is long on purpose so that it is folded over several lines like a real fe", " ed does, and none of it is read.", ...alarm),
    vevent("sl-19-1", utc("20270103T170000Z"), ["SUMMARY:Fenerbahçe - Gala", " tasaray"]), // a folded name, the derby
    vevent("sl-19-2", utc("20270124T170000Z"), "Galatasaray - Fenerbahçe"), // the return game
  ], { bom: true }),
  "turkish-cup": calendar("Türkiye Kupası", [
    vevent("tk-5-1", utc("20261223T170000Z"), ["SUMMARY:Göztepe - Gencler", " birligi"]),
  ]),
  "champions-league": calendar("UEFA Şampiyonlar Ligi", [
    vevent("ucl-7-1", utc("20270120T200000Z"), "Galatasaray - VfB Stuttgart", "LOCATION:RAMS Park\\, İstanbul"),
    vevent("ucl-7-2", utc("20270121T000000Z"), "Real Madrid - Arsenal", "LOCATION:Santiago Bernabéu"), // UEFA, but midnight: a placeholder
    vevent("ucl-6-1", utc("20261210T200000Z"), "Arsenal - Galatasaray (3 - 1)", "LOCATION:Emirates Stadium"),
  ]),
  "europa-league": calendar("UEFA Avrupa Ligi", [
    vevent("uel-7-1", utc("20270121T174500Z"), "Aston Villa - Beşiktaş", "LOCATION:Villa Park"), // 2 h 15 min earlier than the Odds API says: still one match
  ]),
  "uefa-conference-league": calendar("UEFA Konferans Ligi", [
    vevent("uecl-7-1", utc("20270122T200000Z"), "Mainz - Zrinjski Mostar", "LOCATION:Mewa Arena"),
  ]),
};

const ODDS_URLS = [SL, CL, EL, CF].map((sport) => `https://api.the-odds-api.com/v4/sports/${sport}/events?apiKey=${ODDS_KEY}&dateFormat=iso`);
const ICS_URLS = ["superlig", "turkish-cup", "champions-league", "europa-league", "uefa-conference-league"].map((file) => `https://ics.fixtur.es/v2/league/${file}.ics`);

// Catalog ids used below.
const FENERBAHCE = "Q6601875";
const GALATASARAY = "Q495299";
const BESIKTAS = "Q172567";
const ASTON_VILLA = "Q18711";
const KONYASPOR = "Q513840";
const ALANYASPOR = "Q1636019";
const HATAYSPOR = "Q1110567";
const TRABZONSPOR = "Q192641";
const GOZTEPE = "Q1423118";
const REAL_MADRID = "Q8682";
const MAINZ = "Q105254";

// ---------------------------------------------------------------------------------------------------------------------
// Contract and golden files
// ---------------------------------------------------------------------------------------------------------------------

const GOLDEN_DIR = fileURLToPath(new URL("./golden/", import.meta.url));
const goldenNames = new Set();
const INSTANT = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;

/** The MATCHDAY.md contract, key by key (this is what the Swift and Kotlin decoders rely on). */
function assertContract(text, club) {
  const answer = JSON.parse(text);
  assert.deepEqual(Object.keys(answer), ["club", "generatedAt", "match"]);
  assert.equal(answer.club, club);
  assert.match(answer.generatedAt, INSTANT);
  if (answer.match === null) return;
  const m = answer.match;
  assert.deepEqual(Object.keys(m), ["id", "competition", "uefa", "home", "away", "kickoffUtc", "dateOnly", "venueName", "venueLat", "venueLon"]);
  assert.ok(typeof m.id === "string" && m.id !== "");
  assert.ok(m.competition === null || (typeof m.competition === "string" && m.competition !== ""));
  assert.equal(typeof m.uefa, "boolean");
  assert.ok(typeof m.home === "string" && m.home !== "" && typeof m.away === "string" && m.away !== "");
  assert.ok((m.kickoffUtc === null) !== (m.dateOnly === null), "exactly one of kickoffUtc and dateOnly");
  if (m.kickoffUtc !== null) assert.match(m.kickoffUtc, INSTANT);
  if (m.dateOnly !== null) assert.match(m.dateOnly, DAY);
  assert.ok(m.venueName === null || (typeof m.venueName === "string" && m.venueName !== ""));
  assert.equal(m.venueLat, null);
  assert.equal(m.venueLon, null);
}

/** Compares (or, with UPDATE_GOLDEN=1, rewrites) test/golden/next-<name>.json for a /next answer body. */
function golden(name, text) {
  goldenNames.add(`next-${name}.json`);
  const expected = `${JSON.stringify(JSON.parse(text), null, 2)}\n`;
  const path = `${GOLDEN_DIR}next-${name}.json`;
  if (process.env.UPDATE_GOLDEN === "1") {
    mkdirSync(GOLDEN_DIR, { recursive: true });
    writeFileSync(path, expected);
    return;
  }
  let actual;
  try {
    actual = readFileSync(path, "utf8").replace(/\r\n/g, "\n");
  } catch {
    assert.fail(`golden file test/golden/next-${name}.json is missing (UPDATE_GOLDEN=1 node --test test/e2e.test.js writes it)`);
  }
  assert.equal(actual, expected, `test/golden/next-${name}.json differs from the answer`);
}

/** Asks /next for `club` at `at`, checks the contract, and (when `name` is given) the golden file. */
async function next(world, club, { at = ASK, name = null } = {}) {
  const response = await world.get(`/next?club=${encodeURIComponent(club)}`, { at });
  assert.equal(response.status, 200, `${club} ${response.text}`);
  assert.equal(response.headers.get("Content-Type"), "application/json; charset=utf-8");
  assert.equal(response.headers.get("Cache-Control"), "public, max-age=300");
  assertContract(response.text, club);
  if (name !== null) golden(name, response.text);
  return response;
}

const oddsId = (n) => `odds:${oid(n)}`;

// ---------------------------------------------------------------------------------------------------------------------
// The first run
// ---------------------------------------------------------------------------------------------------------------------

test("first run: what goes out, what is stored, what /status says", async (t) => {
  const world = createWorld(t);
  await world.cron(T0);

  // Outgoing requests: the four Odds API sports, then the five fixtur.es files, one after the other.
  assert.deepEqual(world.calls.map((c) => c.url), [...ODDS_URLS, ...ICS_URLS]);
  for (const call of world.calls) {
    assert.equal(call.method, "GET");
    assert.equal(call.cache, "no-store");
    // The calls that carry the Odds API key never follow a redirect; the key-less fixtur.es files may.
    assert.equal(call.redirect, call.url.startsWith("https://api.the-odds-api.com/") ? "manual" : "follow");
    assert.equal(call.headers["user-agent"], "match-fixtures-worker/1.0");
    for (const name of Object.keys(call.headers)) assert.match(name, /^(user-agent|accept)$/, `no other header than a generic UA and Accept: ${name}`);
  }

  // One write, with the 14 day expiry.
  assert.equal(world.kv.puts.length, 1);
  assert.equal(world.kv.puts[0].key, "state:v1");
  assert.deepEqual(world.kv.puts[0].options, { expirationTtl: 14 * 24 * 3600 });

  const state = world.state();
  assert.equal(state.version, 1);
  assert.equal(state.generatedAt, T0);
  assert.equal(state.windowDays, 45);

  // The merged list, in order: (time or midnight of the day, home, away, id). Source and spelling of the winner shown.
  const view = state.matches.map((m) => [m.kickoffUtc ?? m.dateOnly, m.home, m.away, m.id, m.homeId, m.awayId, m.venueName, m.competition]);
  assert.deepEqual(view, [
    ["2026-12-18T17:00:00Z", "Kasimpasa SK", "Fenerbahce", oddsId(1), "Q138230", FENERBAHCE, null, "Süper Lig"],
    ["2026-12-19T17:00:00Z", "Galatasaray", "Besiktas JK", oddsId(2), GALATASARAY, BESIKTAS, null, "Süper Lig"],
    ["2026-12-20", "Konyaspor", "Rizespor", "sl-18-3@fixtur.test", KONYASPOR, "Q272712", null, "Süper Lig"],
    ["2026-12-21", "Alanyaspor", "Antalyaspor", oddsId(3), ALANYASPOR, "Q43710", null, "Süper Lig"],
    ["2026-12-22T17:00:00Z", "Samsunspor", "Trabzonspor", "sl-18-5@fixtur.test", "Q430107", TRABZONSPOR, null, "Süper Lig"],
    ["2026-12-23T17:00:00Z", "Göztepe", "Genclerbirligi", "tk-5-1@fixtur.test", GOZTEPE, "Q641373", null, "Türkiye Kupası"],
    ["2026-12-26T17:00:00Z", "Gaziantep", "Eyupspor", oddsId(4), "Q824850", "Q118919", null, "Süper Lig"],
    ["2026-12-27T17:00:00Z", "Antalyaspor", "Misafir Spor", "sl-18-9@fixtur.test", "Q43710", null, null, "Süper Lig"],
    ["2026-12-28T17:00:00Z", "Kocaelispor", "Samsunspor", "sl-18-11@fixtur.test", "Q513237", "Q430107", null, "Süper Lig"],
    ["2027-01-03T17:00:00Z", "Fenerbahce", "Galatasaray", oddsId(5), FENERBAHCE, GALATASARAY, null, "Süper Lig"],
    ["2027-01-20T17:45:00Z", "Sporting Lisbon", "Salzburg", oddsId(11), "Q75729", "Q994811", null, "UEFA Şampiyonlar Ligi"],
    ["2027-01-20T20:00:00Z", "Galatasaray", "VfB Stuttgart", oddsId(10), GALATASARAY, "Q4512", "RAMS Park, İstanbul", "UEFA Şampiyonlar Ligi"],
    ["2027-01-21", "Real Madrid", "Arsenal", "ucl-7-2@fixtur.test", REAL_MADRID, "Q9617", "Santiago Bernabéu", "UEFA Şampiyonlar Ligi"],
    ["2027-01-21T20:00:00Z", "Aston Villa", "Besiktas JK", oddsId(20), ASTON_VILLA, BESIKTAS, "Villa Park", "UEFA Avrupa Ligi"],
    ["2027-01-22T17:45:00Z", "Leicester City", "Rapid Vienna", oddsId(31), null, "Q131215", null, "UEFA Konferans Ligi"],
    ["2027-01-22T17:45:00Z", "Olympiakos Piraeus", "Stade Rennais", oddsId(21), "Q19628", "Q19509", null, "UEFA Avrupa Ligi"],
    ["2027-01-22T20:00:00Z", "FSV Mainz", "Zrinjski", oddsId(30), MAINZ, "Q399282", "Mewa Arena", "UEFA Konferans Ligi"],
    ["2027-01-24T17:00:00Z", "Galatasaray", "Fenerbahçe", "sl-19-2@fixtur.test", GALATASARAY, FENERBAHCE, null, "Süper Lig"],
  ]);

  // /status: counts, per-source result, the names that matched nothing; no secrets, no validators, no fixtures.
  const status = await world.get("/status");
  assert.equal(status.status, 200);
  assert.equal(status.headers.get("Cache-Control"), "no-store");
  assert.deepEqual(status.json, {
    generatedAt: T0,
    ageMinutes: 110,
    windowDays: 45,
    matches: 18,
    dropped: 2,
    unmatched: ["Heidenheim", "Leicester City", "Misafir Spor", "Neverland Spor", "Nowhere FC", "PAOK Salonica"],
    sources: {
      oddsApi: { enabled: true, ok: true, fetchedAt: T0, count: 11, skipped: 1, error: null },
      fixturEs: { enabled: true, ok: true, fetchedAt: T0, count: 15, skipped: 2, error: null },
    },
  });
  assert.equal(Object.keys(status.json).length, 7);
});

test("first run: the answers of /next, exact bodies", async (t) => {
  const world = createWorld(t);
  await world.cron(T0);
  const body = (club, match) => JSON.stringify({ club, generatedAt: T0, match });
  const key = (id, competition, uefa, home, away, kickoffUtc, dateOnly, venueName) =>
    ({ id, competition, uefa, home, away, kickoffUtc, dateOnly, venueName, venueLat: null, venueLon: null });

  // Fenerbahce: Odds and the ICS file list the same match, the Odds spelling wins the tie, no feed knows the venue.
  const fener = await next(world, FENERBAHCE, { name: "timed-league-no-venue" });
  assert.equal(fener.text, body(FENERBAHCE, key(oddsId(1), "Süper Lig", false, "Kasimpasa SK", "Fenerbahce", "2026-12-18T17:00:00Z", null, null)));

  // Galatasaray and Besiktas: the same match, one as the home and one as the away team.
  const gala = await next(world, GALATASARAY);
  const besiktas = await next(world, BESIKTAS);
  const derbyDay = key(oddsId(2), "Süper Lig", false, "Galatasaray", "Besiktas JK", "2026-12-19T17:00:00Z", null, null);
  assert.equal(gala.text, body(GALATASARAY, derbyDay));
  assert.equal(besiktas.text, body(BESIKTAS, derbyDay));

  // A UEFA match: Odds has the time, the ICS file has the ground; one match with both.
  const villa = await next(world, ASTON_VILLA, { name: "uefa-with-venue" });
  assert.equal(villa.text, body(ASTON_VILLA, key(oddsId(20), "UEFA Avrupa Ligi", true, "Aston Villa", "Besiktas JK", "2027-01-21T20:00:00Z", null, "Villa Park")));
  assert.equal(world.state().matches.filter((m) => m.homeId === ASTON_VILLA).length, 1, "the two sources disagree by 2 h 15 min: still one match");

  // No match known, and a club that is not in the catalog.
  const none = await next(world, HATAYSPOR, { name: "no-match" });
  assert.equal(none.text, body(HATAYSPOR, null));
  const unknown = await world.get("/next?club=Q1");
  assert.equal(unknown.status, 400);
  assert.equal(unknown.text, '{"error":"unknown club"}');
  assert.equal(unknown.headers.get("Cache-Control"), "no-store");
  for (const bad of ["/next", "/next?club=", "/next?club=fenerbahce", "/next?club=Q6601875%27--"]) assert.equal((await world.get(bad)).status, 400, bad);

  // Day only: the ICS file lists the day, nobody lists a time.
  const konya = await next(world, KONYASPOR, { name: "date-only" });
  assert.equal(konya.json.match.dateOnly, "2026-12-20");
  assert.equal(konya.json.match.kickoffUtc, null);

  // Midnight placeholders: the league one (both sources) and the UEFA one (with the ground).
  const alanya = await next(world, ALANYASPOR, { name: "placeholder-midnight" });
  assert.deepEqual(alanya.json.match, key(oddsId(3), "Süper Lig", false, "Alanyaspor", "Antalyaspor", null, "2026-12-21", null));
  const madrid = await next(world, REAL_MADRID, { name: "uefa-placeholder-midnight" });
  assert.deepEqual(madrid.json.match, key("ucl-7-2@fixtur.test", "UEFA Şampiyonlar Ligi", true, "Real Madrid", "Arsenal", null, "2027-01-21", "Santiago Bernabéu"));

  // Turkish letters in the team spelling, a folded SUMMARY line, a Turkish Cup match (only fixtur.es has the cup).
  const goztepe = await next(world, GOZTEPE, { name: "turkish-letters" });
  assert.deepEqual(goztepe.json.match, key("tk-5-1@fixtur.test", "Türkiye Kupası", false, "Göztepe", "Genclerbirligi", "2026-12-23T17:00:00Z", null, null));

  // Trabzonspor: yesterday's row carries a score (finished, dropped); the answer is the match after it.
  const trabzon = await next(world, TRABZONSPOR, { name: "finished-then-next" });
  assert.deepEqual(trabzon.json.match, key("sl-18-5@fixtur.test", "Süper Lig", false, "Samsunspor", "Trabzonspor", "2026-12-22T17:00:00Z", null, null));
  assert.equal(world.state().matches.some((m) => m.home === "Trabzonspor" || m.away === "Bodrum-Spor"), false);

  // The same match, spelled differently by the two sources (FSV Mainz / Zrinjski against Mainz / Zrinjski Mostar): one match.
  const mainz = await next(world, MAINZ, { name: "merged-different-spellings" });
  assert.deepEqual(mainz.json.match, key(oddsId(30), "UEFA Konferans Ligi", true, "FSV Mainz", "Zrinjski", "2027-01-22T20:00:00Z", null, "Mewa Arena"));
  assert.equal(world.state().matches.filter((m) => m.homeId === MAINZ).length, 1);
  assert.equal((await next(world, "Q399282")).json.match.id, oddsId(30));
});

test("later in the day and later in the season: the next match follows the clock", async (t) => {
  const world = createWorld(t);
  await world.cron(T0);

  // Kasimpasa - Fenerbahce is still "next" for 3 hours after its kick-off, then the derby (Fenerbahce listed home) is.
  assert.equal((await next(world, FENERBAHCE, { at: "2026-12-18T19:59:59Z" })).json.match.id, oddsId(1));
  const after = await next(world, FENERBAHCE, { at: "2026-12-18T21:30:00Z", name: "after-kickoff" });
  assert.equal(after.json.match.id, oddsId(5));
  assert.equal(after.json.match.home, "Fenerbahce");
  assert.equal(after.json.match.away, "Galatasaray");

  // Galatasaray after its own Saturday match: the derby with Fenerbahce as the home team (Kadikoy), then the return game.
  const gala = await next(world, GALATASARAY, { at: "2026-12-20T00:00:00Z", name: "away-in-the-derby" });
  assert.equal(gala.json.match.home, "Fenerbahce");
  assert.equal(gala.json.match.away, "Galatasaray");
  assert.equal(gala.json.match.kickoffUtc, "2027-01-03T17:00:00Z");
  const returnGame = world.state().matches.find((m) => m.id === "sl-19-2@fixtur.test");
  assert.equal(returnGame.home, "Galatasaray");
  assert.equal(returnGame.away, "Fenerbahçe");
  assert.equal((await next(world, GALATASARAY, { at: "2027-01-03T21:00:00Z" })).json.match.id, oddsId(10));

  // A date-only match counts through its UTC day, a club without more matches gets null.
  assert.equal((await next(world, KONYASPOR, { at: "2026-12-20T23:00:00Z" })).json.match.dateOnly, "2026-12-20");
  assert.equal((await next(world, KONYASPOR, { at: "2026-12-20T23:59:59Z" })).json.match.dateOnly, "2026-12-20");
  assert.equal((await next(world, KONYASPOR, { at: "2026-12-21T00:00:00Z" })).json.match, null);
});

test("GET and HEAD, the odd requests, through the real default export", async (t) => {
  const world = createWorld(t);
  await world.cron(T0);
  const head = await world.get(`/next?club=${FENERBAHCE}`, { method: "HEAD" });
  assert.equal(head.status, 200);
  assert.equal(head.text, "");
  assert.equal(head.headers.get("Cache-Control"), "public, max-age=300");
  for (const [method, path, status] of [["POST", "/next?club=Q6601875", 405], ["GET", "/", 404], ["GET", "/refresh", 404], ["DELETE", "/status", 405]]) {
    assert.equal((await world.get(path, { method })).status, status, `${method} ${path}`);
  }
  // Nothing about callers reaches the console or the KV: only the one state value exists, no counters.
  assert.deepEqual([...world.kv.data.keys()], ["state:v1"]);
  assert.equal(world.kv.puts.length, 1);
  assert.deepEqual(world.console, []);
});

// ---------------------------------------------------------------------------------------------------------------------
// Second run: 304
// ---------------------------------------------------------------------------------------------------------------------

test("second run 12 hours later: fixtur.es answers 304, the state is unchanged apart from the clock", async (t) => {
  const world = createWorld(t);
  await world.cron(T0);
  const first = world.state();

  const second = "2026-12-18T18:10:00Z";
  await world.cron(second);
  const fixturCalls = world.calls.filter((c) => c.url.startsWith("https://ics.fixtur.es/"));
  assert.equal(fixturCalls.length, 5);
  for (const call of fixturCalls) {
    const file = /league\/([a-z-]+)\.ics/.exec(call.url)[1];
    assert.equal(call.headers["if-none-match"], ICS_ETAG(file));
    assert.equal(call.headers["if-modified-since"], ICS_MODIFIED);
  }
  assert.equal(world.calls.filter((c) => c.url.startsWith("https://api.the-odds-api.com/")).length, 4);

  const state = world.state();
  assert.equal(state.generatedAt, second);
  assert.deepEqual(state.matches, first.matches, "a 304 keeps what was stored for the file");
  assert.equal(state.sources.fixturEs.ok, true);
  assert.equal(state.sources.fixturEs.fetchedAt, second);
  assert.equal(state.sources.fixturEs.count, 15);
  assert.equal(state.sources.fixturEs.skipped, 2, "what was skipped is remembered across a 304");
  assert.deepEqual(state.sources.fixturEs.validators["superlig"], { etag: ICS_ETAG("superlig"), lastModified: ICS_MODIFIED, at: T0 });
  assert.equal(state.dropped, first.dropped);
  assert.deepEqual(state.unmatched, first.unmatched);
  assert.equal(world.kv.puts.length, 2);

  // The answers are the same; only generatedAt moved.
  const fener = await world.get(`/next?club=${FENERBAHCE}`, { at: "2026-12-18T19:00:00Z" });
  assert.equal(fener.json.generatedAt, second);
  assert.equal(fener.json.match.id, oddsId(1));

  // A day and a half after the full download the validators are too old: the file is downloaded in full again.
  await world.cron("2026-12-19T18:10:00Z");
  const later = world.calls.filter((c) => c.url.startsWith("https://ics.fixtur.es/"));
  for (const call of later) assert.equal(call.headers["if-none-match"], undefined, call.url);
  assert.equal(world.state().sources.fixturEs.validators["superlig"].at, "2026-12-19T18:10:00Z");
});

// ---------------------------------------------------------------------------------------------------------------------
// Failures
// ---------------------------------------------------------------------------------------------------------------------

test("a source that fails keeps its previous matches for 3 days, then they go; the run never loses the other sources", async (t) => {
  const world = createWorld(t);
  await world.cron(T0);

  // 18:10: the Champions League answers 500, the Europa League breaks the connection (its error text contains the URL and
  // the key: neither may be kept). The other two Odds sports and all fixtur.es files are fine.
  world.feeds.odds[CL] = { status: 500 };
  world.feeds.odds[EL] = "network";
  await world.cron("2026-12-18T18:10:00Z");
  let state = world.state();
  assert.equal(state.sources.oddsApi.ok, false);
  assert.equal(state.sources.oddsApi.error, "HTTP 500 (soccer_uefa_champs_league); network error (soccer_uefa_europa_league)");
  assert.equal(state.sources.oddsApi.fetchedAt, "2026-12-18T18:10:00Z", "the other sports were fetched");
  assert.equal(state.sources.oddsApi.count, 11, "the failed sports kept their fixtures");
  assert.equal(state.sources.oddsApi.units[CL].ok, false);
  assert.equal(state.sources.oddsApi.units[CL].fetchedAt, T0, "the last good fetch of that sport is remembered");
  assert.equal(state.sources.oddsApi.units[SL].ok, true);
  assert.equal(state.sources.fixturEs.ok, true);
  assert.equal(state.matches.length, 18);
  assert.equal((await next(world, ASTON_VILLA, { at: "2026-12-18T19:00:00Z" })).json.match.id, oddsId(20));

  let status = (await world.get("/status", { at: "2026-12-18T19:00:00Z" })).json;
  assert.equal(status.sources.oddsApi.ok, false);
  assert.equal(status.sources.oddsApi.error, "HTTP 500 (soccer_uefa_champs_league); network error (soccer_uefa_europa_league)");
  assert.equal(status.sources.fixturEs.ok, true);

  // Three days and a bit after their last good fetch the two sports lose their Odds fixtures; the ICS copy of the same
  // matches (listed there too) takes over, so Aston Villa keeps its match, now with the ICS id.
  await world.cron("2026-12-21T07:10:00Z");
  state = world.state();
  assert.equal(state.sources.oddsApi.units[CL].fetchedAt, T0);
  assert.equal(state.sources.oddsApi.count, 5, "Sat and Sun matches are behind us; 3 league + 2 Conference League matches are left");
  const villa = await next(world, ASTON_VILLA, { at: "2026-12-21T08:00:00Z" });
  assert.equal(villa.json.match.id, "uel-7-1@fixtur.test");
  assert.equal(villa.json.match.venueName, "Villa Park");
  assert.equal(villa.json.match.home, "Aston Villa");
  assert.equal(villa.json.match.away, "Beşiktaş");
  assert.equal((await next(world, "Q75729", { at: "2026-12-21T08:00:00Z" })).json.match, null, "Sporting Lisbon: only the Odds API had it");

  // Everything fails and nothing is young enough to keep: the run throws (a failed cron on the dashboard), the stored state stays.
  for (const sport of [SL, CL, EL, CF]) world.feeds.odds[sport] = { status: 401 };
  for (const file of Object.keys(world.feeds.ics)) world.feeds.ics[file] = { status: 503 };
  const before = world.kv.data.get("state:v1");
  const putsBefore = world.kv.puts.length;
  await assert.rejects(world.cron("2026-12-26T06:10:00Z"), (error) => {
    assert.match(error.message, /every enabled source failed/);
    assert.doesNotMatch(error.message, new RegExp(ODDS_KEY));
    assert.doesNotMatch(error.message, /https?:/);
    return true;
  });
  assert.equal(world.kv.data.get("state:v1"), before);
  assert.equal(world.kv.puts.length, putsBefore);
  assert.equal((await world.get("/next?club=Q6601875", { at: "2026-12-26T08:00:00Z" })).status, 200, "the old state keeps answering");

  // The key appears nowhere: not in any stored value, any answer, any log line, any error message.
  const everything = JSON.stringify([...world.kv.data.values(), status, world.console]);
  assert.equal(everything.includes(ODDS_KEY), false);
  status = (await world.get("/status", { at: "2026-12-26T08:00:00Z" })).text;
  assert.equal(status.includes(ODDS_KEY), false);
});

test("if only fixtur.es fails, the Odds API matches stay and the fixtur.es ones are carried over for 3 days", async (t) => {
  const world = createWorld(t);
  await world.cron(T0);
  for (const file of Object.keys(world.feeds.ics)) world.feeds.ics[file] = { status: 429 };
  await world.cron("2026-12-19T06:10:00Z");
  let state = world.state();
  assert.equal(state.sources.fixturEs.ok, false);
  assert.equal(state.sources.fixturEs.error, "HTTP 429 (superlig, turkish-cup, champions-league, europa-league, uefa-conference-league)");
  assert.equal(state.sources.fixturEs.count, 15);
  assert.equal(state.matches.length, 18);
  assert.equal((await next(world, GOZTEPE, { at: "2026-12-19T08:00:00Z" })).json.match.id, "tk-5-1@fixtur.test");

  await world.cron("2026-12-21T07:10:00Z"); // more than 3 days after the last good fixtur.es fetch
  state = world.state();
  assert.equal(state.sources.fixturEs.count, 0);
  assert.equal(state.sources.oddsApi.ok, true);
  assert.equal((await next(world, GOZTEPE, { at: "2026-12-21T08:00:00Z" })).json.match, null);
  assert.equal((await next(world, FENERBAHCE, { at: "2026-12-21T08:00:00Z" })).json.match.id, oddsId(5));
});

test("a feed that answers with rubbish is a failure of that file, not a crash", async (t) => {
  const world = createWorld(t);
  world.feeds.ics.superlig = "<html>maintenance</html>"; // 200 OK, not a calendar
  world.feeds.ics["turkish-cup"] = "";
  world.feeds.odds[CF] = { status: 422 };
  await world.cron(T0);
  const state = world.state();
  assert.equal(state.sources.oddsApi.error, "HTTP 422 (soccer_uefa_europa_conference_league)");
  assert.equal(state.sources.fixturEs.ok, true, "text without events is an empty calendar, not an error");
  assert.equal(state.sources.fixturEs.units.superlig.count, 0);
  assert.equal((await next(world, FENERBAHCE)).json.match.id, oddsId(1));
  assert.equal((await next(world, GOZTEPE)).json.match, null);
});

// ---------------------------------------------------------------------------------------------------------------------
// Configuration
// ---------------------------------------------------------------------------------------------------------------------

test("without fixtur.es permission (the shipped setting) only the Odds API is asked", async (t) => {
  const world = createWorld(t, { fixturEs: "off" });
  await world.cron(T0);
  assert.deepEqual(world.calls.map((c) => c.url), ODDS_URLS);
  const state = world.state();
  assert.equal(Object.hasOwn(state.sources, "fixturEs"), false);
  assert.deepEqual(state.matches.map((m) => m.id.slice(0, 5)).filter((id) => id !== "odds:"), []);
  const status = (await world.get("/status")).json;
  assert.deepEqual(status.sources.fixturEs, { enabled: false, ok: null, fetchedAt: null, count: 0, skipped: 0, error: null });
  assert.equal(status.sources.oddsApi.enabled, true);
  // Odds only: no venue anywhere, no Turkish Cup, no day-only match from the ICS file; the placeholder is still a day.
  assert.equal((await next(world, ASTON_VILLA)).json.match.venueName, null);
  assert.equal((await next(world, GOZTEPE)).json.match, null);
  assert.equal((await next(world, ALANYASPOR)).json.match.dateOnly, "2026-12-21");
});

test("the key can travel in a header instead of the URL (ODDS_API_AUTH = header)", async (t) => {
  const world = createWorld(t, { fixturEs: "off", env: { ODDS_API_AUTH: "header" } });
  await world.cron(T0);
  assert.equal(world.calls.length, 4);
  for (const call of world.calls) {
    assert.equal(call.headers["x-api-key"], ODDS_KEY);
    assert.equal(call.url.includes(ODDS_KEY), false);
    assert.match(call.url, /^https:\/\/api\.the-odds-api\.com\/v4\/sports\/[a-z_]+\/events\?dateFormat=iso$/);
  }
  assert.equal(world.state().matches.length, 11);
  assert.equal(JSON.stringify([...world.kv.data.values(), world.console]).includes(ODDS_KEY), false);
});

test("a quota surprise (x-requests-last not 0) stops the Odds calls of the run and is reported", async (t) => {
  const world = createWorld(t, { fixturEs: "off" });
  await world.cron(T0);
  const fetched = globalThis.fetch;
  let seen = 0;
  t.mock.method(globalThis, "fetch", async (url, init) => {
    const response = await fetched(url, init);
    seen += 1;
    if (seen !== 2) return response;
    return new Response(await response.text(), { status: 200, headers: { "x-requests-last": "1", "x-requests-remaining": "499" } });
  });
  await world.cron("2026-12-18T18:10:00Z");
  assert.equal(seen, 2, "no third call after the guard fired");
  const state = world.state();
  assert.match(state.sources.oddsApi.error, /x-requests-last was not 0/);
  assert.match(state.sources.oddsApi.error, /stopped by the quota guard/);
  assert.equal(state.sources.oddsApi.units[SL].ok, true);
  assert.equal(state.sources.oddsApi.units[CL].ok, false);
  assert.equal(state.sources.oddsApi.count, 11, "the sports that were not asked keep their matches");
});

test("nothing configured: the run does nothing, says so in one fixed line, and /next says 'no data yet'", async (t) => {
  const world = createWorld(t, { fixturEs: "off", env: { ODDS_API_KEY: undefined } });
  await world.cron(T0);
  assert.deepEqual(world.calls, []);
  assert.equal(world.kv.puts.length, 0);
  assert.deepEqual(world.console, ["match-fixtures-worker: no source is enabled (ODDS_API_KEY or FIXTURES_ICS), nothing to do"]);
  const answer = await world.get(`/next?club=${FENERBAHCE}`);
  assert.equal(answer.status, 503);
  assert.equal(answer.headers.get("Retry-After"), "900");
  assert.deepEqual(answer.json, { error: "no data yet" });
  const status = (await world.get("/status")).json;
  assert.equal(status.generatedAt, null);
  assert.equal(status.sources.oddsApi.enabled, false);
});

test("POST /refresh runs the same refresh (the way to start the first run), and only with the right token", async (t) => {
  const world = createWorld(t, { env: { REFRESH_TOKEN: TOKEN } });
  const wrong = await world.get("/refresh", { method: "POST", headers: { Authorization: "Bearer nope" } });
  assert.equal(wrong.status, 401);
  assert.equal(world.calls.length, 0);
  assert.equal((await world.get("/refresh", { method: "POST" })).status, 401);
  const ok = await world.get("/refresh", { method: "POST", headers: { Authorization: `Bearer ${TOKEN}` } });
  assert.equal(ok.status, 200);
  assert.equal(ok.text, '{"ok":true}');
  assert.equal(world.state().matches.length, 18);
  assert.equal((await next(world, FENERBAHCE)).json.match.id, oddsId(1));

  // Every source down and no state to keep: 500, with the fixed reason (so the first run's failure can be understood).
  const broken = createWorld(t, { env: { REFRESH_TOKEN: TOKEN }, odds: { [SL]: { status: 401 }, [CL]: { status: 401 }, [EL]: { status: 401 }, [CF]: { status: 401 } },
    ics: { superlig: "network", "turkish-cup": "network", "champions-league": "network", "europa-league": "network", "uefa-conference-league": "network" } });
  const failed = await broken.get("/refresh", { method: "POST", headers: { Authorization: `Bearer ${TOKEN}` } });
  assert.equal(failed.status, 500);
  const answer = JSON.parse(failed.text);
  assert.equal(answer.error, "refresh failed");
  assert.match(answer.detail, /^every enabled source failed and nothing could be carried over \(oddsApi: HTTP 401 \(.*\); fixturEs: network error \(/);
  assert.equal(failed.text.includes(ODDS_KEY) || failed.text.includes(TOKEN), false);
  assert.equal(broken.state(), null);
});

// ---------------------------------------------------------------------------------------------------------------------
// Golden files
// ---------------------------------------------------------------------------------------------------------------------

test("test/golden holds exactly the files this test checks (nothing stale, nothing missing)", () => {
  // Runs last: node:test runs the tests of a file in order, and goldenNames is filled by the tests above.
  const expected = [...goldenNames].sort();
  assert.ok(expected.length >= 11, `only ${expected.length} golden names were used`);
  if (process.env.UPDATE_GOLDEN === "1") return;
  assert.deepEqual(readdirSync(GOLDEN_DIR).sort(), expected);
});
