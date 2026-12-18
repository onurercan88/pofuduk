// One refresh run: fetch every enabled source, resolve the team names to catalog clubs, keep what falls in the window,
// merge the sources and write the state once. Called by the cron (and by POST /refresh when REFRESH_TOKEN is set).
//
// Everything outside comes in as a parameter (env, kv, fetch, now, clubIndex, parsers): no globals, no clock, no network.
//
// Failure rules
//   - A "unit" is one Odds API sport or one fixtur.es file. A failed unit keeps its previous fixtures while its last good
//     fetch is at most 3 days old; the other units of the source are not affected.
//   - No source enabled: nothing is written and nothing throws (unconfigured is not an error).
//   - Every enabled source failed and nothing could be carried over: the previous state is left alone and the run throws,
//     so that the dashboard shows a failed cron.

import { formatInstant } from "./dates.js";
import { fixtureSeconds, inWindow, mergeFixtures, secondsOf, sortFixtures } from "./merge.js";
import { DEFAULT_PARSERS, SOURCES, SOURCE_NAMES, enabledSources } from "./sources.js";
import { STATE_VERSION, canCarryOver, readSourceState, readState, writeState } from "./state.js";

export const DEFAULT_WINDOW_DAYS = 45;
/** The start of the error text of a run in which every source failed (index.js shows it to the token holder of /refresh). */
export const ALL_FAILED_PREFIX = "every enabled source failed";
export const MAX_UNMATCHED = 50;
export const UNCONFIGURED_LINE = "match-fixtures-worker: no source is enabled (ODDS_API_KEY or FIXTURES_ICS), nothing to do";

/** WINDOW_DAYS from the environment: an integer 1...120, else 45. */
export function parseWindowDays(value) {
  const text = typeof value === "number" ? String(value) : typeof value === "string" ? value.trim() : "";
  if (!/^\d{1,4}$/.test(text)) return DEFAULT_WINDOW_DAYS;
  const days = Number(text);
  return days >= 1 && days <= 120 ? days : DEFAULT_WINDOW_DAYS;
}

/** Distinct names, sorted (by code unit, so the order never depends on a locale), at most 50. */
export function capNames(names) {
  return [...new Set(names)].sort().slice(0, MAX_UNMATCHED);
}

/** The shape stored for every fixture, in a fixed key order. */
function stored(fixture, homeId, awayId) {
  const timed = typeof fixture.kickoffUtc === "string";
  return {
    id: fixture.id,
    competition: typeof fixture.competition === "string" ? fixture.competition : null,
    uefa: fixture.uefa === true,
    home: fixture.home,
    away: fixture.away,
    kickoffUtc: timed ? fixture.kickoffUtc : null,
    dateOnly: timed ? null : fixture.dateOnly,
    venueName: typeof fixture.venueName === "string" && fixture.venueName !== "" ? fixture.venueName : null,
    finished: false,
    homeId,
    awayId,
  };
}

/** A parser result that has what the rest of the code needs; anything else is counted as skipped. */
function isUsable(fixture) {
  return fixture !== null && typeof fixture === "object"
    && typeof fixture.id === "string" && typeof fixture.home === "string" && typeof fixture.away === "string"
    && (typeof fixture.kickoffUtc === "string" || typeof fixture.dateOnly === "string");
}

/** Fresh parser output -> the fixtures to keep (finished and out-of-window ones go, clubs that are not in the catalog too). */
function resolveFixtures(parsed, { clubIndex, now, windowDays, names }) {
  const resolve = (name) => {
    if (!names.has(name)) names.set(name, clubIndex.match(name));
    return names.get(name);
  };
  const kept = [];
  const unmatched = [];
  let dropped = 0;
  let skipped = 0;
  for (const fixture of parsed) {
    if (!isUsable(fixture)) { skipped += 1; continue; }
    if (fixture.finished === true) continue;
    if (fixtureSeconds(fixture) === null) { skipped += 1; continue; } // a time text nobody can read: counted, not silent
    if (!inWindow(fixture, now, windowDays)) continue;
    const homeId = resolve(fixture.home);
    const awayId = resolve(fixture.away);
    if (homeId === null) unmatched.push(fixture.home);
    if (awayId === null) unmatched.push(fixture.away);
    if (homeId === null && awayId === null) { dropped += 1; continue; }
    // Both sides the same club (two spellings of one club in one fixture): bad data, never served.
    if (homeId !== null && homeId === awayId) { dropped += 1; continue; }
    kept.push(stored(fixture, homeId, awayId));
  }
  return { kept, unmatched: capNames(unmatched), dropped, skipped };
}

/** The earlier fixtures of one unit, still in the window (they were resolved when they were stored). */
function earlier(previous, unit, { now, windowDays }) {
  return previous.fixtures
    .filter((f) => f.competition === unit.competition && inWindow(f, now, windowDays)
      && (typeof f.homeId === "string" || typeof f.awayId === "string"))
    .map((f) => stored(f, typeof f.homeId === "string" ? f.homeId : null, typeof f.awayId === "string" ? f.awayId : null));
}

/** "HTTP 429 (soccer_turkey_super_league, soccer_uefa_champs_league); network error (...)": a fixed phrase per kind. */
function summarizeErrors(failed) {
  const byError = new Map();
  for (const { unit, error } of failed) {
    if (!byError.has(error)) byError.set(error, []);
    byError.get(error).push(unit.key);
  }
  return [...byError].map(([error, keys]) => `${error} (${keys.join(", ")})`).join("; ");
}

/** Fetches one source and turns the unit results into its stored part. */
async function refreshSource(name, context) {
  const { env, fetch, parsers, now, windowDays, previousState } = context;
  const previous = readSourceState(previousState?.sources?.[name]);
  const results = await SOURCES[name].run({ env, fetch, parsers, previous, now });
  const nowIso = formatInstant(secondsOf(now));
  const units = {};
  const validators = {};
  let fixtures = [];
  let skipped = 0;
  for (const result of results) {
    const key = result.unit.key;
    const before = previous.units[key];
    let kept;
    let unit;
    if (result.ok && !result.notModified) {
      const out = resolveFixtures(result.fixtures, context);
      kept = out.kept;
      unit = {
        ok: true, fetchedAt: nowIso, count: kept.length, skipped: result.skipped + out.skipped, error: null,
        dropped: out.dropped, unmatched: out.unmatched,
      };
      if (result.validator) validators[key] = result.validator;
    } else if (result.ok) {
      // 304: the file did not change, so what was stored for it is still right.
      kept = earlier(previous, result.unit, context);
      unit = {
        ok: true, fetchedAt: nowIso, count: kept.length, skipped: before ? before.skipped : 0, error: null,
        dropped: before ? before.dropped : 0, unmatched: before ? before.unmatched : [],
      };
      if (result.validator) validators[key] = result.validator;
    } else {
      const carry = canCarryOver(before, now);
      kept = carry ? earlier(previous, result.unit, context) : [];
      unit = {
        ok: false, fetchedAt: before ? before.fetchedAt : null, count: kept.length, skipped: carry ? before.skipped : 0,
        error: result.error, dropped: carry ? before.dropped : 0, unmatched: carry ? before.unmatched : [],
      };
    }
    units[key] = unit;
    skipped += unit.skipped;
    fixtures = fixtures.concat(kept);
  }
  fixtures = sortFixtures(fixtures);
  const anyOk = results.some((r) => r.ok);
  const failed = results.filter((r) => !r.ok);
  return {
    anyOk,
    state: {
      ok: failed.length === 0,
      fetchedAt: anyOk ? nowIso : previous.fetchedAt,
      count: fixtures.length,
      skipped,
      error: failed.length === 0 ? null : summarizeErrors(failed),
      validators,
      fixtures,
      units,
    },
  };
}

/**
 * @param {object} options
 * @param {object} options.env      WINDOW_DAYS, ODDS_API_KEY, ODDS_API_AUTH, FIXTURES_ICS
 * @param {object} options.kv       KV namespace (get / put)
 * @param {Function} options.fetch  fetch(url, init)
 * @param {Date} options.now
 * @param {{match: Function}} options.clubIndex
 * @param {{parseIcs: Function, parseOddsEvents: Function}} [options.parsers]  default: the real parsers
 * @returns {Promise<{status: "unconfigured"} | {status: "ok", matches: number}>}
 */
export async function refresh({ env, kv, fetch, now, clubIndex, parsers }) {
  const enabled = enabledSources(env);
  const active = SOURCE_NAMES.filter((name) => enabled[name]);
  if (active.length === 0) {
    console.log(UNCONFIGURED_LINE);
    return { status: "unconfigured" };
  }
  const windowDays = parseWindowDays(env.WINDOW_DAYS);
  const previousState = await readState(kv);
  const context = {
    env, fetch, now, windowDays, clubIndex, previousState,
    parsers: parsers ?? DEFAULT_PARSERS,
    names: new Map(), // team name -> club id | null, for this run
  };

  const sources = {};
  let anyOk = false;
  for (const name of active) {
    const result = await refreshSource(name, context);
    sources[name] = result.state;
    anyOk = anyOk || result.anyOk;
  }

  const lists = active.map((name) => sources[name].fixtures);
  if (!anyOk && lists.every((list) => list.length === 0)) {
    // Not written: a good older state is better than an empty one.
    const why = active.map((name) => `${name}: ${sources[name].error}`).join("; ");
    throw new Error(`${ALL_FAILED_PREFIX} and nothing could be carried over (${why})`);
  }

  const units = active.flatMap((name) => Object.values(sources[name].units));
  const matches = mergeFixtures(lists);
  await writeState(kv, {
    version: STATE_VERSION,
    generatedAt: formatInstant(secondsOf(now)),
    windowDays,
    matches,
    sources,
    unmatched: capNames(units.flatMap((unit) => unit.unmatched)),
    dropped: units.reduce((sum, unit) => sum + unit.dropped, 0),
  });
  return { status: "ok", matches: matches.length };
}
