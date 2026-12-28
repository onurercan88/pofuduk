// The cup matches typed in by hand (src/hand-kept.js): every row against the club catalog the apps carry, and what /next
// answers with them beside the matches of the feed.

import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { CLUB_IDS, HAND_KEPT } from "../src/hand-kept.js";
import { handleRequest } from "../src/index.js";
import { fakeKv, fixture, stateOf } from "./core-support.js";

const catalog = JSON.parse(readFileSync(fileURLToPath(new URL("../../club-catalog/out/clubs.json", import.meta.url)), "utf8"));
const clubById = new Map(catalog.clubs.map((club) => [club.id, club]));
const groundNamed = (name) => catalog.clubs.find((club) => club.stadium.name === name)?.stadium;

const FENER = "Q6601875";
const LEAGUE = fixture({
  id: "odds:league", home: "Fenerbahce", away: "Amed SK", kickoffUtc: "2027-01-16T16:00:00Z", venueName: null,
  homeId: FENER, awayId: "Q1231804",
});

// Two rows as they were on 2026-12-28, so that the answers below do not depend on which rows the list holds today.
const row = (id, competition, home, away, kickoffUtc, venueName) => ({
  id, competition, uefa: false, home, away, kickoffUtc, dateOnly: null, venueName, finished: false,
  homeId: CLUB_IDS[home], awayId: CLUB_IDS[away],
});
const SEMI = row("hand:semi", "Süper Kupa", "Trabzonspor", "Fenerbahçe", "2027-01-05T17:30:00Z", "Gürsel Aksel Stadyumu");
const CUP = row("hand:cup", "Türkiye Kupası", "Fenerbahçe", "Kocaelispor", "2027-01-13T17:30:00Z", null);

async function next(club, now, { matches = [LEAGUE], ...deps } = {}) {
  const handKept = "handKept" in deps ? deps.handKept : [CUP, SEMI]; // undefined: the Worker's own list
  const kv = fakeKv({ "state:v1": JSON.stringify(stateOf(matches)) });
  const request = new Request(`https://match-fixtures.example.workers.dev/next?club=${club}`);
  const response = await handleRequest(request, { FIXTURES: kv }, { now: new Date(now), handKept });
  assert.equal(response.status, 200);
  return JSON.parse(await response.text()).match;
}

test("every club is written with its catalog name and id (the apps find the ground and the side by the name)", () => {
  for (const [name, id] of Object.entries(CLUB_IDS)) assert.equal(clubById.get(id)?.name, name, `${name} ${id}`);
});

test("every row is a whole match: two known clubs, a real time, a cup, an id of its own", () => {
  assert.equal(new Set(HAND_KEPT.map((row) => row.id)).size, HAND_KEPT.length);
  for (const row of HAND_KEPT) {
    assert.deepEqual(Object.keys(row), Object.keys(SEMI), row.id);
    assert.equal(row.homeId, CLUB_IDS[row.home], row.id);
    assert.equal(row.awayId, CLUB_IDS[row.away], row.id);
    assert.ok(row.homeId && row.awayId && row.homeId !== row.awayId, row.id);
    assert.match(row.kickoffUtc, /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:00Z$/, row.id);
    // A cup match in Turkey starts between noon and 22:00 local time: catches a time typed as UTC or a.m.
    const hour = new Date(Date.parse(row.kickoffUtc) + 3 * 3600 * 1000).getUTCHours();
    assert.ok(hour >= 12 && hour < 22, `${row.id}: ${hour}`);
    assert.ok(["Süper Kupa", "Türkiye Kupası"].includes(row.competition), row.id);
  }
});

test("no club has two rows within 36 hours", () => {
  for (const id of new Set(HAND_KEPT.flatMap((row) => [row.homeId, row.awayId]))) {
    const times = HAND_KEPT.filter((row) => row.homeId === id || row.awayId === id).map((row) => Date.parse(row.kickoffUtc)).sort((a, b) => a - b);
    for (let i = 1; i < times.length; i += 1) assert.ok(times[i] - times[i - 1] > 36 * 3600 * 1000, clubById.get(id).name);
  }
});

test("a named ground is in the catalog and is not the home side's own; a Süper Kupa row always names one", () => {
  for (const row of HAND_KEPT) {
    if (row.venueName === null) {
      assert.notEqual(row.competition, "Süper Kupa", row.id);
      continue;
    }
    const ground = groundNamed(row.venueName);
    assert.ok(ground, row.venueName);
    const own = clubById.get(row.homeId).stadium;
    assert.ok(Math.abs(ground.lat - own.lat) > 0.01 || Math.abs(ground.lon - own.lon) > 0.01, row.id);
  }
});

test("GET /next: Fenerbahçe's cup matches come before the league match, one after the other", async () => {
  const semi = await next(FENER, "2026-12-28T18:00:00Z");
  assert.deepEqual(semi, {
    id: "hand:semi", competition: "Süper Kupa", uefa: false, home: "Trabzonspor", away: "Fenerbahçe",
    kickoffUtc: "2027-01-05T17:30:00Z", dateOnly: null, venueName: "Gürsel Aksel Stadyumu", venueLat: null, venueLon: null,
  });
  assert.equal((await next(FENER, "2027-01-05T20:30:00Z")).id, semi.id); // still on: 3 hours after the kick-off
  const cup = await next(FENER, "2027-01-05T20:30:01Z");
  assert.equal(cup.id, "hand:cup");
  assert.equal(cup.venueName, null);
  assert.equal((await next(FENER, "2027-01-13T20:30:01Z")).id, LEAGUE.id);
});

test("GET /next: the Worker itself uses the rows of the list", async () => {
  if (HAND_KEPT.length === 0) return;
  const first = HAND_KEPT[0];
  const match = await next(first.homeId, new Date(Date.parse(first.kickoffUtc) - 3600 * 1000), { matches: [], handKept: undefined });
  assert.equal(match.id, first.id);
});

test("GET /next: an earlier match of the feed still wins, and a club without a row gets the feed's match", async () => {
  const earlier = { ...LEAGUE, id: "odds:earlier", kickoffUtc: "2027-01-03T16:00:00Z" };
  assert.equal((await next(FENER, "2026-12-28T18:00:00Z", { matches: [LEAGUE, earlier] })).id, "odds:earlier");
  const other = fixture({ id: "odds:other", homeId: "Q1423118", awayId: "Q43710" });
  assert.equal((await next("Q1423118", "2026-12-18T06:00:00Z", { matches: [other] })).id, "odds:other");
  assert.equal((await next(FENER, "2026-12-28T18:00:00Z", { handKept: [] })).id, LEAGUE.id);
});
