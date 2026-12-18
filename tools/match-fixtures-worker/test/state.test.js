import test from "node:test";
import assert from "node:assert/strict";
import {
  CARRY_OVER_SECONDS, STATE_KEY, STATE_TTL_SECONDS, ageSeconds, canCarryOver, readSourceState, readState, statusOf, writeState,
} from "../src/state.js";
import { NOW, at, fakeKv, fixture, stateOf } from "./core-support.js";

test("the key and the expiry are the documented ones", () => {
  assert.equal(STATE_KEY, "state:v1");
  assert.equal(STATE_TTL_SECONDS, 14 * 24 * 3600);
  assert.equal(CARRY_OVER_SECONDS, 3 * 24 * 3600);
});

test("writeState: one put under state:v1 with a 14 day expiry, and what was written reads back", async () => {
  const kv = fakeKv();
  const state = stateOf([fixture()], { unmatched: ["Foo"], dropped: 2 });
  await writeState(kv, state);
  assert.equal(kv.puts.length, 1);
  assert.equal(kv.puts[0].key, "state:v1");
  assert.deepEqual(kv.puts[0].options, { expirationTtl: 1209600 });
  assert.deepEqual(JSON.parse(kv.puts[0].value), state);
  assert.deepEqual(await readState(kv), state);
  assert.equal(kv.gets[0].key, "state:v1");
});

test("readState: no value, an empty value, text that is not JSON: no state", async () => {
  assert.equal(await readState(fakeKv()), null);
  assert.equal(await readState(fakeKv({ "state:v1": "" })), null);
  assert.equal(await readState(fakeKv({ "state:v1": "not json {" })), null);
  assert.equal(await readState(fakeKv({ "state:v1": "<html>" })), null);
  assert.equal(await readState(fakeKv({ "state:v1": '{"version":1,' })), null);
});

test("readState: JSON of another shape or version: no state", async () => {
  const read = (value) => readState(fakeKv({ "state:v1": JSON.stringify(value) }));
  assert.equal(await read(null), null);
  assert.equal(await read(7), null);
  assert.equal(await read("text"), null);
  assert.equal(await read([]), null);
  assert.equal(await read({}), null);
  assert.equal(await read(stateOf([], { version: 2 })), null);
  assert.equal(await read(stateOf([], { version: "1" })), null);
  assert.equal(await read(stateOf([], { generatedAt: "yesterday" })), null);
  assert.equal(await read(stateOf([], { generatedAt: null })), null);
  assert.equal(await read(stateOf("not a list")), null);
  assert.equal(await read({ ...stateOf([]), sources: null }), null);
  assert.equal(await read({ ...stateOf([]), sources: [] }), null);
  assert.notEqual(await read(stateOf([])), null);
});

test("readState: stored fixtures of the wrong shape are dropped, the rest is kept", async () => {
  const good = fixture({ id: "good" });
  const kv = fakeKv({
    "state:v1": JSON.stringify(stateOf([
      good, null, 5, "x", [], {}, { id: "no teams" }, fixture({ id: 3 }), fixture({ kickoffUtc: null, dateOnly: null }),
      fixture({ id: "date", kickoffUtc: null, dateOnly: "2026-12-19" }),
    ])),
  });
  const state = await readState(kv);
  assert.deepEqual(state.matches.map((m) => m.id), ["good", "date"]);
});

test("readState does not hide a KV error", async () => {
  const kv = fakeKv();
  kv.failGet = new Error("KV is down");
  await assert.rejects(readState(kv), /KV is down/);
});

test("readSourceState: anything unusable becomes empty, a good value is kept", () => {
  for (const raw of [undefined, null, 5, "x", [], {}]) {
    assert.deepEqual(readSourceState(raw), {
      ok: false, fetchedAt: null, count: 0, skipped: 0, error: null, validators: {}, fixtures: [], units: {},
    }, JSON.stringify(raw));
  }
  const raw = {
    ok: true, fetchedAt: "2026-12-18T06:00:00Z", count: 2, skipped: 1, error: null,
    validators: { superlig: { etag: '"a"', lastModified: "Fri, 18 Dec 2026 05:00:00 GMT", at: "2026-12-18T06:00:00Z" }, bad: 5, empty: { etag: "" } },
    fixtures: [fixture(), { junk: true }],
    units: { superlig: { ok: true, fetchedAt: "2026-12-18T06:00:00Z", count: 2, skipped: 0, error: null, dropped: 1, unmatched: ["A", 3] }, bad: "x" },
  };
  const source = readSourceState(raw);
  assert.equal(source.ok, true);
  assert.equal(source.fixtures.length, 1);
  assert.deepEqual(Object.keys(source.units), ["superlig"]);
  assert.deepEqual(source.units.superlig.unmatched, ["A"]);
  assert.deepEqual(source.validators.superlig, { etag: '"a"', lastModified: "Fri, 18 Dec 2026 05:00:00 GMT", at: "2026-12-18T06:00:00Z" });
  assert.deepEqual(source.validators.empty, { etag: null, lastModified: null, at: null });
  assert.equal(source.validators.bad, undefined);
});

test("ageSeconds and canCarryOver: a unit is carried over up to 3 days after its last good fetch, edges included", () => {
  assert.equal(ageSeconds("2026-12-18T09:00:00Z", NOW), 3600);
  assert.equal(ageSeconds("nope", NOW), null);
  assert.equal(ageSeconds(null, NOW), null);
  const unit = (fetchedAt) => ({ ok: false, fetchedAt });
  assert.equal(canCarryOver(unit("2026-12-15T10:00:00Z"), NOW), true); // exactly 3 days
  assert.equal(canCarryOver(unit("2026-12-15T09:59:59Z"), NOW), false);
  assert.equal(canCarryOver(unit("2026-12-18T09:59:00Z"), NOW), true);
  assert.equal(canCarryOver(unit(null), NOW), false);
  assert.equal(canCarryOver(unit("garbage"), NOW), false);
  assert.equal(canCarryOver(undefined, NOW), false);
  assert.equal(canCarryOver(null, NOW), false);
});

const ENABLED = { oddsApi: true, fixturEs: false };

test("statusOf without a state still lists both sources and what is switched on", () => {
  const status = statusOf(null, { enabled: ENABLED, windowDays: 30, now: NOW });
  assert.deepEqual(status, {
    generatedAt: null, ageMinutes: null, windowDays: 30, matches: 0, dropped: 0, unmatched: [],
    sources: {
      oddsApi: { enabled: true, ok: null, fetchedAt: null, count: 0, skipped: 0, error: null },
      fixturEs: { enabled: false, ok: null, fetchedAt: null, count: 0, skipped: 0, error: null },
    },
  });
});

test("statusOf shows the counts and errors of the stored state, and nothing else", () => {
  const state = stateOf([fixture(), fixture({ id: "f2" })], {
    windowDays: 45, dropped: 3, unmatched: ["Foo", "Bar"], generatedAt: "2026-12-18T08:30:00Z",
    sources: {
      oddsApi: {
        ok: false, fetchedAt: "2026-12-18T08:30:00Z", count: 2, skipped: 1, error: "HTTP 429 (soccer_uefa_champs_league)",
        validators: { x: { etag: '"secret-looking"' } }, fixtures: [fixture()], units: { a: { ok: true } },
      },
    },
  });
  const status = statusOf(state, { enabled: ENABLED, windowDays: 30, now: NOW });
  assert.deepEqual(status, {
    generatedAt: "2026-12-18T08:30:00Z", ageMinutes: 90, windowDays: 45, matches: 2, dropped: 3, unmatched: ["Foo", "Bar"],
    sources: {
      oddsApi: { enabled: true, ok: false, fetchedAt: "2026-12-18T08:30:00Z", count: 2, skipped: 1, error: "HTTP 429 (soccer_uefa_champs_league)" },
      fixturEs: { enabled: false, ok: null, fetchedAt: null, count: 0, skipped: 0, error: null },
    },
  });
  const text = JSON.stringify(status);
  assert.doesNotMatch(text, /validators|secret-looking|etag|fixtures|units/);
});

test("statusOf: the age never goes below 0 and rounds down to whole minutes", () => {
  const generated = (generatedAt) => statusOf(stateOf([], { generatedAt }), { enabled: ENABLED, windowDays: 45, now: NOW }).ageMinutes;
  assert.equal(generated("2026-12-18T09:59:30Z"), 0);
  assert.equal(generated("2026-12-18T09:58:59Z"), 1);
  assert.equal(generated("2026-12-18T10:30:00Z"), 0); // a clock a little behind
  assert.equal(statusOf(stateOf([]), { enabled: ENABLED, windowDays: 45, now: at("2026-12-19T06:00:00Z") }).ageMinutes, 1440);
});

test("statusOf tolerates a state with missing optional parts", () => {
  const sparse = { version: 1, generatedAt: "2026-12-18T06:00:00Z", matches: [], sources: { oddsApi: "junk" } };
  const status = statusOf(sparse, { enabled: ENABLED, windowDays: 45, now: NOW });
  assert.equal(status.windowDays, 45);
  assert.equal(status.dropped, 0);
  assert.deepEqual(status.unmatched, []);
  assert.equal(status.sources.oddsApi.ok, null);
});
