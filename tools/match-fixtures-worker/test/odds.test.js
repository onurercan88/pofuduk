// Tests of src/odds.js on synthetic The Odds API answers (shape from the vendor's public documentation: a bare array of
// {id, sport_key, sport_title, commence_time, home_team, away_team}). No network, no key, no clock.

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { parseOddsEvents } from "../src/odds.js";
import { parseInstant, formatInstant } from "../src/dates.js";
import { trimSpacesAndNewlines } from "../src/ics.js";

const FIXTURE_KEYS = ["id", "competition", "uefa", "home", "away", "kickoffUtc", "dateOnly", "venueName", "finished"];
const readJson = (name) => JSON.parse(readFileSync(new URL(`./fixtures/${name}`, import.meta.url), "utf8"));

/** One event as the API sends it, with overrides. */
const ev = (overrides = {}) => ({
  id: "51baab3ec98943f452377895491bfd6a",
  sport_key: "soccer_turkey_super_league",
  sport_title: "Turkey Super League",
  commence_time: "2026-12-18T17:00:00Z",
  home_team: "Kasimpasa SK",
  away_team: "Fenerbahce",
  ...overrides,
});

const one = (overrides, options = { competition: "Süper Lig", uefa: false }) => parseOddsEvents([ev(overrides)], options);

test("reads an event of the sample answer", () => {
  const { fixtures, skipped } = parseOddsEvents(readJson("odds-events.json"), { competition: "Süper Lig", uefa: false });
  assert.equal(skipped, 0);
  assert.deepEqual(fixtures, [
    {
      id: "odds:51baab3ec98943f452377895491bfd6a", competition: "Süper Lig", uefa: false, home: "Kasimpasa SK", away: "Fenerbahce",
      kickoffUtc: "2026-12-18T17:00:00Z", dateOnly: null, venueName: null, finished: false,
    },
    {
      id: "odds:0b3f1a5c7d9e4f6a8b2c4d6e8f0a1b3c", competition: "Süper Lig", uefa: false, home: "Galatasaray", away: "Besiktas JK",
      kickoffUtc: "2026-12-19T17:00:00Z", dateOnly: null, venueName: null, finished: false,
    },
    {
      id: "odds:7c1e3a5b9d2f4e6a8c0b2d4f6a8c0e2a", competition: "Süper Lig", uefa: false, home: "Alanyaspor", away: "Antalyaspor",
      kickoffUtc: null, dateOnly: "2026-12-21", venueName: null, finished: false,
    },
    {
      id: "odds:a9c8e7d6b5a4f3e2d1c0b9a8f7e6d5c4", competition: "Süper Lig", uefa: false, home: "Galatasaray", away: "VfB Stuttgart",
      kickoffUtc: "2027-01-20T20:00:00Z", dateOnly: null, venueName: null, finished: false,
    },
  ]);
  for (const fixture of fixtures) assert.deepEqual(Object.keys(fixture), FIXTURE_KEYS);
});

test("competition and the UEFA flag come from the caller", () => {
  const uefa = one({}, { competition: "UEFA Şampiyonlar Ligi", uefa: true }).fixtures[0];
  assert.equal(uefa.competition, "UEFA Şampiyonlar Ligi");
  assert.equal(uefa.uefa, true);
  for (const options of [undefined, null, {}, { competition: 5, uefa: "yes" }, { competition: null, uefa: false }]) {
    const fixture = parseOddsEvents([ev()], options).fixtures[0];
    assert.equal(fixture.competition, null);
    assert.equal(fixture.uefa, false);
  }
});

test("a fixture is never finished and has no venue", () => {
  const fixture = one({}).fixtures[0];
  assert.equal(fixture.finished, false);
  assert.equal(fixture.venueName, null);
});

test("the id is the event id with the odds: prefix", () => {
  assert.equal(one({ id: "abc" }).fixtures[0].id, "odds:abc");
  // blanks around the id are not part of it
  assert.equal(one({ id: "  abc\n" }).fixtures[0].id, "odds:abc");
});

test("a start at exactly 00:00:00 UTC is a placeholder: date only", () => {
  const midnight = one({ commence_time: "2026-12-21T00:00:00Z" }).fixtures[0];
  assert.equal(midnight.kickoffUtc, null);
  assert.equal(midnight.dateOnly, "2026-12-21");
  // the same instant written another way
  assert.equal(one({ commence_time: "2026-12-21T03:00:00+03:00" }).fixtures[0].dateOnly, "2026-12-21");
  assert.equal(one({ commence_time: "2026-12-20T21:00:00-03:00" }).fixtures[0].dateOnly, "2026-12-21");
  assert.equal(one({ commence_time: "2026-12-21T00:00:00.000Z" }).fixtures[0].dateOnly, "2026-12-21");
  // one second later is a real time
  const later = one({ commence_time: "2026-12-21T00:00:01Z" }).fixtures[0];
  assert.equal(later.kickoffUtc, "2026-12-21T00:00:01Z");
  assert.equal(later.dateOnly, null);
  // exactly one of the two is set, always
  for (const time of ["2026-12-21T00:00:00Z", "2026-12-21T12:00:00Z", "2027-01-01T00:00:00Z", "2026-12-31T23:59:59Z"]) {
    const f = one({ commence_time: time }).fixtures[0];
    assert.ok((f.kickoffUtc === null) !== (f.dateOnly === null), time);
  }
});

test("times with an offset or a fraction are written as UTC seconds", () => {
  assert.equal(one({ commence_time: "2026-12-18T20:00:00+03:00" }).fixtures[0].kickoffUtc, "2026-12-18T17:00:00Z");
  assert.equal(one({ commence_time: "2026-12-18T20:00:00+0300" }).fixtures[0].kickoffUtc, "2026-12-18T17:00:00Z");
  assert.equal(one({ commence_time: "2026-12-18T17:00:00.987Z" }).fixtures[0].kickoffUtc, "2026-12-18T17:00:00Z");
  assert.equal(one({ commence_time: " 2026-12-18T17:00:00Z\n" }).fixtures[0].kickoffUtc, "2026-12-18T17:00:00Z");
});

test("bad timestamps skip the event and count it", () => {
  const bad = [
    "soon", "", "   ", "2026-12-18", "2026-12-18T17:00:00", "2026-12-18 17:00:00Z", "2026-12-18t17:00:00z", "2026-02-30T17:00:00Z",
    "2026-13-01T17:00:00Z", "2026-12-18T25:00:00Z", "2026-12-18T17:60:00Z", "2026-12-18T17:00:60Z", "2026-12-18T17:00:00+24:00",
    "20261218T170000Z", "1797613200", null, undefined, 1797613200, 1797613200.5, true, {}, [], ["2026-12-18T17:00:00Z"],
  ];
  for (const time of bad) {
    const result = one({ commence_time: time });
    assert.deepEqual(result, { fixtures: [], skipped: 1 }, JSON.stringify(time));
  }
  // an event without the field at all
  const { commence_time: _omitted, ...withoutTime } = ev();
  assert.deepEqual(parseOddsEvents([withoutTime], null), { fixtures: [], skipped: 1 });
});

test("an event without two usable team names is skipped and counted", () => {
  const bad = [null, undefined, "", "   ", "\t\n", 0, 7, true, {}, [], ["Home"]];
  for (const name of bad) {
    assert.deepEqual(one({ home_team: name }), { fixtures: [], skipped: 1 }, `home ${JSON.stringify(name)}`);
    assert.deepEqual(one({ away_team: name }), { fixtures: [], skipped: 1 }, `away ${JSON.stringify(name)}`);
  }
  const { home_team: _h, ...noHome } = ev();
  const { away_team: _a, ...noAway } = ev();
  assert.deepEqual(parseOddsEvents([noHome, noAway], null), { fixtures: [], skipped: 2 });
});

test("an event without a usable id is skipped and counted", () => {
  for (const id of [null, undefined, "", "  ", 12345, true, {}, []]) {
    assert.deepEqual(one({ id }), { fixtures: [], skipped: 1 }, JSON.stringify(id));
  }
  const { id: _id, ...noId } = ev();
  assert.deepEqual(parseOddsEvents([noId], null), { fixtures: [], skipped: 1 });
});

test("names are trimmed, inner blanks stay", () => {
  const f = one({ home_team: "  \u00A0Borussia  Monchengladbach\t", away_team: "\nAGF Aarhus\u3000" }).fixtures[0];
  assert.equal(f.home, "Borussia  Monchengladbach");
  assert.equal(f.away, "AGF Aarhus");
  // diacritics and names as the vendor spells them, both with and without
  const spelled = parseOddsEvents([ev({ home_team: "Gazişehir Gaziantep", away_team: "Kasimpasa SK" })], null).fixtures[0];
  assert.deepEqual([spelled.home, spelled.away], ["Gazişehir Gaziantep", "Kasimpasa SK"]);
});

test("a value that is not an array throws a fixed error", () => {
  for (const value of [undefined, null, {}, { events: [] }, "[]", 5, true, new Map(), new Set([ev()])]) {
    assert.throws(() => parseOddsEvents(value, { competition: "x", uefa: false }), (error) => {
      assert.ok(error instanceof Error);
      assert.equal(error.message, "odds: not an array");
      return true;
    }, String(value));
  }
});

test("items that are not objects are skipped and counted", () => {
  const items = [null, undefined, 42, "text", true, [], [ev()], () => ev(), Symbol("x"), 10n];
  assert.deepEqual(parseOddsEvents(items, null), { fixtures: [], skipped: items.length });
  // good ones around them survive
  const mixed = parseOddsEvents([null, ev({ id: "a" }), "x", ev({ id: "b", commence_time: "2026-12-19T17:00:00Z" }), 3], null);
  assert.deepEqual(mixed.fixtures.map((f) => f.id), ["odds:a", "odds:b"]);
  assert.equal(mixed.skipped, 3);
  // a sparse array is read like an array with undefined holes
  const sparse = [ev({ id: "s" })];
  sparse[3] = ev({ id: "t", commence_time: "2026-12-20T17:00:00Z" });
  assert.deepEqual(parseOddsEvents(sparse, null).fixtures.map((f) => f.id), ["odds:s", "odds:t"]);
  assert.equal(parseOddsEvents(sparse, null).skipped, 2);
});

test("an object whose properties throw is skipped, not fatal", () => {
  const hostile = { get id() { throw new Error("boom"); } };
  const proxy = new Proxy({}, { get() { throw new Error("boom"); } });
  assert.deepEqual(parseOddsEvents([hostile, ev({ id: "ok" }), proxy], null).fixtures.map((f) => f.id), ["odds:ok"]);
  assert.equal(parseOddsEvents([hostile, ev({ id: "ok" }), proxy], null).skipped, 2);
});

test("the sample of bad events keeps the two good ones", () => {
  const events = readJson("odds-bad-events.json");
  const { fixtures, skipped } = parseOddsEvents(events, { competition: "Süper Lig", uefa: false });
  assert.deepEqual(fixtures.map((f) => [f.id, f.home, f.away, f.kickoffUtc]), [
    ["odds:ok-1", "Home One", "Away One", "2026-12-18T17:00:00Z"],
    ["odds:ok-2", "Home Two", "Away Two", "2026-12-19T17:00:00Z"],
  ]);
  assert.equal(skipped, events.length - 2);
});

test("an empty answer is a normal answer", () => {
  // out of season, between rounds: HTTP 200 with []
  assert.deepEqual(parseOddsEvents([], { competition: "Süper Lig", uefa: false }), { fixtures: [], skipped: 0 });
});

test("duplicate ids are kept as given", () => {
  const { fixtures, skipped } = parseOddsEvents([
    ev({ id: "dup", home_team: "B Team", commence_time: "2026-12-19T17:00:00Z" }),
    ev({ id: "dup", home_team: "A Team", commence_time: "2026-12-19T17:00:00Z" }),
    ev({ id: "dup", home_team: "A Team", commence_time: "2026-12-19T17:00:00Z" }),
  ], null);
  assert.equal(skipped, 0);
  assert.deepEqual(fixtures.map((f) => [f.id, f.home]), [["odds:dup", "A Team"], ["odds:dup", "A Team"], ["odds:dup", "B Team"]]);
});

test("sorted by kick-off, then home, away and id; a day-only event counts as midnight UTC", () => {
  const events = [
    ev({ id: "o1", commence_time: "2026-12-19T17:00:00Z", home_team: "Zeta", away_team: "Y" }),
    ev({ id: "o2", commence_time: "2026-12-18T17:00:00Z", home_team: "Beta", away_team: "Y" }),
    ev({ id: "o3", commence_time: "2026-12-18T17:00:00Z", home_team: "Alfa", away_team: "Y" }),
    ev({ id: "o4", commence_time: "2026-12-18T00:00:00Z", home_team: "Gama", away_team: "Y" }),
    ev({ id: "o5", commence_time: "2026-12-18T00:00:00Z", home_team: "Alfa", away_team: "Z" }),
    ev({ id: "o6", commence_time: "2026-12-17T23:00:00Z", home_team: "Omega", away_team: "Y" }),
    ev({ id: "o7", commence_time: "2026-12-18T17:00:00Z", home_team: "Alfa", away_team: "X" }),
  ];
  assert.deepEqual(parseOddsEvents(events, null).fixtures.map((f) => f.id), ["odds:o6", "odds:o5", "odds:o4", "odds:o7", "odds:o3", "odds:o2", "odds:o1"]);
  // the same list in another order gives the same answer
  const shuffled = [events[3], events[6], events[0], events[5], events[1], events[4], events[2]];
  assert.deepEqual(parseOddsEvents(shuffled, null), parseOddsEvents(events, null));
});

test("unknown fields are ignored and the input is not changed", () => {
  const events = [ev({ bookmakers: [{ key: "x", markets: [] }], home_rotation: 1, extra: { deep: [1, 2, 3] } })];
  const frozen = JSON.parse(JSON.stringify(events), (key, value) => (value !== null && typeof value === "object" ? Object.freeze(value) : value));
  const result = parseOddsEvents(frozen, { competition: "Süper Lig", uefa: false });
  assert.equal(result.fixtures.length, 1);
  assert.deepEqual(Object.keys(result.fixtures[0]), FIXTURE_KEYS);
  assert.deepEqual(frozen, events);
  // the sport key and sport title do not matter
  assert.equal(parseOddsEvents([ev({ sport_key: "anything", sport_title: 5 })], null).fixtures.length, 1);
});

test("the result is plain JSON and the same every time", () => {
  const events = readJson("odds-events.json");
  const first = parseOddsEvents(events, { competition: "Süper Lig", uefa: false });
  assert.deepEqual(JSON.parse(JSON.stringify(first)), first);
  assert.deepEqual(parseOddsEvents(events, { competition: "Süper Lig", uefa: false }), first);
});

test("a large answer parses in a few milliseconds", () => {
  const events = Array.from({ length: 5000 }, (_, i) => ev({
    id: `id${i}`, home_team: `Home ${i}`, away_team: `Away ${i}`,
    commence_time: formatInstant(parseInstant("2026-12-18T10:00:00Z") + i * 900),
  }));
  const started = performance.now();
  const { fixtures, skipped } = parseOddsEvents(events, { competition: "Süper Lig", uefa: false });
  const took = performance.now() - started;
  assert.equal(fixtures.length, 5000);
  assert.equal(skipped, 0);
  assert.ok(took < 300, `${took.toFixed(1)} ms for 5000 events`);
});

test("fuzz: 400 deterministic random answers never throw and every event is counted once", () => {
  let state = 0xBADC0DE;
  const random = () => {
    state = (state + 0x6D2B79F5) >>> 0;
    let t = state;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  const pick = (list) => list[Math.floor(random() * list.length)];
  // mostly good values, so that a fair share of the events survives
  const mixed = (good, bad) => () => (random() < 0.85 ? pick(good) : pick(bad));
  const time = mixed(["2026-12-18T17:00:00Z", "2026-12-21T00:00:00Z", "2026-12-18T20:00:00+03:00", "2026-12-18T17:00:00.5Z", "2027-01-02T09:30:00Z"],
    ["2026-02-30T00:00:00Z", "soon", "", null, 5, {}, "\uD800"]);
  const name = mixed(["Home", "  Away  ", "Gazişehir Gaziantep", "\uD800\uDC00", "Kasimpasa SK", "Borussia Monchengladbach"], ["", "   ", null, 0, {}, "\u00A0"]);
  const id = mixed(["a", "b", "same", "same", "\uD800", "c d"], ["", " ", null, 7]);
  let good = 0;
  let bad = 0;
  for (let run = 0; run < 400; run++) {
    const events = Array.from({ length: Math.floor(random() * 12) }, () => {
      const kind = random();
      if (kind < 0.08) return pick([null, 3, "x", [], undefined]);
      const event = { id: id(), commence_time: time(), home_team: name(), away_team: name() };
      if (random() < 0.1) delete event[pick(Object.keys(event))];
      return event;
    });
    const result = parseOddsEvents(events, { competition: "Süper Lig", uefa: run % 2 === 0 });
    assert.equal(result.fixtures.length + result.skipped, events.length, `run ${run}`);
    let previous = -Infinity;
    for (const f of result.fixtures) {
      assert.deepEqual(Object.keys(f), FIXTURE_KEYS);
      assert.ok(f.id.startsWith("odds:") && f.id.length > 5, `run ${run}`);
      assert.ok(f.home !== "" && f.away !== "" && trimSpacesAndNewlines(f.home) === f.home && trimSpacesAndNewlines(f.away) === f.away, `run ${run}`);
      assert.ok((f.kickoffUtc === null) !== (f.dateOnly === null), `run ${run}`);
      const key = f.kickoffUtc !== null ? parseInstant(f.kickoffUtc) : parseInstant(`${f.dateOnly}T00:00:00Z`);
      assert.ok(key !== null && previous <= key, `run ${run}: order`);
      previous = key;
    }
    assert.deepEqual(JSON.parse(JSON.stringify(result)), result);
    good += result.fixtures.length;
    bad += result.skipped;
  }
  assert.ok(good > 200 && bad > 200, `${good} read, ${bad} skipped`);
});
