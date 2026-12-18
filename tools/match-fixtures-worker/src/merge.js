// Fixture time helpers, the window filter, the merge of several sources and the choice of a club's next match.
// A fixture is {id, competition, uefa, home, away, kickoffUtc, dateOnly, venueName, finished, homeId?, awayId?} with
// exactly one of kickoffUtc ("yyyy-MM-ddTHH:mm:ssZ") and dateOnly ("yyyy-MM-dd", the UTC day) set.
// Everything here is pure: the clock comes in as a Date.

import { dateOnlyOf, parseDateOnly, parseInstant, utcSeconds } from "./dates.js";
import { fold } from "./clubs.js";

const DAY = 86400;
const HOUR = 3600;

/** Two timed fixtures of the same teams within this many seconds are one match listed by two sources. */
export const SAME_MATCH_SECONDS = 36 * HOUR;
/** A match is still "the next match" this long after its kick-off. */
export const IN_PROGRESS_SECONDS = 3 * HOUR;

/** Whole epoch seconds of a Date. */
export function secondsOf(now) {
  return Math.floor(now.getTime() / 1000);
}

// A fixture's time is read several times in one run (window, merge, sort, choice). Parsing the text is the costly part on a
// cold isolate (Workers Free: 10 ms CPU), so each distinct text is parsed once. Bounded: it is emptied when it gets large.
const MEMO_LIMIT = 4096;
const memo = new Map();

// The key carries the kind ("t:" instant, "d:" date) because the same text reads differently as the two.
function memoized(kind, text, parse) {
  const key = kind + text;
  let seconds = memo.get(key);
  if (seconds === undefined) {
    seconds = parse(text);
    if (memo.size >= MEMO_LIMIT) memo.clear();
    memo.set(key, seconds);
  }
  return seconds;
}

function dateOnlySeconds(text) {
  const day = parseDateOnly(text);
  return day ? utcSeconds(day.year, day.month, day.day) : null;
}

/** Epoch seconds of the kick-off, or of 00:00 UTC of the day for a date-only fixture; null when neither can be read. */
export function fixtureSeconds(fixture) {
  if (typeof fixture.kickoffUtc === "string") return memoized("t:", fixture.kickoffUtc, parseInstant);
  if (typeof fixture.dateOnly === "string") return memoized("d:", fixture.dateOnly, dateOnlySeconds);
  return null;
}

const isDateOnly = (fixture) => typeof fixture.kickoffUtc !== "string";
const startOfUtcDay = (seconds) => Math.floor(seconds / DAY) * DAY;

const compareText = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

const textOf = (value) => (typeof value === "string" ? value : "");

/**
 * Order by (time or midnight of dateOnly, home, away, id, competition, venue, uefa); a fixture without a readable time goes
 * last. The last three only settle ties between fixtures that agree on everything else, so the order never depends on the
 * order of the input.
 */
function compareDecorated(a, b) {
  return (a.t - b.t) || compareText(a.fixture.home, b.fixture.home) || compareText(a.fixture.away, b.fixture.away)
    || compareText(a.fixture.id, b.fixture.id) || compareText(textOf(a.fixture.competition), textOf(b.fixture.competition))
    || compareText(textOf(a.fixture.venueName), textOf(b.fixture.venueName))
    || (a.fixture.uefa === true ? 1 : 0) - (b.fixture.uefa === true ? 1 : 0);
}

const decorate = (fixture) => ({ fixture, t: fixtureSeconds(fixture) ?? Number.POSITIVE_INFINITY });

/** A sorted copy: (time or midnight of dateOnly, home, away, id). The input is not changed. */
export function sortFixtures(fixtures) {
  return fixtures.map(decorate).sort(compareDecorated).map((d) => d.fixture);
}

/**
 * The window of fixtures worth keeping: from 24 h ago (a date-only fixture from the start of yesterday's UTC day, and
 * counted by its 00:00 UTC) to `windowDays` days ahead.
 */
export function inWindow(fixture, now, windowDays) {
  const t = fixtureSeconds(fixture);
  if (t === null) return false;
  const nowSeconds = secondsOf(now);
  const from = isDateOnly(fixture) ? startOfUtcDay(nowSeconds - DAY) : nowSeconds - DAY;
  return t >= from && t <= nowSeconds + windowDays * DAY;
}

// ---------------------------------------------------------------------------------------------------------------------
// Merge
// ---------------------------------------------------------------------------------------------------------------------

const idOf = (id) => (typeof id === "string" && id !== "" ? id : null);

function sameTime(a, b) {
  if (a.t === null || b.t === null) return false;
  if (isDateOnly(a.fixture) || isDateOnly(b.fixture)) {
    return Math.abs(Math.floor(a.t / DAY) - Math.floor(b.t / DAY)) <= 1;
  }
  return Math.abs(a.t - b.t) <= SAME_MATCH_SECONDS;
}

/** The same team in both fixtures: the same catalog club, or (neither resolved) the same folded name. */
function strictTeam(idA, nameA, idB, nameB) {
  if (idA !== null || idB !== null) return idA === idB;
  return fold(nameA) === fold(nameB);
}

/**
 * Could the two teams be the same one? Yes when they are strictly the same, or when one of them did not resolve to a
 * catalog club (a spelling the catalog does not know; the other source may spell it differently).
 */
function looseTeam(idA, nameA, idB, nameB) {
  return idA === null || idB === null || strictTeam(idA, nameA, idB, nameB);
}

/** How the two fixtures' teams line up: "same" order, "swapped" (home/away exchanged), each with how sure it is. */
function lineUp(a, b) {
  const homeHome = [a.homeId, a.fixture.home, b.homeId, b.fixture.home];
  const awayAway = [a.awayId, a.fixture.away, b.awayId, b.fixture.away];
  const homeAway = [a.homeId, a.fixture.home, b.awayId, b.fixture.away];
  const awayHome = [a.awayId, a.fixture.away, b.homeId, b.fixture.home];
  let best = null;
  for (const [orientation, one, other] of [["same", homeHome, awayAway], ["swapped", homeAway, awayHome]]) {
    const strictOne = strictTeam(...one);
    const strictOther = strictTeam(...other);
    // "strict": both teams equal. "loose": one team equal and the other not contradicting (it did not resolve on one side).
    const kind = strictOne && strictOther ? "strict"
      : (strictOne && looseTeam(...other)) || (looseTeam(...one) && strictOther) ? "loose" : null;
    if (kind === "strict") return { orientation, kind };
    if (kind === "loose" && best === null) best = { orientation, kind };
  }
  return best;
}

/**
 * Are the two fixtures one match listed by two sources? The time must agree (36 h; a date-only fixture: its day within one
 * day), and the teams must agree in either orientation (a neutral ground has no real "home"; sources pick one). When one
 * team is spelled in a way the catalog does not know in one source (so it did not resolve), the match goes through the
 * opponent, but only if both fixtures name the same competition: an unresolved name could be any club, and a club rarely
 * plays two matches of one competition within 36 hours.
 */
function matchKind(a, b) {
  if (!sameTime(a, b)) return null;
  const found = lineUp(a, b);
  if (found === null) return null;
  if (found.kind === "loose") {
    const first = a.fixture.competition;
    if (typeof first !== "string" || first !== b.fixture.competition) return null;
  }
  return found;
}

/**
 * `kept` stays unless `other` has a real kick-off time and `kept` has none; venue/competition/uefa are filled in, and a
 * side the winner did not resolve takes the club id the other fixture resolved (so that club still finds its match).
 */
function combine(kept, other, orientation) {
  const preferOther = isDateOnly(kept.fixture) && !isDateOnly(other.fixture);
  const [first, second] = preferOther ? [other, kept] : [kept, other];
  // The orientation was found for (kept, other); the winner may be either, and a swap is its own inverse.
  const [secondHome, secondAway] = orientation === "same" ? [second.homeId, second.awayId] : [second.awayId, second.homeId];
  const homeId = first.homeId ?? secondHome;
  const awayId = first.awayId ?? secondAway;
  return {
    ...kept,
    fixture: {
      ...first.fixture,
      competition: first.fixture.competition ?? second.fixture.competition ?? null,
      uefa: first.fixture.uefa === true || second.fixture.uefa === true,
      venueName: first.fixture.venueName ?? second.fixture.venueName ?? null,
      homeId, awayId,
    },
    t: first.t,
    homeId,
    awayId,
  };
}

/**
 * Merges the fixture lists of the sources (`lists` in priority order: the first list wins a tie). A fixture is merged
 * only with one from an EARLIER list (two fixtures of the same source are two matches, whatever their teams and times,
 * except that a repeated id in one list is the same fixture and is kept once). The same match is recognised by matchKind:
 * time within 36 hours and the same two teams in either orientation, an unresolved spelling being matched through the
 * opponent (same competition required). The kept fixture is the one with a real kick-off time, else the earlier source; the
 * venue comes from any of them (the kept one first), the competition from the kept one else the other, uefa is either's.
 * When several pairs fit, the closest ones are paired first (same competition, then the smaller time gap), and every
 * fixture is paired at most once, so a second match of the same two clubs that only one source lists stays a match of its
 * own. The result is sorted (time or midnight of dateOnly, home, away, id, competition, venue, uefa) and does not depend on
 * the order within a list.
 * Preconditions: at most two lists with real overlap (the pipeline has two sources; with more, a merged entry's time can
 * drift by up to 36 h per step), and every fixture has at least one resolved club id (refresh.js drops the others).
 */
export function mergeFixtures(lists) {
  const entries = []; // one per distinct match: {fixture, t, homeId, awayId, list, seq}
  const byClub = new Map(); // club id -> entries that name it (only entries of earlier lists are looked at)
  let sequence = 0;
  const index = (entry) => {
    for (const id of new Set([entry.homeId, entry.awayId])) {
      if (id === null) continue;
      if (!byClub.has(id)) byClub.set(id, []);
      const bucket = byClub.get(id);
      if (!bucket.includes(entry)) bucket.push(entry);
    }
  };
  lists.forEach((list, listIndex) => {
    const seenIds = new Set();
    const candidates = [];
    for (const decorated of list.map(decorate).sort(compareDecorated)) {
      const { fixture } = decorated;
      if (typeof fixture.id === "string" && seenIds.has(fixture.id)) continue;
      if (typeof fixture.id === "string") seenIds.add(fixture.id);
      candidates.push({
        fixture, t: Number.isFinite(decorated.t) ? decorated.t : null,
        homeId: idOf(fixture.homeId), awayId: idOf(fixture.awayId), list: listIndex, seq: sequence++,
      });
    }
    // Every (earlier entry, candidate) pair that is one match; the closest pairs are assigned first.
    const pairs = [];
    candidates.forEach((candidate, order) => {
      const seen = new Set();
      for (const id of [candidate.homeId, candidate.awayId]) {
        for (const known of (id === null ? [] : byClub.get(id) ?? [])) {
          if (known.list >= listIndex || seen.has(known)) continue;
          seen.add(known);
          const kind = matchKind(known, candidate);
          if (kind === null) continue;
          pairs.push({
            known, candidate, order, orientation: kind.orientation, loose: kind.kind === "loose" ? 1 : 0,
            otherCompetition: (known.fixture.competition ?? null) === (candidate.fixture.competition ?? null) ? 0 : 1,
            gap: Math.abs(known.t - candidate.t),
          });
        }
      }
    });
    pairs.sort((a, b) => (a.loose - b.loose) || (a.otherCompetition - b.otherCompetition) || (a.gap - b.gap)
      || (a.order - b.order) || (a.known.seq - b.known.seq));
    const takenEntries = new Set();
    const merged = new Set();
    for (const pair of pairs) {
      if (takenEntries.has(pair.known) || merged.has(pair.candidate)) continue;
      takenEntries.add(pair.known);
      merged.add(pair.candidate);
      Object.assign(pair.known, combine(pair.known, pair.candidate, pair.orientation));
      index(pair.known); // the winner may have brought a club id the entry did not have
    }
    for (const candidate of candidates) {
      if (merged.has(candidate)) continue;
      entries.push(candidate);
      index(candidate);
    }
  });
  return sortFixtures(entries.map((entry) => entry.fixture));
}

// ---------------------------------------------------------------------------------------------------------------------
// Select
// ---------------------------------------------------------------------------------------------------------------------

/**
 * The first match (in sorted order) of the club, as home or away team, that is not finished and still relevant: a timed
 * one until 3 hours after its kick-off, a date-only one through its UTC day. (The app treats a date-only match as passed at
 * the stadium's local midnight, and the grounds of the catalog are at UTC or east of it (but for the Azores), so the app
 * lets go of it no later than this and the club's following match is not hidden for a day.) Null when there is none.
 */
export function selectNext(matches, clubId, now) {
  const nowSeconds = secondsOf(now);
  const earliestDay = dateOnlyOf(nowSeconds);
  let best = null;
  for (const fixture of matches) {
    if (fixture.homeId !== clubId && fixture.awayId !== clubId) continue;
    if (fixture.finished === true) continue;
    const t = fixtureSeconds(fixture);
    if (t === null) continue;
    if (isDateOnly(fixture) ? fixture.dateOnly < earliestDay : t + IN_PROGRESS_SECONDS < nowSeconds) continue;
    const candidate = { fixture, t };
    if (best === null || compareDecorated(candidate, best) < 0) best = candidate;
  }
  return best === null ? null : best.fixture;
}
