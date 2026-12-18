import test from "node:test";
import assert from "node:assert/strict";
import { fixtureSeconds, inWindow, mergeFixtures, selectNext, sortFixtures } from "../src/merge.js";
import { NOW, at, fixture } from "./core-support.js";

const HOUR = 3600;
const iso = (seconds) => new Date(seconds * 1000).toISOString().replace(".000Z", "Z");
const KICKOFF = Date.parse("2026-12-19T17:00:00Z") / 1000;
/** A timed fixture `hours` after 2026-12-19T17:00Z. */
const timed = (hours, overrides = {}) => fixture({ kickoffUtc: iso(KICKOFF + hours * HOUR), dateOnly: null, ...overrides });
const dayOnly = (dateOnly, overrides = {}) => fixture({ kickoffUtc: null, dateOnly, ...overrides });

// ---------------------------------------------------------------------------------------------------------------------
// time helpers
// ---------------------------------------------------------------------------------------------------------------------

test("fixtureSeconds: the kick-off, or 00:00 UTC of the day, or null", () => {
  assert.equal(fixtureSeconds(timed(0)), KICKOFF);
  assert.equal(fixtureSeconds(dayOnly("2026-12-19")), Date.parse("2026-12-19T00:00:00Z") / 1000);
  assert.equal(fixtureSeconds(fixture({ kickoffUtc: "tomorrow", dateOnly: null })), null);
  assert.equal(fixtureSeconds(dayOnly("2026-02-30")), null);
  assert.equal(fixtureSeconds(fixture({ kickoffUtc: null, dateOnly: null })), null);
  assert.equal(fixtureSeconds(fixture({ kickoffUtc: "2026-12-19T17:00:00+03:00" })), Date.parse("2026-12-19T14:00:00Z") / 1000);
});

test("sortFixtures: time (midnight for a date-only fixture), then home, away, id; unreadable times last; input untouched", () => {
  const a = timed(2, { id: "a", home: "B", away: "X" });
  const b = timed(2, { id: "b", home: "A", away: "Y" });
  const c = timed(2, { id: "c", home: "A", away: "X" });
  const d = timed(2, { id: "d", home: "A", away: "X" });
  const early = timed(-5, { id: "early" });
  const day = dayOnly("2026-12-19", { id: "day" }); // midnight, before the timed ones of that day
  const broken = fixture({ id: "broken", kickoffUtc: "nope", dateOnly: null });
  const input = [broken, a, d, b, c, day, early];
  const copy = [...input];
  assert.deepEqual(sortFixtures(input).map((f) => f.id), ["day", "early", "c", "d", "b", "a", "broken"]);
  assert.deepEqual(input, copy);
  assert.deepEqual(sortFixtures([]), []);
});

test("sortFixtures compares text by code unit, not by locale", () => {
  const list = [timed(0, { id: "1", home: "Zeta" }), timed(0, { id: "2", home: "Ärger" }), timed(0, { id: "3", home: "alpha" })];
  assert.deepEqual(sortFixtures(list).map((f) => f.home), ["Zeta", "alpha", "Ärger"]);
});

// ---------------------------------------------------------------------------------------------------------------------
// window
// ---------------------------------------------------------------------------------------------------------------------

const nowSeconds = NOW.getTime() / 1000;
const DAY = 24 * HOUR;

test("inWindow: from 24 hours ago to the window's end, edges included", () => {
  const f = (seconds) => fixture({ kickoffUtc: iso(seconds) });
  assert.equal(inWindow(f(nowSeconds - DAY), NOW, 45), true);
  assert.equal(inWindow(f(nowSeconds - DAY - 1), NOW, 45), false);
  assert.equal(inWindow(f(nowSeconds), NOW, 45), true);
  assert.equal(inWindow(f(nowSeconds + 45 * DAY), NOW, 45), true);
  assert.equal(inWindow(f(nowSeconds + 45 * DAY + 1), NOW, 45), false);
  assert.equal(inWindow(f(nowSeconds + 10 * DAY), NOW, 10), true);
  assert.equal(inWindow(f(nowSeconds + 10 * DAY + 1), NOW, 10), false);
});

test("inWindow: a date-only fixture counts by its UTC day, from the start of yesterday", () => {
  // now = 2026-12-18T10:00Z: yesterday is 2026-12-17, the window's end is 2027-02-01T10:00Z
  assert.equal(inWindow(dayOnly("2026-12-17"), NOW, 45), true); // 00:00 of yesterday is before now - 24 h, still in
  assert.equal(inWindow(dayOnly("2026-12-16"), NOW, 45), false);
  assert.equal(inWindow(dayOnly("2026-12-18"), NOW, 45), true);
  assert.equal(inWindow(dayOnly("2027-02-01"), NOW, 45), true); // midnight is before the end
  assert.equal(inWindow(dayOnly("2027-02-02"), NOW, 45), false);
  // a timed one on the same day as yesterday's midnight is out: the timed rule is a strict 24 h
  assert.equal(inWindow(fixture({ kickoffUtc: "2026-12-17T09:59:59Z" }), NOW, 45), false);
  assert.equal(inWindow(fixture({ kickoffUtc: "2026-12-17T10:00:00Z" }), NOW, 45), true);
});

test("inWindow: a fixture with no readable time is never in", () => {
  assert.equal(inWindow(fixture({ kickoffUtc: "bad", dateOnly: null }), NOW, 45), false);
  assert.equal(inWindow(fixture({ kickoffUtc: null, dateOnly: null }), NOW, 45), false);
});

test("inWindow at midnight UTC: yesterday's start is the day before", () => {
  const midnight = at("2026-12-18T00:00:00Z");
  assert.equal(inWindow(dayOnly("2026-12-17"), midnight, 45), true);
  assert.equal(inWindow(dayOnly("2026-12-16"), midnight, 45), false);
});

// ---------------------------------------------------------------------------------------------------------------------
// merge
// ---------------------------------------------------------------------------------------------------------------------

test("the same match from two sources is one match", () => {
  const odds = [timed(0, { id: "odds:1" })];
  const ics = [timed(0, { id: "ics-uid" })];
  assert.deepEqual(mergeFixtures([odds, ics]).map((f) => f.id), ["odds:1"]);
  assert.deepEqual(mergeFixtures([ics, odds]).map((f) => f.id), ["ics-uid"]); // a tie: the first list wins
});

test("a real kick-off beats a date-only placeholder, whatever the source order", () => {
  const placeholder = dayOnly("2026-12-19", { id: "placeholder" });
  const real = timed(0, { id: "real" });
  for (const lists of [[[placeholder], [real]], [[real], [placeholder]]]) {
    const merged = mergeFixtures(lists);
    assert.equal(merged.length, 1);
    assert.equal(merged[0].id, "real");
    assert.equal(merged[0].kickoffUtc, iso(KICKOFF));
    assert.equal(merged[0].dateOnly, null);
  }
});

test("36 hours: the same match within 36 h, two matches beyond", () => {
  const base = timed(0, { id: "a" });
  assert.equal(mergeFixtures([[base], [timed(35, { id: "b" })]]).length, 1);
  assert.equal(mergeFixtures([[base], [timed(36, { id: "b" })]]).length, 1);
  assert.equal(mergeFixtures([[base], [timed(-36, { id: "b" })]]).length, 1);
  assert.equal(mergeFixtures([[base], [timed(36 + 1 / 3600, { id: "b" })]]).length, 2);
  assert.equal(mergeFixtures([[base], [timed(-37, { id: "b" })]]).length, 2);
});

test("a date-only fixture matches when its day is within one day of the other's day", () => {
  const base = timed(0, { id: "a" }); // 2026-12-19T17:00Z
  assert.equal(mergeFixtures([[base], [dayOnly("2026-12-19", { id: "b" })]]).length, 1);
  assert.equal(mergeFixtures([[base], [dayOnly("2026-12-18", { id: "b" })]]).length, 1);
  assert.equal(mergeFixtures([[base], [dayOnly("2026-12-20", { id: "b" })]]).length, 1);
  assert.equal(mergeFixtures([[base], [dayOnly("2026-12-21", { id: "b" })]]).length, 2);
  assert.equal(mergeFixtures([[base], [dayOnly("2026-12-17", { id: "b" })]]).length, 2);
  // two date-only fixtures
  assert.equal(mergeFixtures([[dayOnly("2026-12-19", { id: "a" })], [dayOnly("2026-12-20", { id: "b" })]]).length, 1);
  assert.equal(mergeFixtures([[dayOnly("2026-12-19", { id: "a" })], [dayOnly("2026-12-21", { id: "b" })]]).length, 2);
});

test("two different matches between the same clubs a week apart stay two", () => {
  const merged = mergeFixtures([[timed(0, { id: "a" })], [timed(7 * 24, { id: "b" })]]);
  assert.deepEqual(merged.map((f) => f.id), ["a", "b"]);
  const one = mergeFixtures([[timed(0, { id: "a" }), timed(7 * 24, { id: "b" })], [timed(1, { id: "c" }), timed(7 * 24 + 1, { id: "d" })]]);
  assert.deepEqual(one.map((f) => f.id), ["a", "b"]);
});

test("sources that disagree about home and away (a neutral ground) still give one match; the first source's side is kept", () => {
  const forward = timed(0, { id: "a" });
  const reverse = timed(0, { id: "b", home: "Galatasaray", away: "Fenerbahçe", homeId: "Q2", awayId: "Q1" });
  for (const lists of [[[forward], [reverse]], [[reverse], [forward]]]) {
    const merged = mergeFixtures(lists);
    assert.equal(merged.length, 1);
    assert.equal(merged[0].id, lists[0][0].id);
    assert.equal(merged[0].home, lists[0][0].home);
    assert.equal(merged[0].homeId, lists[0][0].homeId);
  }
  // within one source a swapped pair is a second match, and a swapped pair a week later is a different match anyway
  assert.equal(mergeFixtures([[forward, reverse]]).length, 2);
  assert.equal(mergeFixtures([[forward], [timed(7 * 24, { id: "c", home: "Galatasaray", away: "Fenerbahçe", homeId: "Q2", awayId: "Q1" })]]).length, 2);
});

test("venue: the kept fixture's own first, else any other's", () => {
  const withVenue = timed(0, { id: "a", venueName: "Atatürk Olimpiyat" });
  const without = timed(0, { id: "b" });
  const other = timed(0, { id: "c", venueName: "Elsewhere" });
  assert.equal(mergeFixtures([[without], [withVenue]])[0].venueName, "Atatürk Olimpiyat");
  assert.equal(mergeFixtures([[withVenue], [without]])[0].venueName, "Atatürk Olimpiyat");
  assert.equal(mergeFixtures([[withVenue], [other]])[0].venueName, "Atatürk Olimpiyat");
  assert.equal(mergeFixtures([[without], [without]])[0].venueName, null);
  // the kept one is the timed one; the placeholder's venue is used only when the timed one has none
  const placeholder = dayOnly("2026-12-19", { id: "p", venueName: "Placeholder Park" });
  assert.equal(mergeFixtures([[placeholder], [without]])[0].venueName, "Placeholder Park");
  assert.equal(mergeFixtures([[placeholder], [timed(0, { id: "t", venueName: "Real Park" })]])[0].venueName, "Real Park");
});

test("competition from the kept fixture, else the other; uefa if either says so", () => {
  const kept = timed(0, { id: "a", competition: null, uefa: false });
  const other = timed(0, { id: "b", competition: "UEFA Avrupa Ligi", uefa: true });
  const merged = mergeFixtures([[kept], [other]])[0];
  assert.equal(merged.id, "a");
  assert.equal(merged.competition, "UEFA Avrupa Ligi");
  assert.equal(merged.uefa, true);
  const own = mergeFixtures([[timed(0, { competition: "Süper Lig" })], [timed(0, { competition: "Türkiye Kupası" })]])[0];
  assert.equal(own.competition, "Süper Lig");
  assert.equal(mergeFixtures([[timed(0, { uefa: true })], [timed(0, { uefa: false })]])[0].uefa, true);
  assert.equal(mergeFixtures([[timed(0, { uefa: false })], [timed(0, { uefa: true })]])[0].uefa, true);
});

test("source order: the first list wins a tie in everything it has", () => {
  const first = timed(0, { id: "first", competition: "A", venueName: "V1" });
  const second = timed(0, { id: "second", competition: "B", venueName: "V2" });
  const merged = mergeFixtures([[first], [second]])[0];
  assert.deepEqual([merged.id, merged.competition, merged.venueName], ["first", "A", "V1"]);
});

test("teams are the same by catalog club id, not by spelling", () => {
  const a = timed(0, { id: "a", home: "Fenerbahçe", homeId: "Q1" });
  const b = timed(0, { id: "b", home: "Fenerbahce SK", homeId: "Q1" });
  assert.equal(mergeFixtures([[a], [b]]).length, 1);
  const c = timed(0, { id: "c", home: "Fenerbahce SK", homeId: "Q9" });
  assert.equal(mergeFixtures([[a], [c]]).length, 2);
});

test("unresolved teams are the same by folded name", () => {
  const a = timed(0, { id: "a", home: "Foo FC", homeId: null });
  const b = timed(0, { id: "b", home: "FOO", homeId: null });
  assert.equal(mergeFixtures([[a], [b]]).length, 1);
});

test("an unresolved spelling merges through its opponent when the opponent is the same club (one source spells it differently)", () => {
  // Same time, the same resolved opponent (Q2), the other team unresolved in both but spelled differently, or resolved in one.
  const a = timed(0, { id: "a", home: "Dnipro-1", homeId: null, away: "Galatasaray", awayId: "Q2" });
  const b = timed(0, { id: "b", home: "SC Dnipro-1", homeId: null, away: "Galatasaray", awayId: "Q2", venueName: "Ground" });
  const merged = mergeFixtures([[a], [b]]);
  assert.equal(merged.length, 1);
  assert.equal(merged[0].id, "a");
  assert.equal(merged[0].venueName, "Ground");
  const resolved = timed(0, { id: "r", home: "Foo FC", homeId: "Q1", away: "Galatasaray", awayId: "Q2" });
  const unresolved = timed(0, { id: "u", home: "Foo", homeId: null, away: "Galatasaray", awayId: "Q2" });
  assert.equal(mergeFixtures([[unresolved], [resolved]]).length, 1);
  // not through a different opponent, nor when both clubs resolved to different ids, nor when the time is off
  assert.equal(mergeFixtures([[a], [timed(0, { id: "c", home: "SC Dnipro-1", homeId: null, away: "Beşiktaş", awayId: "Q3" })]]).length, 2);
  assert.equal(mergeFixtures([[resolved], [timed(0, { id: "d", home: "Foo", homeId: "Q9", away: "Galatasaray", awayId: "Q2" })]]).length, 2);
  assert.equal(mergeFixtures([[a], [timed(40, { id: "e", home: "SC Dnipro-1", homeId: null, away: "Galatasaray", awayId: "Q2" })]]).length, 2);
});

test("a side the winner did not resolve takes the club id the other source resolved (both orders, both orientations)", () => {
  const unresolved = (extra = {}) => timed(0, { id: "odds", home: "Fenerbahce Istanbul Spor", homeId: null, away: "Galatasaray", awayId: "Q2", ...extra });
  const resolved = (extra = {}) => timed(0, { id: "ics", home: "Fenerbahçe", homeId: "Q1", away: "Galatasaray", awayId: "Q2", ...extra });
  for (const lists of [[[unresolved()], [resolved()]], [[resolved()], [unresolved()]]]) {
    const [match] = mergeFixtures(lists);
    assert.equal(mergeFixtures(lists).length, 1);
    assert.equal(match.homeId, "Q1");
    assert.equal(match.awayId, "Q2");
    assert.equal(selectNext([match], "Q1", NOW)?.id, lists[0][0].id, "the club that one source could not resolve still gets its match");
    assert.equal(match.id, lists[0][0].id);
  }
  // swapped orientation: the other source lists the clubs the other way round
  const swapped = timed(0, { id: "ics2", home: "Galatasaray", homeId: "Q2", away: "Fenerbahçe", awayId: "Q1" });
  const [match] = mergeFixtures([[unresolved()], [swapped]]);
  assert.deepEqual([match.id, match.home, match.homeId, match.awayId], ["odds", "Fenerbahce Istanbul Spor", "Q1", "Q2"]);
  // the fixture handed on has the ids in the object that selectNext and the state read
  assert.equal(selectNext([match], "Q1", NOW).homeId, "Q1");
});

test("a second match of the same two clubs that only one source lists stays its own match (cup before league and the other way)", () => {
  const league = (id, hours, extra = {}) => timed(hours, { id, competition: "Süper Lig", ...extra });
  const cup = (id, hours, extra = {}) => timed(hours, { id, competition: "Türkiye Kupası", venueName: "Cup Park", ...extra });
  // the first source has no cup: [league] against the second source's [cup 24 h earlier, league]
  const first = mergeFixtures([[league("o", 0)], [cup("c", -24), league("l", 0)]]);
  assert.deepEqual(first.map((f) => [f.id, f.competition, f.venueName]), [["c", "Türkiye Kupası", "Cup Park"], ["o", "Süper Lig", null]]);
  // the mirror: the first source lists league and cup, the second only the cup: it pairs with the cup, not the league
  const second = mergeFixtures([[league("o1", 0), cup("o2", 24, { venueName: null })], [cup("c", 24)]]);
  assert.deepEqual(second.map((f) => [f.id, f.competition, f.venueName]), [["o1", "Süper Lig", null], ["o2", "Türkiye Kupası", "Cup Park"]]);
  // and swapping the two lists gives the same two matches
  const swapped = mergeFixtures([[cup("c", 24)], [league("o1", 0), cup("o2", 24, { venueName: null })]]);
  assert.deepEqual(swapped.map((f) => [f.competition, f.venueName]), [["Süper Lig", null], ["Türkiye Kupası", "Cup Park"]]);
});

test("through an unresolved opponent only inside the same competition", () => {
  const a = timed(0, { id: "a", competition: "UEFA Avrupa Ligi", home: "Kasımpaşa", homeId: "Q4", away: "Dnipro-1", awayId: null });
  const sameLeague = timed(1, { id: "b", competition: "UEFA Avrupa Ligi", home: "Kasimpasa", homeId: "Q4", away: "SC Dnipro-1", awayId: null });
  const otherLeague = timed(20, { id: "c", competition: "Süper Lig", home: "Kasımpaşa", homeId: "Q4", away: "Beşiktaş", awayId: "Q3" });
  assert.equal(mergeFixtures([[a], [sameLeague]]).length, 1);
  // 21 h apart, different competition: two matches, and Beşiktaş keeps its match
  const merged = mergeFixtures([[a], [otherLeague]]);
  assert.equal(merged.length, 2);
  assert.equal(selectNext(merged, "Q3", NOW)?.id, "c");
  assert.equal(mergeFixtures([[timed(0, { id: "n1", competition: null, home: "Kasımpaşa", homeId: "Q4", away: "Dnipro-1", awayId: null })], [timed(0, { id: "n2", competition: null, home: "Kasımpaşa", homeId: "Q4", away: "SC Dnipro-1", awayId: null })]]).length, 2);
  // two fully resolved sides merge whatever the labels say
  assert.equal(mergeFixtures([[timed(0, { id: "x", competition: "Süper Lig" })], [timed(0, { id: "y", competition: "Lig" })]]).length, 1);
});

test("fixtures that agree on everything but competition, venue or uefa are ordered by those, whatever the input order", () => {
  const a = timed(0, { id: "uid", competition: "Süper Lig", venueName: "Stadium A", uefa: false });
  const b = timed(0, { id: "uid", competition: "UEFA Avrupa Ligi", venueName: "Stadium B", uefa: true });
  const forward = mergeFixtures([[a, b]]);
  const backward = mergeFixtures([[b, a]]);
  assert.deepEqual(forward, backward);
  assert.equal(forward.length, 1); // one id in one list is one fixture; the same one is kept whatever the order
  assert.deepEqual(sortFixtures([b, a]).map((f) => f.competition), sortFixtures([a, b]).map((f) => f.competition));
});

test("a time text is read as an instant for kickoffUtc and as a date for dateOnly, never mixed up by an earlier read", () => {
  assert.equal(fixtureSeconds(fixture({ kickoffUtc: null, dateOnly: "2031-05-06" })), Date.parse("2031-05-06T00:00:00Z") / 1000);
  assert.equal(fixtureSeconds(fixture({ kickoffUtc: "2031-05-06", dateOnly: null })), null);
  assert.equal(fixtureSeconds(fixture({ kickoffUtc: "2031-05-06", dateOnly: null })), null);
  assert.equal(fixtureSeconds(fixture({ kickoffUtc: null, dateOnly: "2031-05-06" })), Date.parse("2031-05-06T00:00:00Z") / 1000);
});

test("a fixture is merged only with one from an earlier source: two of one source stay two, a repeated id is one", () => {
  const merged = mergeFixtures([[timed(0, { id: "a" }), timed(1, { id: "b" })], []]);
  assert.deepEqual(merged.map((f) => f.id), ["a", "b"]);
  const repeated = mergeFixtures([[timed(0, { id: "a" }), timed(0, { id: "a" })], []]);
  assert.deepEqual(repeated.map((f) => f.id), ["a"]);
  // a later source takes at most one match per earlier fixture (the second one is another match, for example a replay)
  const two = mergeFixtures([[timed(0, { id: "a" })], [timed(1, { id: "b" }), timed(2, { id: "c" })]]);
  assert.deepEqual(two.map((f) => f.id), ["a", "c"]);
  // the same two clubs in two competitions of one source within 36 h are two matches
  const cups = mergeFixtures([[timed(0, { id: "league", competition: "Süper Lig" }), timed(24, { id: "cup", competition: "Türkiye Kupası" })]]);
  assert.deepEqual(cups.map((f) => f.id), ["league", "cup"]);
});

test("the output is sorted and does not depend on the order of the inputs", () => {
  const list = [
    timed(48, { id: "c", home: "Beşiktaş", away: "Kasımpaşa", homeId: "Q3", awayId: "Q4" }),
    timed(0, { id: "a" }),
    dayOnly("2026-12-20", { id: "b", home: "Trabzonspor", away: "Ankaragücü", homeId: "Q5", awayId: "Q6" }),
    timed(0, { id: "d", home: "Galatasaray", away: "Beşiktaş", homeId: "Q2", awayId: "Q3" }),
  ];
  const expected = mergeFixtures([list, []]).map((f) => f.id);
  assert.deepEqual(expected, ["a", "d", "b", "c"]);
  const permutations = [[...list].reverse(), [list[2], list[0], list[3], list[1]], [list[1], list[3], list[0], list[2]]];
  for (const p of permutations) assert.deepEqual(mergeFixtures([p, []]).map((f) => f.id), expected);
  assert.deepEqual(mergeFixtures([[], list]).map((f) => f.id), expected);
});

test("merging changes none of its inputs", () => {
  const a = [timed(0, { id: "a" })];
  const b = [dayOnly("2026-12-19", { id: "b", venueName: "V" })];
  const before = JSON.stringify([a, b]);
  const merged = mergeFixtures([a, b]);
  assert.equal(JSON.stringify([a, b]), before);
  merged[0].venueName = "changed";
  assert.equal(JSON.stringify([a, b]), before);
});

test("nothing in, nothing out; one list passes through sorted", () => {
  assert.deepEqual(mergeFixtures([]), []);
  assert.deepEqual(mergeFixtures([[], []]), []);
  const only = [timed(5, { id: "late", home: "Beşiktaş", homeId: "Q3" }), timed(0, { id: "early" })];
  assert.deepEqual(mergeFixtures([only]).map((f) => f.id), ["early", "late"]);
});

test("fixtures with an unreadable time are kept apart and sorted last", () => {
  const broken = fixture({ id: "broken", kickoffUtc: "nope", dateOnly: null });
  const merged = mergeFixtures([[broken, timed(0, { id: "ok" })], [broken]]);
  assert.deepEqual(merged.map((f) => f.id), ["ok", "broken", "broken"]);
});

// ---------------------------------------------------------------------------------------------------------------------
// selectNext
// ---------------------------------------------------------------------------------------------------------------------

const matchAt = (kickoffUtc, overrides = {}) => fixture({ kickoffUtc, dateOnly: null, ...overrides });

test("selectNext: the first not finished match of the club, home or away", () => {
  const later = matchAt("2026-12-26T17:00:00Z", { id: "later", home: "Beşiktaş", away: "Fenerbahçe", homeId: "Q3", awayId: "Q1" });
  const sooner = matchAt("2026-12-19T17:00:00Z", { id: "sooner" });
  const unrelated = matchAt("2026-12-18T17:00:00Z", { id: "unrelated", homeId: "Q3", awayId: "Q4" });
  assert.equal(selectNext([later, unrelated, sooner], "Q1", NOW).id, "sooner"); // not given in sorted order, still the first
  assert.equal(selectNext([later, unrelated, sooner], "Q4", NOW).id, "unrelated");
  assert.equal(selectNext([later], "Q1", NOW).id, "later"); // as the away team
});

test("selectNext: a derby is the next match of both clubs", () => {
  const derby = matchAt("2026-12-19T17:00:00Z", { id: "derby" });
  assert.equal(selectNext([derby], "Q1", NOW).id, "derby");
  assert.equal(selectNext([derby], "Q2", NOW).id, "derby");
  assert.equal(selectNext([derby], "Q3", NOW), null);
});

test("selectNext: a club on both sides of one fixture still gets it once, without a crash", () => {
  const odd = matchAt("2026-12-19T17:00:00Z", { id: "odd", homeId: "Q1", awayId: "Q1" });
  assert.equal(selectNext([odd], "Q1", NOW).id, "odd");
});

test("selectNext: a match in progress is still the next one, for 3 hours after kick-off", () => {
  const kick = "2026-12-18T07:00:00Z"; // now is 10:00: exactly 3 hours after
  assert.equal(selectNext([matchAt(kick)], "Q1", NOW)?.id, "f1");
  assert.equal(selectNext([matchAt(kick)], "Q1", at("2026-12-18T10:00:01Z")), null);
  assert.equal(selectNext([matchAt("2026-12-18T09:59:00Z")], "Q1", NOW)?.id, "f1");
  assert.equal(selectNext([matchAt("2026-12-18T10:00:00Z")], "Q1", NOW)?.id, "f1"); // kicks off now
});

test("selectNext: after a match is over the next one is shown", () => {
  const over = matchAt("2026-12-18T05:00:00Z", { id: "over" });
  const next = matchAt("2026-12-25T17:00:00Z", { id: "next" });
  assert.equal(selectNext([over, next], "Q1", NOW).id, "next");
});

test("selectNext: a date-only match counts through its UTC day (the app calls it passed at the stadium's midnight, at UTC or east)", () => {
  const club = (dateOnly) => [dayOnly(dateOnly, { id: dateOnly })];
  assert.equal(selectNext(club("2026-12-17"), "Q1", NOW), null); // yesterday: over
  assert.equal(selectNext(club("2026-12-18"), "Q1", NOW)?.id, "2026-12-18"); // today
  assert.equal(selectNext(club("2026-12-19"), "Q1", NOW)?.id, "2026-12-19"); // tomorrow
  // the last second of its day, then the next day
  assert.equal(selectNext(club("2026-12-18"), "Q1", at("2026-12-18T23:59:59Z"))?.id, "2026-12-18");
  assert.equal(selectNext(club("2026-12-18"), "Q1", at("2026-12-19T00:00:00Z")), null);
  // a following timed match is not hidden by yesterday's date-only one
  const following = [dayOnly("2026-12-18", { id: "day" }), matchAt("2026-12-22T17:00:00Z", { id: "next" })];
  assert.equal(selectNext(following, "Q1", at("2026-12-19T00:00:01Z")).id, "next");
});

test("selectNext: a date-only match sorts by its midnight, so it can come before a timed match the same day", () => {
  const timedToday = matchAt("2026-12-19T17:00:00Z", { id: "timed" });
  const dayToday = dayOnly("2026-12-19", { id: "day", home: "Fenerbahçe", away: "Trabzonspor", homeId: "Q1", awayId: "Q5" });
  assert.equal(selectNext([timedToday, dayToday], "Q1", NOW).id, "day");
});

test("selectNext: a finished match is never chosen", () => {
  const done = matchAt("2026-12-19T17:00:00Z", { id: "done", finished: true });
  const next = matchAt("2026-12-25T17:00:00Z", { id: "next" });
  assert.equal(selectNext([done], "Q1", NOW), null);
  assert.equal(selectNext([done, next], "Q1", NOW).id, "next");
});

test("selectNext: no matches, an unknown club or unreadable times give null", () => {
  assert.equal(selectNext([], "Q1", NOW), null);
  assert.equal(selectNext([matchAt("2026-12-19T17:00:00Z")], "Q99", NOW), null);
  assert.equal(selectNext([fixture({ kickoffUtc: "bad", dateOnly: null })], "Q1", NOW), null);
  assert.equal(selectNext([matchAt("2026-12-19T17:00:00Z", { homeId: null, awayId: null })], "Q1", NOW), null);
});

test("selectNext: ties on time are broken by home, away, id, the sorted order", () => {
  const a = matchAt("2026-12-19T17:00:00Z", { id: "b", home: "Fenerbahçe", away: "Zeta" });
  const b = matchAt("2026-12-19T17:00:00Z", { id: "a", home: "Fenerbahçe", away: "Zeta" });
  assert.equal(selectNext([a, b], "Q1", NOW).id, "a");
});
