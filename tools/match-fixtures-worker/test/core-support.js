// Shared helpers of the core tests (clubs, merge, state, refresh, handlers): a fake KV, a fake fetch, a small club
// catalog, stored-fixture builders and stand-in parsers that read JSON, so these tests pass whatever the real parsers
// (src/ics.js, src/odds.js) do. Not a test file itself.

import { createClubIndex } from "../src/clubs.js";

/** "Today" of every test. */
export const NOW = new Date("2026-12-18T10:00:00Z");
export const NOW_SECONDS = NOW.getTime() / 1000;
export const at = (text) => new Date(text);

/** A KV namespace in memory that remembers every call. */
export function fakeKv(initial = {}) {
  const kv = {
    data: new Map(Object.entries(initial)),
    gets: [],
    puts: [],
    failGet: null,
    failPut: null,
    async get(key, type) {
      kv.gets.push({ key, type });
      if (kv.failGet) throw kv.failGet;
      return kv.data.has(key) ? kv.data.get(key) : null;
    },
    async put(key, value, options) {
      kv.puts.push({ key, value, options });
      if (kv.failPut) throw kv.failPut;
      kv.data.set(key, value);
    },
    /** The state as last written (parsed), or null. */
    state() {
      const text = kv.data.get("state:v1");
      return text === undefined ? null : JSON.parse(text);
    },
  };
  return kv;
}

/** A catalog `{clubs:[...]}` from [id, name, aliases?] rows. */
export function catalogOf(rows) {
  return {
    clubs: rows.map(([id, name, aliases = []]) => ({
      id, name, aliases, stadium: { name: `${name} Stadium`, lat: 41, lon: 29, timezone: "Europe/Istanbul" },
    })),
  };
}

export const CLUB_ROWS = [
  ["Q1", "Fenerbahçe", ["Fenerbahçe Istanbul"]],
  ["Q2", "Galatasaray"],
  ["Q3", "Beşiktaş", ["Besiktas JK"]],
  ["Q4", "Kasımpaşa"],
  ["Q5", "Trabzonspor"],
  ["Q6", "Ankaragücü", ["MKE Ankaragucu"]],
];
export const CATALOG = catalogOf(CLUB_ROWS);
export const clubIndex = createClubIndex(CATALOG);

/** A stored fixture (what the state and the merge handle). */
export function fixture(overrides = {}) {
  return {
    id: "f1", competition: "Süper Lig", uefa: false, home: "Fenerbahçe", away: "Galatasaray",
    kickoffUtc: "2026-12-19T17:00:00Z", dateOnly: null, venueName: null, finished: false, homeId: "Q1", awayId: "Q2",
    ...overrides,
  };
}

/** A state value as the refresh writes it, with `matches` given. */
export function stateOf(matches, overrides = {}) {
  return { version: 1, generatedAt: "2026-12-18T06:00:00Z", windowDays: 45, matches, sources: {}, unmatched: [], dropped: 0, ...overrides };
}

// Stand-in parsers: the "ICS text" and the "Odds events" of these tests are JSON lists of
// {id?, home, away, kickoffUtc?, dateOnly?, venueName?, finished?, bad?}; `bad` entries are counted as skipped.
function expand(list, { competition, uefa }) {
  const fixtures = [];
  let skipped = 0;
  for (const e of list) {
    if (e.bad) { skipped += 1; continue; }
    fixtures.push({
      id: e.id ?? `${e.home}|${e.away}|${e.kickoffUtc ?? e.dateOnly}`,
      competition, uefa, home: e.home, away: e.away,
      kickoffUtc: e.kickoffUtc ?? null, dateOnly: e.dateOnly ?? null, venueName: e.venueName ?? null, finished: e.finished === true,
    });
  }
  return { fixtures, skipped };
}

export const fakeParsers = {
  parseIcs: (text, options) => expand(JSON.parse(text), options),
  parseOddsEvents(value, options) {
    if (!Array.isArray(value)) throw new Error("odds: not an array");
    return expand(value, options);
  },
};

/** A fetch that records its calls: `fetch.calls` is [{url, init}]. */
export function fakeFetch(handler) {
  const calls = [];
  const fn = async (url, init = {}) => {
    calls.push({ url: String(url), init });
    return handler(String(url), init, calls.length);
  };
  fn.calls = calls;
  return fn;
}

export const jsonResponse = (value, headers = {}) =>
  new Response(JSON.stringify(value), { status: 200, headers: { "Content-Type": "application/json", "x-requests-last": "0", ...headers } });
export const textResponse = (text, headers = {}) => new Response(text, { status: 200, headers });
export const statusResponse = (status, headers = {}) => new Response(null, { status, headers });

const ODDS_PATH = /\/v4\/sports\/([a-z_]+)\/events/;
const ICS_PATH = /\/v2\/league\/([a-z-]+)\.ics/;

/**
 * A fetch for both sources. `odds` maps a sport key, `ics` a file key, to a list of events (answered as 200) or a function
 * (url, init, callNumber) -> Response; anything not listed is answered with an empty list.
 */
export function sourceFetch({ odds = {}, ics = {} } = {}) {
  return fakeFetch((url, init, n) => {
    const oddsKey = ODDS_PATH.exec(url)?.[1];
    if (oddsKey !== undefined) {
      const entry = odds[oddsKey] ?? [];
      return typeof entry === "function" ? entry(url, init, n) : jsonResponse(entry);
    }
    const icsKey = ICS_PATH.exec(url)?.[1];
    if (icsKey !== undefined) {
      const entry = ics[icsKey] ?? [];
      return typeof entry === "function" ? entry(url, init, n) : textResponse(JSON.stringify(entry), { etag: `"${icsKey}-1"` });
    }
    throw new Error(`unexpected request ${url}`);
  });
}

/** Runs `body` with console.log replaced; returns the lines logged. */
export async function captureLog(t, body) {
  const lines = [];
  t.mock.method(console, "log", (...args) => lines.push(args.join(" ")));
  await body();
  return lines;
}

export const KEY = "test-odds-key-1234567890";
export const ODDS_ENV = { ODDS_API_KEY: KEY };
