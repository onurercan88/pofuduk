import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import worker, { constantTimeEqual, handleRequest, runRefresh } from "../src/index.js";
import {
  KEY, NOW, at, clubIndex, fakeFetch, fakeKv, fakeParsers, fixture, jsonResponse, sourceFetch, statusResponse, stateOf,
} from "./core-support.js";

const realCatalog = JSON.parse(readFileSync(fileURLToPath(new URL("../../club-catalog/out/clubs.json", import.meta.url)), "utf8"));

const TOKEN = "refresh-token-abcdef-0123456789";
const request = (path, init) => new Request(`https://match-fixtures.example.workers.dev${path}`, init);
const stateKv = (matches, extra) => fakeKv({ "state:v1": JSON.stringify(stateOf(matches, extra)) });

/** One request through handleRequest with the small test catalog and a fixed clock. */
function call(path, { kv = fakeKv(), env = {}, init, deps = {} } = {}) {
  return handleRequest(request(path, init), { FIXTURES: kv, ...env }, { now: NOW, clubIndex, ...deps });
}

const body = async (response) => JSON.parse(await response.text());

const MATCH = fixture({ id: "m1", venueName: "Kadıköy" });
const CONTRACT_KEYS = ["id", "competition", "uefa", "home", "away", "kickoffUtc", "dateOnly", "venueName", "venueLat", "venueLon"];

// ---------------------------------------------------------------------------------------------------------------------
// GET /next
// ---------------------------------------------------------------------------------------------------------------------

test("GET /next: the club's next match, exactly the documented answer", async () => {
  const response = await call("/next?club=Q1", { kv: stateKv([MATCH]) });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("Content-Type"), "application/json; charset=utf-8");
  assert.equal(response.headers.get("Cache-Control"), "public, max-age=300");
  const answer = await body(response);
  assert.deepEqual(Object.keys(answer), ["club", "generatedAt", "match"]);
  assert.equal(answer.club, "Q1");
  assert.equal(answer.generatedAt, "2026-12-18T06:00:00Z");
  assert.deepEqual(Object.keys(answer.match), CONTRACT_KEYS);
  assert.deepEqual(answer.match, {
    id: "m1", competition: "Süper Lig", uefa: false, home: "Fenerbahçe", away: "Galatasaray",
    kickoffUtc: "2026-12-19T17:00:00Z", dateOnly: null, venueName: "Kadıköy", venueLat: null, venueLon: null,
  });
});

test("GET /next: a date-only match, an away match and a match without venue: keys stay, values are null", async () => {
  const dateOnly = fixture({ id: "d", kickoffUtc: null, dateOnly: "2026-12-20", venueName: null, competition: null, home: "Beşiktaş", away: "Fenerbahçe", homeId: "Q3", awayId: "Q1" });
  const answer = await body(await call("/next?club=Q1", { kv: stateKv([dateOnly]) }));
  assert.deepEqual(Object.keys(answer.match), CONTRACT_KEYS);
  assert.equal(answer.match.kickoffUtc, null);
  assert.equal(answer.match.dateOnly, "2026-12-20");
  assert.equal(answer.match.venueName, null);
  assert.equal(answer.match.competition, null);
  assert.equal(answer.match.venueLat, null);
  assert.equal(answer.match.venueLon, null);
});

test("GET /next: what is stored for the Worker's own use does not leave it", async () => {
  const text = await (await call("/next?club=Q1", { kv: stateKv([MATCH]) })).text();
  assert.doesNotMatch(text, /homeId|awayId|finished|sources|validators/);
});

test("GET /next: a club with no known match gets match: null", async () => {
  const response = await call("/next?club=Q5", { kv: stateKv([MATCH]) });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("Cache-Control"), "public, max-age=300");
  assert.deepEqual(await body(response), { club: "Q5", generatedAt: "2026-12-18T06:00:00Z", match: null });
});

test("GET /next: the clock decides which match is next (a match is over 3 hours after kick-off)", async () => {
  const first = fixture({ id: "first", kickoffUtc: "2026-12-18T12:00:00Z" });
  const second = fixture({ id: "second", kickoffUtc: "2026-12-25T17:00:00Z" });
  const kv = stateKv([first, second]);
  assert.equal((await body(await call("/next?club=Q1", { kv, deps: { now: at("2026-12-18T14:59:59Z") } }))).match.id, "first");
  assert.equal((await body(await call("/next?club=Q1", { kv, deps: { now: () => at("2026-12-18T15:00:01Z") } }))).match.id, "second");
});

test("GET /next: only the exact query ?club=<id> is answered (no spaces, no extra or repeated parameter), before any KV read", async () => {
  const kv = stateKv([MATCH]);
  assert.equal((await body(await call("/next?club=Q1", { kv }))).club, "Q1");
  for (const path of ["/next?club=%20Q1%20", "/next?club=Q1%09", "/next?club=Q1&club=Q2", "/next?club=Q2&club=Q1", "/next?x=1&club=Q1&y=2",
    "/next?club=Q1&x=1", "/next?x=1", "/next?Club=Q1", "/next?club[]=Q1", "/next?club=Q1&"]) {
    const response = await call(path, { kv });
    assert.equal(response.status, 400, path);
    assert.deepEqual(await body(response), { error: "unknown club" }, path);
  }
  assert.equal(kv.gets.length, 1, "only the one valid request read the state");
});

test("GET /next: a missing, empty or unknown club is a 400 and the state is not even read", async () => {
  const kv = stateKv([MATCH]);
  for (const path of ["/next", "/next?club=", "/next?club=%20%20", "/next?club=Q999", "/next?club=q1", "/next?club=Q1%20OR%201",
    "/next?club=manual:nope", "/next?club=..%2Fetc", "/next?clubs=Q1", "/next?club=Q1Q2", "/next?club=%00"]) {
    const response = await call(path, { kv });
    assert.equal(response.status, 400, path);
    assert.deepEqual(await body(response), { error: "unknown club" }, path);
    assert.equal(response.headers.get("Content-Type"), "application/json; charset=utf-8");
    assert.equal(response.headers.get("Cache-Control"), "no-store");
  }
  assert.equal(kv.gets.length, 0);
});

test("GET /next: no state yet is a 503 with Retry-After 900, never cached", async () => {
  for (const kv of [fakeKv(), fakeKv({ "state:v1": "corrupt {" }), fakeKv({ "state:v1": JSON.stringify({ version: 2 }) })]) {
    const response = await call("/next?club=Q1", { kv });
    assert.equal(response.status, 503);
    assert.equal(response.headers.get("Retry-After"), "900");
    assert.equal(response.headers.get("Cache-Control"), "no-store");
    assert.equal(response.headers.get("Content-Type"), "application/json; charset=utf-8");
    assert.deepEqual(await body(response), { error: "no data yet" });
  }
});

test("a KV error is a 500 'temporarily unavailable' without any detail", async () => {
  const kv = fakeKv();
  kv.failGet = new Error("KV GET failed: namespace 1234 apiKey=" + KEY + " https://secret.example/");
  for (const path of ["/next?club=Q1", "/status"]) {
    const response = await call(path, { kv });
    assert.equal(response.status, 500, path);
    assert.equal(response.headers.get("Cache-Control"), "no-store");
    assert.equal(response.headers.get("Content-Type"), "application/json; charset=utf-8");
    const text = await response.text();
    assert.deepEqual(JSON.parse(text), { error: "temporarily unavailable" });
    assert.doesNotMatch(text, /KV GET|1234|secret|apiKey/);
  }
  const unbound = await handleRequest(request("/next?club=Q1"), {}, { now: NOW, clubIndex });
  assert.equal(unbound.status, 500);
  assert.deepEqual(await body(unbound), { error: "temporarily unavailable" });
});

// ---------------------------------------------------------------------------------------------------------------------
// HEAD, methods, paths
// ---------------------------------------------------------------------------------------------------------------------

test("HEAD answers like GET without a body", async () => {
  const kv = stateKv([MATCH]);
  for (const path of ["/next?club=Q1", "/next?club=Q999", "/status", "/nothing"]) {
    const get = await call(path, { kv });
    const head = await call(path, { kv, init: { method: "HEAD" } });
    assert.equal(head.status, get.status, path);
    assert.equal(head.headers.get("Content-Type"), get.headers.get("Content-Type"), path);
    assert.equal(head.headers.get("Cache-Control"), get.headers.get("Cache-Control"), path);
    assert.equal(await head.text(), "", path);
  }
  const noState = await call("/next?club=Q1", { init: { method: "HEAD" } });
  assert.equal(noState.status, 503);
  assert.equal(noState.headers.get("Retry-After"), "900");
});

test("other methods on /next and /status are 405 with Allow: GET, HEAD", async () => {
  for (const method of ["POST", "PUT", "DELETE", "PATCH", "OPTIONS"]) {
    for (const path of ["/next?club=Q1", "/status"]) {
      const response = await call(path, { kv: stateKv([MATCH]), init: { method, body: method === "POST" || method === "PUT" || method === "PATCH" ? "x" : undefined } });
      assert.equal(response.status, 405, `${method} ${path}`);
      assert.equal(response.headers.get("Allow"), "GET, HEAD");
      assert.equal(response.headers.get("Content-Type"), "application/json; charset=utf-8");
      assert.equal(response.headers.get("Cache-Control"), "no-store");
      assert.deepEqual(await body(response), { error: "method not allowed" });
    }
  }
});

test("any other path is a 404", async () => {
  for (const path of ["/", "/nope", "/next/", "/NEXT", "/status/", "/next.json", "/admin", "/refresh", "/refresh/", "//next", "/next%2F"]) {
    for (const method of ["GET", "POST"]) {
      const response = await call(path, { init: { method } });
      assert.equal(response.status, 404, `${method} ${path}`);
      assert.deepEqual(await body(response), { error: "not found" });
      assert.equal(response.headers.get("Content-Type"), "application/json; charset=utf-8");
      assert.equal(response.headers.get("Cache-Control"), "no-store");
    }
  }
});

test("no CORS headers, no cookies, no caching of anything but a good /next", async () => {
  const kv = stateKv([MATCH]);
  const answers = [
    await call("/next?club=Q1", { kv }), await call("/next?club=Q5", { kv }), await call("/next?club=nope", { kv }), await call("/next?club=Q1"),
    await call("/status", { kv }), await call("/x", { kv }), await call("/next?club=Q1", { kv, init: { method: "POST" } }),
    await call("/next?club=Q1", { kv, init: { headers: { Origin: "https://evil.example", Cookie: "a=b", Authorization: "Bearer x" } } }),
  ];
  for (const response of answers) {
    for (const name of response.headers.keys()) assert.doesNotMatch(name, /^(access-control-|set-cookie)/i, name);
    assert.equal(response.headers.get("Content-Type"), "application/json; charset=utf-8");
  }
  assert.deepEqual(answers.map((r) => r.headers.get("Cache-Control")), [
    "public, max-age=300", "public, max-age=300", "no-store", "no-store", "no-store", "no-store", "no-store", "public, max-age=300",
  ]);
});

test("a request is not logged: nothing goes to the console", async (t) => {
  const lines = [];
  for (const name of ["log", "info", "warn", "error", "debug"]) t.mock.method(console, name, (...a) => lines.push(a.join(" ")));
  const kv = stateKv([MATCH]);
  await call("/next?club=Q1", { kv });
  await call("/next?club=bad", { kv });
  await call("/status", { kv });
  kv.failGet = new Error("boom");
  await call("/next?club=Q1", { kv });
  assert.deepEqual(lines, []);
});

// ---------------------------------------------------------------------------------------------------------------------
// GET /status
// ---------------------------------------------------------------------------------------------------------------------

test("GET /status: counts, ages and per-source state; no secret, no validator, no fixture", async () => {
  const state = stateOf([MATCH, fixture({ id: "m2", kickoffUtc: "2026-12-20T17:00:00Z" })], {
    generatedAt: "2026-12-18T08:30:00Z", windowDays: 30, dropped: 4, unmatched: ["Foo United"],
    sources: {
      oddsApi: {
        ok: true, fetchedAt: "2026-12-18T08:30:00Z", count: 2, skipped: 0, error: null,
        validators: { x: { etag: '"etag-should-not-show"' } }, fixtures: [MATCH], units: {},
      },
    },
  });
  const kv = fakeKv({ "state:v1": JSON.stringify(state) });
  const env = { ODDS_API_KEY: KEY, REFRESH_TOKEN: TOKEN, FIXTURES_ICS: "off" };
  const response = await call("/status", { kv, env });
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("Content-Type"), "application/json; charset=utf-8");
  assert.equal(response.headers.get("Cache-Control"), "no-store");
  const text = await response.text();
  assert.deepEqual(JSON.parse(text), {
    generatedAt: "2026-12-18T08:30:00Z", ageMinutes: 90, windowDays: 30, matches: 2, dropped: 4, unmatched: ["Foo United"],
    sources: {
      oddsApi: { enabled: true, ok: true, fetchedAt: "2026-12-18T08:30:00Z", count: 2, skipped: 0, error: null },
      fixturEs: { enabled: false, ok: null, fetchedAt: null, count: 0, skipped: 0, error: null },
    },
  });
  for (const secret of [KEY, TOKEN, "etag-should-not-show", "validators", "Kadıköy"]) assert.equal(text.includes(secret), false, secret);
});

test("GET /status without a state still answers, and shows what is switched on", async () => {
  const response = await call("/status", { env: { ODDS_API_KEY: KEY, FIXTURES_ICS: "on", WINDOW_DAYS: "20" } });
  assert.equal(response.status, 200);
  assert.deepEqual(await body(response), {
    generatedAt: null, ageMinutes: null, windowDays: 20, matches: 0, dropped: 0, unmatched: [],
    sources: {
      oddsApi: { enabled: true, ok: null, fetchedAt: null, count: 0, skipped: 0, error: null },
      fixturEs: { enabled: true, ok: null, fetchedAt: null, count: 0, skipped: 0, error: null },
    },
  });
});

test("GET /status shows a failed source's error and a stale state's age", async () => {
  const state = stateOf([], {
    generatedAt: "2026-12-17T10:00:00Z",
    sources: { oddsApi: { ok: false, fetchedAt: "2026-12-17T10:00:00Z", count: 0, skipped: 0, error: "HTTP 401 (soccer_turkey_super_league)", validators: {}, fixtures: [], units: {} } },
  });
  const answer = await body(await call("/status", { kv: fakeKv({ "state:v1": JSON.stringify(state) }), env: { ODDS_API_KEY: KEY } }));
  assert.equal(answer.ageMinutes, 1440);
  assert.equal(answer.sources.oddsApi.ok, false);
  assert.equal(answer.sources.oddsApi.error, "HTTP 401 (soccer_turkey_super_league)");
});

// ---------------------------------------------------------------------------------------------------------------------
// the bundled catalog
// ---------------------------------------------------------------------------------------------------------------------

test("with the bundled catalog every club id is accepted and anything else is refused", async () => {
  const kv = stateKv([]);
  const env = { FIXTURES: kv };
  for (const club of realCatalog.clubs) {
    const response = await handleRequest(request(`/next?club=${encodeURIComponent(club.id)}`), env, { now: NOW });
    assert.equal(response.status, 200, club.id);
    assert.equal((await body(response)).club, club.id);
  }
  assert.equal(realCatalog.clubs.length, 652);
  for (const id of ["Q1", "Q6601875x", "6601875", "manual:nobody"]) {
    assert.equal((await handleRequest(request(`/next?club=${id}`), env, { now: NOW })).status, 400, id);
  }
});

test("the default export serves /next from the bundled catalog and the system clock", async () => {
  // Asked for Aston Villa: a Turkish club may have a cup match of src/hand-kept.js first, whenever this runs.
  const far = fixture({ id: "far", kickoffUtc: "2099-06-01T17:00:00Z", homeId: "Q6601875", awayId: "Q18711" });
  const response = await worker.fetch(request("/next?club=Q18711"), { FIXTURES: stateKv([far]) });
  assert.equal(response.status, 200);
  assert.equal((await body(response)).match.id, "far");
});

// ---------------------------------------------------------------------------------------------------------------------
// POST /refresh
// ---------------------------------------------------------------------------------------------------------------------

const refreshDeps = (extra = {}) => ({
  fetch: sourceFetch({ odds: { soccer_turkey_super_league: [{ home: "Fenerbahçe", away: "Galatasaray", kickoffUtc: "2026-12-19T17:00:00Z" }] } }),
  parsers: fakeParsers,
  ...extra,
});
const post = (token) => ({ method: "POST", headers: token === undefined ? {} : { Authorization: token } });

test("POST /refresh does not exist without REFRESH_TOKEN", async () => {
  for (const method of ["POST", "GET", "PUT"]) {
    for (const env of [{ ODDS_API_KEY: KEY }, { REFRESH_TOKEN: "" }, { REFRESH_TOKEN: 5 }]) {
      const response = await call("/refresh", { env, init: { method, headers: { Authorization: `Bearer ${TOKEN}` } } });
      assert.equal(response.status, 404, `${method} ${JSON.stringify(env)}`);
      assert.deepEqual(await body(response), { error: "not found" });
    }
  }
});

test("POST /refresh: only POST, only with the right bearer token", async () => {
  const env = { REFRESH_TOKEN: TOKEN, ODDS_API_KEY: KEY };
  const get = await call("/refresh", { env });
  assert.equal(get.status, 405);
  assert.equal(get.headers.get("Allow"), "POST");

  for (const authorization of [undefined, "", "Bearer", "Bearer ", `Bearer ${TOKEN}x`, `Bearer x${TOKEN}`, `Bearer ${TOKEN.toUpperCase()}`,
    `Basic ${TOKEN}`, TOKEN, `Token ${TOKEN}`, "Bearer wrong", `Bearer  ${TOKEN}`]) {
    const kv = fakeKv();
    const fetch = refreshDeps().fetch;
    const response = await call("/refresh", { kv, env, init: post(authorization), deps: { ...refreshDeps(), fetch } });
    assert.equal(response.status, 401, String(authorization));
    assert.deepEqual(await body(response), { error: "unauthorized" });
    assert.equal(response.headers.get("WWW-Authenticate"), "Bearer");
    assert.equal(response.headers.get("Cache-Control"), "no-store");
    assert.equal(kv.puts.length, 0);
    assert.equal(fetch.calls.length, 0);
  }
});

test("POST /refresh with the token runs the same refresh as the cron", async () => {
  const kv = fakeKv();
  const deps = refreshDeps();
  const response = await call("/refresh", { kv, env: { REFRESH_TOKEN: TOKEN, ODDS_API_KEY: KEY }, init: post(`Bearer ${TOKEN}`), deps });
  assert.equal(response.status, 200);
  assert.deepEqual(await body(response), { ok: true });
  assert.equal(response.headers.get("Content-Type"), "application/json; charset=utf-8");
  assert.equal(response.headers.get("Cache-Control"), "no-store");
  assert.equal(deps.fetch.calls.length, 4);
  assert.equal(kv.puts.length, 1);
  assert.equal(kv.state().matches.length, 1);
  assert.equal(kv.state().generatedAt, "2026-12-18T10:00:00Z");
  // and /next can answer from what it wrote
  const next = await call("/next?club=Q1", { kv });
  assert.equal((await body(next)).match.home, "Fenerbahçe");
});

test("POST /refresh: the scheme name may be in any case", async () => {
  const response = await call("/refresh", { kv: fakeKv(), env: { REFRESH_TOKEN: TOKEN, ODDS_API_KEY: KEY }, init: post(`bearer ${TOKEN}`), deps: refreshDeps() });
  assert.equal(response.status, 200);
});

test("POST /refresh: a failed refresh is 500 with the fixed reason (never a key or token); an unconfigured one says so", async (t) => {
  const failing = refreshDeps({ fetch: fakeFetch(() => statusResponse(401)) });
  const kv = fakeKv();
  const response = await call("/refresh", { kv, env: { REFRESH_TOKEN: TOKEN, ODDS_API_KEY: KEY }, init: post(`Bearer ${TOKEN}`), deps: failing });
  assert.equal(response.status, 500);
  const text = await response.text();
  const answer = JSON.parse(text);
  assert.equal(answer.error, "refresh failed");
  assert.match(answer.detail, /^every enabled source failed and nothing could be carried over \(oddsApi: HTTP 401 \(soccer_turkey_super_league/);
  assert.deepEqual(Object.keys(answer), ["error", "detail"]);
  assert.equal(text.includes(KEY) || text.includes(TOKEN), false);
  assert.equal(kv.puts.length, 0);

  // a KV failure gets no detail at all
  const unwritable = fakeKv();
  unwritable.failPut = new Error(`KV write failed ${KEY}`);
  const noDetail = await call("/refresh", { kv: unwritable, env: { REFRESH_TOKEN: TOKEN, ODDS_API_KEY: KEY }, init: post(`Bearer ${TOKEN}`), deps: refreshDeps() });
  assert.equal(noDetail.status, 500);
  assert.deepEqual(await body(noDetail), { error: "refresh failed" });

  const lines = [];
  t.mock.method(console, "log", (...a) => lines.push(a.join(" ")));
  const unconfigured = await call("/refresh", { kv: fakeKv(), env: { REFRESH_TOKEN: TOKEN }, init: post(`Bearer ${TOKEN}`), deps: refreshDeps() });
  assert.equal(unconfigured.status, 200);
  assert.deepEqual(await body(unconfigured), { ok: true, status: "unconfigured" });
  assert.equal(lines.length, 1);
});

test("constantTimeEqual compares whole strings", async () => {
  assert.equal(await constantTimeEqual("abc", "abc"), true);
  assert.equal(await constantTimeEqual("", ""), true);
  assert.equal(await constantTimeEqual("Çay", "Çay"), true);
  assert.equal(await constantTimeEqual("abc", "abd"), false);
  assert.equal(await constantTimeEqual("abc", "abcd"), false);
  assert.equal(await constantTimeEqual("abcd", "abc"), false);
  assert.equal(await constantTimeEqual("", "a"), false);
  assert.equal(await constantTimeEqual("a".repeat(5000), "a".repeat(4999) + "b"), false);
  assert.equal(await constantTimeEqual("a".repeat(5000), "a".repeat(5000)), true);
});

// ---------------------------------------------------------------------------------------------------------------------
// the cron entry
// ---------------------------------------------------------------------------------------------------------------------

test("the default export has a fetch and a scheduled handler", () => {
  assert.equal(typeof worker.fetch, "function");
  assert.equal(typeof worker.scheduled, "function");
});

test("runRefresh: the cron body, with everything injected", async () => {
  const kv = fakeKv();
  const result = await runRefresh({ FIXTURES: kv, ODDS_API_KEY: KEY }, { now: NOW, clubIndex, ...refreshDeps() });
  assert.deepEqual(result, { status: "ok", matches: 1 });
  assert.equal(kv.puts.length, 1);
  await assert.rejects(
    runRefresh({ FIXTURES: fakeKv(), ODDS_API_KEY: KEY }, { now: NOW, clubIndex, ...refreshDeps({ fetch: fakeFetch(() => jsonResponse({ nope: true })) }) }),
    /every enabled source failed/,
  );
});

test("runRefresh matches team names against the bundled catalog by default", async () => {
  const kv = fakeKv();
  await runRefresh({ FIXTURES: kv, ODDS_API_KEY: KEY }, { now: NOW, ...refreshDeps() });
  const [match] = kv.state().matches;
  assert.deepEqual([match.homeId, match.awayId], ["Q6601875", "Q495299"]); // Fenerbahçe, Galatasaray
});

test("Konyaspor and Erzurumspor under the feed's old names: matched, and sent with the name that released apps know", async () => {
  const kv = fakeKv();
  const events = [
    { home: "Çorum FK", away: "Torku Konyaspor", kickoffUtc: "2027-01-16T13:00:00Z" },
    { home: "Erzurum BB", away: "Trabzonspor", kickoffUtc: "2027-01-17T13:00:00Z" },
  ];
  await runRefresh({ FIXTURES: kv, ODDS_API_KEY: KEY },
    { now: NOW, fetch: sourceFetch({ odds: { soccer_turkey_super_league: events } }), parsers: fakeParsers });
  assert.deepEqual(kv.state().unmatched, []);
  const teams = async (club) => {
    const { match } = await body(await handleRequest(request(`/next?club=${club}`), { FIXTURES: kv }, { now: NOW, handKept: [] }));
    return [match.home, match.away];
  };
  assert.deepEqual(await teams("Q513840"), ["Çorum FK", "Konyaspor"]);
  assert.deepEqual(await teams("Q2426819"), ["Erzurumspor FK", "Trabzonspor"]);
  const trabzonspor = realCatalog.clubs.find((club) => club.name === "Trabzonspor").id;
  assert.deepEqual(await teams(trabzonspor), ["Erzurumspor FK", "Trabzonspor"]); // the guests get the ground too
});

test("scheduled: unconfigured is a quiet success; a total failure is a failed run", async (t) => {
  const lines = [];
  t.mock.method(console, "log", (...a) => lines.push(a.join(" ")));
  const kv = fakeKv();
  await worker.scheduled({ cron: "10 6,18 * * *" }, { FIXTURES: kv });
  assert.equal(kv.puts.length, 0);
  assert.equal(lines.length, 1);

  const network = t.mock.method(globalThis, "fetch", async () => new Response(null, { status: 500 }));
  await assert.rejects(worker.scheduled({}, { FIXTURES: fakeKv(), ODDS_API_KEY: KEY }), (error) => {
    assert.match(error.message, /every enabled source failed/);
    assert.equal(error.message.includes(KEY), false);
    return true;
  });
  assert.equal(network.mock.callCount(), 4);
  assert.ok(network.mock.calls[0].arguments[0].startsWith("https://api.the-odds-api.com/v4/sports/soccer_turkey_super_league/events"));
});
