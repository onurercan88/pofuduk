// The one KV value this Worker keeps: "state:v1" (see README.md). Read tolerantly (a missing, corrupt or foreign value is
// "no state"), written with an expiry so that a Worker that stops refreshing does not serve old matches for ever.

import { parseInstant } from "./dates.js";
import { secondsOf } from "./merge.js";

export const STATE_KEY = "state:v1";
export const STATE_VERSION = 1;
/** The state expires 14 days after its last write. */
export const STATE_TTL_SECONDS = 14 * 24 * 3600;
/** A failed source keeps its previous fixtures only while its last good fetch is at most this old. */
export const CARRY_OVER_SECONDS = 3 * 24 * 3600;

const isObject = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
const isStringOrNull = (value) => value === null || typeof value === "string";

/** The shape every stored fixture must have; anything else in the list is dropped when the state is read. */
function isStoredFixture(value) {
  return isObject(value)
    && typeof value.id === "string" && typeof value.home === "string" && typeof value.away === "string"
    && isStringOrNull(value.kickoffUtc) && isStringOrNull(value.dateOnly)
    && (value.kickoffUtc !== null || value.dateOnly !== null);
}

/**
 * The stored state, or null when there is none: no value, text that is not JSON, another version or a value of the wrong
 * shape. A KV error is not swallowed (the caller answers "temporarily unavailable", it does not claim "no data").
 * @param {{get: (key: string, type?: string) => Promise<string|null>}} kv
 */
export async function readState(kv) {
  const text = await kv.get(STATE_KEY, "text");
  if (typeof text !== "string" || text === "") return null;
  let value;
  try {
    value = JSON.parse(text);
  } catch {
    return null;
  }
  if (!isObject(value) || value.version !== STATE_VERSION) return null;
  if (typeof value.generatedAt !== "string" || parseInstant(value.generatedAt) === null) return null;
  if (!Array.isArray(value.matches) || !isObject(value.sources)) return null;
  return { ...value, matches: value.matches.filter(isStoredFixture) };
}

/** Writes the state with the 14 day expiry. One put per call. */
export async function writeState(kv, state) {
  await kv.put(STATE_KEY, JSON.stringify(state), { expirationTtl: STATE_TTL_SECONDS });
}

/**
 * A source's stored part with every field checked: arrays are arrays, units are objects. Anything unusable becomes empty,
 * so a hand-edited or older state can never make a refresh throw.
 */
export function readSourceState(raw) {
  const source = isObject(raw) ? raw : {};
  const units = {};
  if (isObject(source.units)) {
    for (const [key, unit] of Object.entries(source.units)) {
      if (!isObject(unit)) continue;
      units[key] = {
        ok: unit.ok === true,
        fetchedAt: typeof unit.fetchedAt === "string" ? unit.fetchedAt : null,
        count: Number.isInteger(unit.count) ? unit.count : 0,
        skipped: Number.isInteger(unit.skipped) ? unit.skipped : 0,
        error: typeof unit.error === "string" ? unit.error : null,
        dropped: Number.isInteger(unit.dropped) ? unit.dropped : 0,
        unmatched: Array.isArray(unit.unmatched) ? unit.unmatched.filter((n) => typeof n === "string") : [],
      };
    }
  }
  const validators = {};
  if (isObject(source.validators)) {
    for (const [key, v] of Object.entries(source.validators)) {
      if (!isObject(v)) continue;
      validators[key] = {
        etag: typeof v.etag === "string" && v.etag !== "" ? v.etag : null,
        lastModified: typeof v.lastModified === "string" && v.lastModified !== "" ? v.lastModified : null,
        at: typeof v.at === "string" ? v.at : null,
      };
    }
  }
  return {
    ok: source.ok === true,
    fetchedAt: typeof source.fetchedAt === "string" ? source.fetchedAt : null,
    count: Number.isInteger(source.count) ? source.count : 0,
    skipped: Number.isInteger(source.skipped) ? source.skipped : 0,
    error: typeof source.error === "string" ? source.error : null,
    validators,
    fixtures: Array.isArray(source.fixtures) ? source.fixtures.filter(isStoredFixture) : [],
    units,
  };
}

/** Age in seconds of a stored instant at `now`; null when the instant is missing or unreadable. */
export function ageSeconds(instant, now) {
  const at = typeof instant === "string" ? parseInstant(instant) : null;
  return at === null ? null : secondsOf(now) - at;
}

/** May a failed unit keep its previous fixtures? Only while its last good fetch is at most 3 days old. */
export function canCarryOver(unit, now) {
  if (!unit) return false;
  const age = ageSeconds(unit.fetchedAt, now);
  return age !== null && age <= CARRY_OVER_SECONDS;
}

/** What GET /status shows: no secrets, no validators, no fixtures. `enabled` says which sources the env switches on. */
export function statusOf(state, { enabled, windowDays, now }) {
  const sources = {};
  for (const name of Object.keys(enabled)) {
    const stored = state && isObject(state.sources) && isObject(state.sources[name]) ? readSourceState(state.sources[name]) : null;
    sources[name] = {
      enabled: enabled[name] === true,
      ok: stored ? stored.ok : null,
      fetchedAt: stored ? stored.fetchedAt : null,
      count: stored ? stored.count : 0,
      skipped: stored ? stored.skipped : 0,
      error: stored ? stored.error : null,
    };
  }
  const age = state ? ageSeconds(state.generatedAt, now) : null;
  return {
    generatedAt: state ? state.generatedAt : null,
    ageMinutes: age === null ? null : Math.max(0, Math.floor(age / 60)),
    windowDays: state && Number.isInteger(state.windowDays) ? state.windowDays : windowDays,
    matches: state ? state.matches.length : 0,
    dropped: state && Number.isInteger(state.dropped) ? state.dropped : 0,
    unmatched: state && Array.isArray(state.unmatched) ? state.unmatched.filter((n) => typeof n === "string") : [],
    sources,
  };
}
