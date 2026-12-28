// Match-day fixtures Worker: a cron keeps a small KV copy of the next matches of the clubs in the bundled catalog,
// GET /next?club=<id> answers from it. See README.md.
//
// Privacy: a request is answered and forgotten. Nothing about the caller (IP address, club id, headers) is logged or
// stored; there are no cookies and no CORS headers. Secrets (ODDS_API_KEY, REFRESH_TOKEN) come from env only and never
// appear in a response, a log line or an error message.

import clubKeys from "./club-keys.json" with { type: "json" };
import { createClubIndexFromKeys, nameForApps } from "./clubs.js";
import { HAND_KEPT } from "./hand-kept.js";
import { selectNext } from "./merge.js";
import { ALL_FAILED_PREFIX, parseWindowDays, refresh } from "./refresh.js";
import { enabledSources } from "./sources.js";
import { readState, statusOf } from "./state.js";

const JSON_TYPE = "application/json; charset=utf-8";
/** How long a /next answer may be reused by the edge cache (Workers Cache, see wrangler.toml). */
const NEXT_CACHE_CONTROL = "public, max-age=300";

function reply(request, status, body, headers = {}) {
  return new Response(request.method === "HEAD" ? null : JSON.stringify(body), {
    status,
    headers: { "Content-Type": JSON_TYPE, "Cache-Control": "no-store", ...headers },
  });
}

const failure = (request, status, message, headers) => reply(request, status, { error: message }, headers);

function clockOf(deps) {
  if (typeof deps.now === "function") return deps.now();
  return deps.now instanceof Date ? deps.now : new Date();
}

// The club index over the folded names of the bundled catalog (src/club-keys.json, made by `npm run keys` from
// tools/club-catalog/out/clubs.json): one per isolate, nothing is folded at run time.
let sharedClubIndex = null;
const clubIndexOf = (deps) => deps.clubIndex ?? (sharedClubIndex ??= createClubIndexFromKeys(clubKeys));

// A lone surrogate (only possible from JSON text) is written as an escape that Swift's JSONDecoder refuses; U+FFFD instead.
const wellFormed = (text) => (typeof text === "string" ? text.toWellFormed() : text);

/** The match as the apps read it (MATCHDAY.md contract): every key present, null where unknown. */
function matchAnswer(fixture) {
  return {
    id: wellFormed(fixture.id),
    competition: wellFormed(fixture.competition ?? null),
    uefa: fixture.uefa === true,
    home: wellFormed(nameForApps(fixture.home)),
    away: wellFormed(nameForApps(fixture.away)),
    kickoffUtc: fixture.kickoffUtc ?? null,
    dateOnly: fixture.dateOnly ?? null,
    venueName: wellFormed(fixture.venueName ?? null),
    venueLat: null,
    venueLon: null,
  };
}

async function digest(text) {
  return new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
}

/** Compares two strings in time that does not depend on where they differ (both are hashed to 32 bytes first). */
export async function constantTimeEqual(a, b) {
  const [x, y] = await Promise.all([digest(a), digest(b)]);
  let difference = 0;
  for (let i = 0; i < x.length; i += 1) difference |= x[i] ^ y[i];
  return difference === 0;
}

async function handleNext(request, url, env, deps) {
  // Exactly "?club=<id>" and nothing else (no spaces, no extra or repeated parameter): every other spelling of the same
  // question would be a cache key of its own and cost a KV read, so it is refused before any KV access.
  const names = [...url.searchParams.keys()];
  const club = url.searchParams.get("club");
  const canonical = club !== null && (url.search === `?club=${club}` || url.search === `?club=${encodeURIComponent(club)}`);
  if (names.length !== 1 || names[0] !== "club" || !canonical || !clubIndexOf(deps).has(club)) {
    return failure(request, 400, "unknown club");
  }
  const state = await readState(deps.kv ?? env.FIXTURES);
  if (state === null) return failure(request, 503, "no data yet", { "Retry-After": "900" });
  const match = selectNext([...state.matches, ...(deps.handKept ?? HAND_KEPT)], club, clockOf(deps));
  return reply(request, 200, { club, generatedAt: state.generatedAt, match: match === null ? null : matchAnswer(match) },
    { "Cache-Control": NEXT_CACHE_CONTROL });
}

async function handleStatus(request, env, deps) {
  const state = await readState(deps.kv ?? env.FIXTURES);
  return reply(request, 200, statusOf(state, {
    enabled: enabledSources(env),
    windowDays: parseWindowDays(env.WINDOW_DAYS),
    now: clockOf(deps),
  }));
}

/** POST /refresh: the same run as the cron (a deployed cron cannot be started by hand). Only with REFRESH_TOKEN set. */
async function handleRefresh(request, env, deps) {
  const token = env.REFRESH_TOKEN;
  if (typeof token !== "string" || token === "") return failure(request, 404, "not found");
  if (request.method !== "POST") return failure(request, 405, "method not allowed", { Allow: "POST" });
  const given = /^Bearer (.+)$/i.exec(request.headers.get("Authorization") ?? "");
  if (!(await constantTimeEqual(given ? given[1] : "", token)) || !given) {
    return failure(request, 401, "unauthorized", { "WWW-Authenticate": "Bearer" });
  }
  try {
    const result = await runRefresh(env, deps);
    // "unconfigured" = no source is switched on (ODDS_API_KEY missing or empty): nothing was fetched or written.
    return reply(request, 200, result?.status === "unconfigured" ? { ok: true, status: "unconfigured" } : { ok: true });
  } catch (error) {
    // The one failure worth explaining to the (token-holding) caller is "every source failed": its text is made of fixed
    // phrases ("HTTP 401 (soccer_...)"), never a URL, a key or a token. Any other error (KV, ...) gets no detail.
    const message = error instanceof Error ? error.message : "";
    const detail = message.startsWith(ALL_FAILED_PREFIX) ? message : undefined;
    return reply(request, 500, detail === undefined ? { error: "refresh failed" } : { error: "refresh failed", detail });
  }
}

/**
 * Routes one request. `deps` replaces the clock (`now`: Date or () => Date), the KV namespace (`kv`), the club index,
 * `fetch`, the parsers and the hand-kept cup matches (`handKept`); the Worker itself passes none.
 */
export async function handleRequest(request, env, deps = {}) {
  try {
    const url = new URL(request.url);
    switch (url.pathname) {
      case "/next":
      case "/status":
        if (request.method !== "GET" && request.method !== "HEAD") {
          return failure(request, 405, "method not allowed", { Allow: "GET, HEAD" });
        }
        return url.pathname === "/next" ? await handleNext(request, url, env, deps) : await handleStatus(request, env, deps);
      case "/refresh":
        return await handleRefresh(request, env, deps);
      default:
        return failure(request, 404, "not found");
    }
  } catch {
    // A KV error or anything unexpected: no detail goes out (it could hold a URL or a key).
    return failure(request, 500, "temporarily unavailable");
  }
}

/** The cron body. Throws when every enabled source failed and nothing could be carried over (a failed run on the dashboard). */
export function runRefresh(env, deps = {}) {
  return refresh({
    env,
    kv: deps.kv ?? env.FIXTURES,
    fetch: deps.fetch ?? ((url, init) => globalThis.fetch(url, init)),
    now: clockOf(deps),
    clubIndex: clubIndexOf(deps),
    parsers: deps.parsers,
  });
}

export default {
  fetch(request, env) {
    return handleRequest(request, env);
  },
  async scheduled(controller, env) {
    await runRefresh(env);
  },
};
