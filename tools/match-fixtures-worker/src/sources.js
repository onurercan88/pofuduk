// The two places fixtures come from, and how each is fetched. This file only does the network part; parsing is done by
// the parsers (src/ics.js, src/odds.js) and everything after that by refresh.js.
//
// Secrets and addresses: the Odds API key comes only from env.ODDS_API_KEY and is used only inside the request. Every error
// that leaves this module is a SourceError with a fixed phrase ("HTTP 429", "network error" ...): never the text of a
// caught error, never a URL. Outgoing requests carry the generic User-Agent below and nothing else about this project.

import { formatInstant } from "./dates.js";
import { parseIcs } from "./ics.js";
import { secondsOf } from "./merge.js";
import { parseOddsEvents } from "./odds.js";
import { ageSeconds } from "./state.js";

export const USER_AGENT = "match-fixtures-worker/1.0";
export const ODDS_API_BASE = "https://api.the-odds-api.com/v4/sports";
export const ICS_BASE = "https://ics.fixtur.es/v2/league";

/** Sources in priority order (the first wins a tie when the same match is listed twice). */
export const SOURCE_NAMES = ["oddsApi", "fixturEs"];

/** The Odds API sport keys; the competition label is what the app shows. The Turkish Cup is not offered there. */
export const ODDS_SPORTS = [
  { key: "soccer_turkey_super_league", competition: "Süper Lig", uefa: false },
  { key: "soccer_uefa_champs_league", competition: "UEFA Şampiyonlar Ligi", uefa: true },
  { key: "soccer_uefa_europa_league", competition: "UEFA Avrupa Ligi", uefa: true },
  { key: "soccer_uefa_europa_conference_league", competition: "UEFA Konferans Ligi", uefa: true },
];

/** The fixtur.es league files. Off until the owner has written permission (env.FIXTURES_ICS = "on"). */
export const ICS_FILES = [
  { key: "superlig", competition: "Süper Lig", uefa: false },
  { key: "turkish-cup", competition: "Türkiye Kupası", uefa: false },
  { key: "champions-league", competition: "UEFA Şampiyonlar Ligi", uefa: true },
  { key: "europa-league", competition: "UEFA Avrupa Ligi", uefa: true },
  { key: "uefa-conference-league", competition: "UEFA Konferans Ligi", uefa: true },
];

/**
 * A response body longer than this is refused (bytes, counted while it streams in). A real Odds API answer is about 6 KB per
 * sport and a fixtur.es league file about 100 KB; anything much bigger would not be parsed within the 10 ms CPU of Workers
 * Free anyway, so it is refused before it is buffered or parsed.
 */
export const MAX_ODDS_BODY_BYTES = 256 * 1024;
export const MAX_ICS_BODY_BYTES = 1536 * 1024;
/** A stored ETag / Last-Modified is used for a conditional GET only this long after the last full download. */
export const VALIDATOR_MAX_AGE_SECONDS = 20 * 3600;
export const FETCH_TIMEOUT_MS = 20000;

export const QUOTA_GUARD_ERROR = "x-requests-last was not 0 (the events call must be free): Odds API calls stopped";
export const QUOTA_STOPPED_ERROR = "not fetched: Odds API calls were stopped by the quota guard";

/** An error whose message is safe to store and show: a fixed phrase, never a URL, a key or the text of another error. */
export class SourceError extends Error {
  constructor(message) {
    super(message);
    this.name = "SourceError";
  }
}

/** The message to record for anything thrown while fetching. Unknown errors become a fixed phrase. */
export function safeMessage(error) {
  return error instanceof SourceError ? error.message : "unexpected error";
}

/** Which sources the environment switches on. The Odds API needs a key; fixtur.es needs FIXTURES_ICS = "on". */
export function enabledSources(env) {
  return {
    oddsApi: typeof env?.ODDS_API_KEY === "string" && env.ODDS_API_KEY.trim() !== "",
    fixturEs: env?.FIXTURES_ICS === "on",
  };
}

/** The real parsers; refresh() takes others as a parameter (the core tests inject stand-ins). */
export const DEFAULT_PARSERS = { parseIcs, parseOddsEvents };

/**
 * One request. `redirect` is "manual" for the calls that carry the Odds API key: a redirect (a 3xx answer) is then an error
 * and the key is never sent on to another address (Workers forwards custom headers such as x-api-key on a followed redirect).
 */
async function send(fetchFn, url, init, redirect = "follow") {
  try {
    return await fetchFn(url, { ...init, cache: "no-store", redirect, signal: AbortSignal.timeout(FETCH_TIMEOUT_MS) });
  } catch (error) {
    // The message of a fetch error can contain the URL, and with it the key: only a fixed phrase goes on.
    throw new SourceError(error?.name === "TimeoutError" || error?.name === "AbortError" ? "timeout" : "network error");
  }
}

/** The body as text, refused as soon as it is over `maxBytes` (the rest is never read). */
async function readText(response, maxBytes) {
  const declared = Number(response.headers.get("content-length"));
  if (Number.isFinite(declared) && declared > maxBytes) throw new SourceError("response too large");
  const reader = typeof response.body?.getReader === "function" ? response.body.getReader() : null;
  if (reader === null) {
    let text;
    try {
      text = await response.text();
    } catch {
      throw new SourceError("network error");
    }
    if (new TextEncoder().encode(text).length > maxBytes) throw new SourceError("response too large");
    return text;
  }
  const chunks = [];
  let total = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        reader.cancel().catch(() => {});
        throw new SourceError("response too large");
      }
      chunks.push(value);
    }
  } catch (error) {
    throw error instanceof SourceError ? error : new SourceError("network error");
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder("utf-8").decode(bytes);
}

const isFixtureList = (parsed) => parsed && Array.isArray(parsed.fixtures);

function parsedResult(unit, parsed) {
  if (!isFixtureList(parsed)) throw new SourceError("invalid response");
  return { unit, ok: true, fixtures: parsed.fixtures, skipped: Number.isInteger(parsed.skipped) ? parsed.skipped : 0 };
}

/** "0", " 0 " and "0.0" are free; a missing header is not a failure, anything else (a number above 0, text) is. */
function costsCredits(headerValue) {
  if (headerValue === null || headerValue === undefined) return false;
  const text = String(headerValue).trim();
  return !(text !== "" && Number(text) === 0);
}

/**
 * The Odds API: GET /v4/sports/<sport>/events for each sport, one after the other. The call is free (0 credits); after
 * every response x-requests-last is read, and if it is present and not 0 all further calls of this run are cancelled.
 * The key goes in the apiKey query parameter, or in the x-api-key header when env.ODDS_API_AUTH is "header".
 * Result per sport: {unit, ok:true, fixtures, skipped} or {unit, ok:false, error}.
 */
async function runOdds({ env, fetch, parsers }) {
  const key = env.ODDS_API_KEY.trim();
  const inHeader = env.ODDS_API_AUTH === "header";
  const results = [];
  let stopped = false;
  for (const unit of ODDS_SPORTS) {
    if (stopped) {
      results.push({ unit, ok: false, error: QUOTA_STOPPED_ERROR });
      continue;
    }
    try {
      const query = inHeader ? "dateFormat=iso" : `apiKey=${encodeURIComponent(key)}&dateFormat=iso`;
      const headers = { "User-Agent": USER_AGENT, Accept: "application/json" };
      if (inHeader) headers["x-api-key"] = key;
      const response = await send(fetch, `${ODDS_API_BASE}/${unit.key}/events?${query}`, { method: "GET", headers }, "manual");
      if (costsCredits(response.headers.get("x-requests-last"))) {
        stopped = true;
        results.push({ unit, ok: false, error: QUOTA_GUARD_ERROR });
        continue;
      }
      if (!response.ok) throw new SourceError(`HTTP ${response.status}`);
      let value;
      try {
        value = JSON.parse(await readText(response, MAX_ODDS_BODY_BYTES));
      } catch (error) {
        throw error instanceof SourceError ? error : new SourceError("invalid response");
      }
      let parsed;
      try {
        parsed = parsers.parseOddsEvents(value, { competition: unit.competition, uefa: unit.uefa });
      } catch {
        throw new SourceError("invalid response");
      }
      results.push(parsedResult(unit, parsed));
    } catch (error) {
      results.push({ unit, ok: false, error: safeMessage(error) });
    }
  }
  return results;
}

/** May this file be asked with If-None-Match / If-Modified-Since? Only while its last full download is recent. */
function usableValidator(validator, previousUnit, now) {
  if (!validator || !previousUnit || previousUnit.ok !== true) return false;
  if (validator.etag === null && validator.lastModified === null) return false;
  const age = ageSeconds(validator.at, now);
  return age !== null && age >= 0 && age <= VALIDATOR_MAX_AGE_SECONDS;
}

/**
 * fixtur.es league files, one after the other, with conditional GET. A 304 reuses the previous fixtures of that file;
 * a full download is forced once the stored validators are older than 20 hours so that matches that came into the window
 * since are not missed. Result per file: {unit, ok:true, fixtures, skipped, validator}, {unit, ok:true, notModified:true,
 * validator} or {unit, ok:false, error}. `validator` is {etag, lastModified, at} or null.
 */
async function runFixturEs({ fetch, parsers, previous, now }) {
  const results = [];
  for (const unit of ICS_FILES) {
    try {
      const known = previous.validators[unit.key];
      const conditional = usableValidator(known, previous.units[unit.key], now);
      const headers = { "User-Agent": USER_AGENT, Accept: "text/calendar, text/plain;q=0.9, */*;q=0.1" };
      if (conditional && known.etag !== null) headers["If-None-Match"] = known.etag;
      if (conditional && known.lastModified !== null) headers["If-Modified-Since"] = known.lastModified;
      const response = await send(fetch, `${ICS_BASE}/${unit.key}.ics`, { method: "GET", headers });
      const etag = response.headers.get("etag");
      const lastModified = response.headers.get("last-modified");
      if (response.status === 304) {
        if (!conditional) throw new SourceError("HTTP 304");
        results.push({
          unit,
          ok: true,
          notModified: true,
          validator: { etag: etag || known.etag, lastModified: lastModified || known.lastModified, at: known.at },
        });
        continue;
      }
      if (!response.ok) throw new SourceError(`HTTP ${response.status}`);
      const text = await readText(response, MAX_ICS_BODY_BYTES);
      let parsed;
      try {
        parsed = parsers.parseIcs(text, { competition: unit.competition, uefa: unit.uefa });
      } catch {
        throw new SourceError("invalid response");
      }
      const result = parsedResult(unit, parsed);
      result.validator = etag || lastModified
        ? { etag: etag || null, lastModified: lastModified || null, at: formatInstant(secondsOf(now)) }
        : null;
      results.push(result);
    } catch (error) {
      results.push({ unit, ok: false, error: safeMessage(error) });
    }
  }
  return results;
}

export const SOURCES = {
  oddsApi: { units: ODDS_SPORTS, run: runOdds },
  fixturEs: { units: ICS_FILES, run: runFixturEs },
};
