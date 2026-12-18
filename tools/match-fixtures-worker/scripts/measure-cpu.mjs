// CPU cost of the Worker's work, measured in Node with synthetic but realistically sized inputs. One scenario per process,
// because a cold isolate is what a cron run gets (the cron runs twice a day, so every run starts on a fresh isolate).
//
//   node scripts/measure-cpu.mjs <scenario>
//   scenarios: index | odds-cron | odds-cron-again | ics-cron | next-small | next-large
//   odds-cron is the very first run (no state yet); odds-cron-again is a normal later run (reads the state the first one wrote).
//
// Prints one JSON line {scenario, wallMs, cpuMs, ...}. `wallMs` is performance.now() around the work: all of it is
// synchronous JavaScript on one thread, so it is the closest thing to Cloudflare's "CPU time" that Node offers. `cpuMs` is
// process.cpuUsage() (user + system): it is coarse on Windows (about 15 ms ticks) and also counts V8's background threads,
// so read it as an upper bound. Cloudflare's own timers do not advance inside a Worker; the real figure is only in the
// dashboard (Worker > Metrics > CPU time) after a deploy. test/cpu.test.js runs these scenarios and checks the budgets.

import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const load = (path) => import(pathToFileURL(root + path).href);

const NOW = new Date("2026-12-18T06:10:00Z");
const DAY = 86400;

// ---------------------------------------------------------------------------------------------------------------------
// Synthetic inputs
// ---------------------------------------------------------------------------------------------------------------------

function seeded(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const catalog = JSON.parse(readFileSync(root + "../club-catalog/out/clubs.json", "utf8"));
const rng = seeded(20261218);
const clubs = catalog.clubs;
const teamName = () => clubs[Math.floor(rng() * clubs.length)].name;
const plain = (name) => name.normalize("NFD").replace(/\p{Mn}/gu, "").replace(/[ıİ]/g, "i").replace(/ß/g, "ss");
const compact = (instant) => instant.replace(/[-:]/g, "");
const instantAt = (seconds) => new Date(seconds * 1000).toISOString().replace(/\.\d{3}Z$/, "Z");

/** A fixtur.es-shaped season file: `count` events spread from 140 days before to 160 days after `NOW`. */
function icsFile(count, { uefa }) {
  const lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Synthetic fixtures//EN", "CALSCALE:GREGORIAN", "METHOD:PUBLISH"];
  const nowSeconds = NOW.getTime() / 1000;
  for (let i = 0; i < count; i += 1) {
    const day = Math.floor(nowSeconds / DAY) * DAY + Math.floor((rng() * 300 - 140)) * DAY;
    const start = day + (17 + Math.floor(rng() * 4)) * 3600 + Math.floor(rng() * 4) * 900;
    const past = start < nowSeconds;
    const home = teamName();
    const away = teamName();
    const kind = rng();
    lines.push("BEGIN:VEVENT", `UID:synthetic-${i}-${uefa ? "u" : "l"}@example.test`, "DTSTAMP:20261201T000000Z");
    if (kind < 0.03) lines.push(`DTSTART;VALUE=DATE:${compact(instantAt(day)).slice(0, 8)}`);
    else if (kind < 0.05) lines.push(`DTSTART:${compact(instantAt(day))}`);
    else lines.push(`DTSTART:${compact(instantAt(start))}`, `DTEND:${compact(instantAt(start + 7200))}`);
    lines.push(`SUMMARY:${home} - ${away}${past && kind > 0.5 ? " (2-1)" : ""}`);
    if (uefa) lines.push(`LOCATION:Synthetic Arena ${i}\\, Somewhere`);
    lines.push("DESCRIPTION:Synthetic match description that is long on purpose so that it is folded over several lines like a r", " eal feed does, and none of it is read by the parser.", "STATUS:CONFIRMED");
    if (i % 25 === 0) lines.push("BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:Reminder", "END:VALARM");
    lines.push("END:VEVENT");
  }
  lines.push("END:VCALENDAR");
  return lines.join("\r\n") + "\r\n";
}

/** The Odds API events of one sport: a round or two ahead, English/ASCII spellings. */
function oddsEvents(count) {
  const nowSeconds = NOW.getTime() / 1000;
  const events = [];
  for (let i = 0; i < count; i += 1) {
    const start = nowSeconds + Math.floor(rng() * 12 * DAY) + 3600;
    events.push({
      id: Array.from({ length: 32 }, () => "0123456789abcdef"[Math.floor(rng() * 16)]).join(""),
      sport_key: "synthetic",
      sport_title: "Synthetic",
      commence_time: instantAt(Math.floor(start / 900) * 900),
      home_team: plain(teamName()),
      away_team: plain(teamName()),
    });
  }
  return events;
}

/** A stored state of `count` matches in the shape refresh writes (built by hand: no Worker code runs to make it). */
function syntheticState(count) {
  const nowSeconds = NOW.getTime() / 1000;
  const matches = [];
  for (let i = 0; i < count; i += 1) {
    const home = clubs[Math.floor(rng() * clubs.length)];
    const away = clubs[Math.floor(rng() * clubs.length)];
    matches.push({
      id: `synthetic-${i}`, competition: "Süper Lig", uefa: false, home: home.name, away: away.name,
      kickoffUtc: instantAt(nowSeconds + (i % 40) * DAY + 3600 * 17), dateOnly: null, venueName: null, finished: false,
      homeId: home.id, awayId: away.id,
    });
  }
  const unit = { ok: true, fetchedAt: "2026-12-18T06:10:00Z", count: 0, skipped: 0, error: null, dropped: 0, unmatched: [] };
  const source = { ok: true, fetchedAt: "2026-12-18T06:10:00Z", count, skipped: 0, error: null, validators: {}, fixtures: matches, units: { a: unit } };
  return JSON.stringify({
    version: 1, generatedAt: "2026-12-18T06:10:00Z", windowDays: 45, matches,
    sources: { oddsApi: source, fixturEs: { ...source, fixtures: [] } }, unmatched: [], dropped: 0,
  });
}

// ---------------------------------------------------------------------------------------------------------------------
// Harness
// ---------------------------------------------------------------------------------------------------------------------

function memoryKv(initial) {
  const data = new Map(Object.entries(initial));
  return {
    data,
    async get(key) { return data.has(key) ? data.get(key) : null; },
    async put(key, value) { data.set(key, value); },
  };
}

// Node loads its fetch implementation (undici) lazily, about 20 ms on the first Request or Response. A Worker has these built
// in, so they are touched once before anything is timed.
await new Response(JSON.stringify({ warm: true }), { headers: { a: "b" } }).text();
new Request("https://warm.example/next?club=x");
AbortSignal.timeout(1000).addEventListener("abort", () => {});
new URL("https://warm.example/?a=b").searchParams.get("a");

const respond = (body, headers) => new Response(body, { status: 200, headers });

async function timed(work) {
  const before = process.cpuUsage();
  const start = performance.now();
  const result = await work();
  const wallMs = performance.now() - start;
  const used = process.cpuUsage(before);
  return { wallMs: +wallMs.toFixed(2), cpuMs: +((used.user + used.system) / 1000).toFixed(1), result };
}

const scenario = process.argv[2];
const report = { scenario };

if (scenario === "index") {
  const { createClubIndexFromKeys } = await load("src/clubs.js");
  const keys = JSON.parse(readFileSync(root + "src/club-keys.json", "utf8"));
  const run = await timed(() => {
    const index = createClubIndexFromKeys(keys);
    return [index.has("Q6601875"), index.match("Fenerbahce"), index.match("FSV Mainz"), index.match("Stade Rennais")];
  });
  Object.assign(report, run, { result: undefined, what: "club index over the precomputed keys + 3 lookups (one by prefix)" });
} else if (["odds-cron", "odds-cron-again", "ics-cron", "seed"].includes(scenario)) {
  const withIcs = scenario === "ics-cron";
  let seedState = null; // the state a previous run wrote, made by another process so that nothing here is warm
  if (scenario === "odds-cron-again") {
    const seeded = spawnSync(process.execPath, [fileURLToPath(import.meta.url), "seed"], { encoding: "utf8", maxBuffer: 16 * 1024 * 1024 });
    if (seeded.status !== 0) throw new Error(`seed run failed: ${seeded.stderr}`);
    seedState = seeded.stdout.trim();
  }
  const sports = ["soccer_turkey_super_league", "soccer_uefa_champs_league", "soccer_uefa_europa_league", "soccer_uefa_europa_conference_league"];
  const files = ["superlig", "turkish-cup", "champions-league", "europa-league", "uefa-conference-league"];
  const bodies = new Map();
  for (const sport of sports) bodies.set(sport, JSON.stringify(oddsEvents(18)));
  let eventCount = sports.length * 18;
  if (withIcs) {
    for (const file of files) bodies.set(file, icsFile(500, { uefa: file.includes("league") && file !== "superlig" }));
    eventCount += files.length * 500;
  }
  const realFetch = globalThis.fetch;
  globalThis.fetch = async (url) => {
    const key = [...bodies.keys()].find((k) => String(url).includes(`/${k}/`) || String(url).includes(`/${k}.ics`));
    return respond(bodies.get(key), key.includes("_") ? { "x-requests-last": "0" } : { etag: `"${key}"` });
  };
  const { default: worker } = await load("src/index.js");
  const env = { FIXTURES: memoryKv(seedState === null ? {} : { "state:v1": seedState }), ODDS_API_KEY: "synthetic-key", FIXTURES_ICS: withIcs ? "on" : "off", WINDOW_DAYS: "45" };
  const realDate = Date;
  globalThis.Date = class extends realDate {
    constructor(...args) { super(...(args.length === 0 ? [NOW.getTime()] : args)); }
    static now() { return NOW.getTime(); }
  };
  const first = await timed(() => worker.scheduled({ cron: "10 6,18 * * *" }, env));
  if (scenario === "seed") {
    process.stdout.write(env.FIXTURES.data.get("state:v1"));
    process.exit(0);
  }
  const written = JSON.parse(env.FIXTURES.data.get("state:v1"));
  const second = await timed(() => worker.scheduled({ cron: "10 6,18 * * *" }, env));
  globalThis.Date = realDate;
  globalThis.fetch = realFetch;
  Object.assign(report, {
    wallMs: first.wallMs, cpuMs: first.cpuMs, warmWallMs: second.wallMs, events: eventCount, matches: written.matches.length,
    stateKiB: +(env.FIXTURES.data.get("state:v1").length / 1024).toFixed(1),
    what: withIcs ? "scheduled(): Odds API (4 x 18 events) + 5 fixtur.es files x 500 events, cold isolate" : `scheduled(): Odds API only, 4 sports x 18 events, cold isolate, ${seedState === null ? "no state yet" : "state of an earlier run in KV"}`,
  });
} else if (scenario === "next-small" || scenario === "next-large") {
  const state = syntheticState(scenario === "next-small" ? 70 : 320);
  const { handleRequest } = await load("src/index.js");
  const env = { FIXTURES: memoryKv({ "state:v1": state }) };
  const ask = () => handleRequest(new Request("https://worker.example/next?club=Q6601875"), env, { now: NOW });
  const first = await timed(async () => (await ask()).text());
  const second = await timed(async () => (await ask()).text());
  Object.assign(report, {
    wallMs: first.wallMs, cpuMs: first.cpuMs, warmWallMs: second.wallMs, stateKiB: +(state.length / 1024).toFixed(1),
    what: `GET /next on a cold isolate, state of ${scenario === "next-small" ? 70 : 320} matches`,
  });
} else {
  console.error("usage: node scripts/measure-cpu.mjs index | odds-cron | odds-cron-again | ics-cron | next-small | next-large");
  process.exit(2);
}
console.log(JSON.stringify(report));
