// README.md and wrangler.toml must say what the code does: names of variables and secrets, URLs, numbers, commands.
// These tests read the text files and compare them with the constants of the code, so a change on one side shows up.

import test from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { CARRY_OVER_SECONDS, STATE_KEY, STATE_TTL_SECONDS } from "../src/state.js";
import { DEFAULT_WINDOW_DAYS, MAX_UNMATCHED } from "../src/refresh.js";
import {
  ICS_BASE, ICS_FILES, MAX_ICS_BODY_BYTES, MAX_ODDS_BODY_BYTES, ODDS_API_BASE, ODDS_SPORTS, USER_AGENT, VALIDATOR_MAX_AGE_SECONDS,
} from "../src/sources.js";
import { MIN_PREFIX_LENGTH } from "../src/clubs.js";

const path = (relative) => fileURLToPath(new URL(relative, import.meta.url));
const read = (relative) => readFileSync(path(relative), "utf8").replace(/\r\n/g, "\n");
const readme = read("../README.md");
const toml = read("../wrangler.toml");
const pkg = JSON.parse(read("../package.json"));
const sources = readdirSync(path("../src")).filter((name) => name.endsWith(".js")).map((name) => [name, read(`../src/${name}`)]);

/** The value of `key = "value"` or `key = value` in wrangler.toml (the first one), or undefined. */
const tomlValue = (key) => new RegExp(`^${key}\\s*=\\s*"?([^"\\n#]*?)"?\\s*(#.*)?$`, "m").exec(toml)?.[1];
const tomlSection = (name) => new RegExp(`^\\[+${name.replace(/[.[\]]/g, "\\$&")}\\]+\\s*$([\\s\\S]*?)(?=^\\[|(?![\\s\\S]))`, "m").exec(toml)?.[1] ?? "";

test("wrangler.toml: name, entry, date, address, cron, binding, variables, cache and logs", () => {
  assert.equal(tomlValue("name"), "match-fixtures-worker");
  assert.equal(pkg.name, "match-fixtures-worker");
  assert.equal(tomlValue("main"), "src/index.js");
  assert.ok(existsSync(path("../src/index.js")));
  assert.ok(tomlValue("compatibility_date") >= "2025-06-01", "not older than the rain-map worker's date");
  assert.equal(tomlValue("workers_dev"), "true");
  assert.equal(tomlValue("preview_urls"), "false");
  assert.match(tomlSection("triggers"), /^crons\s*=\s*\["10 6,18 \* \* \*"\]\s*$/m);
  assert.match(readme, /06:10 and 18:10 UTC/);
  assert.match(tomlSection("[kv_namespaces]"), /binding\s*=\s*"FIXTURES"/);
  // The placeholder as shipped, or the 32-hex namespace id the owner pasted in README step 2 (npm test must stay green).
  assert.match(tomlSection("[kv_namespaces]"), /id\s*=\s*"(REPLACE_WITH_KV_NAMESPACE_ID|[0-9a-f]{32})"/);
  assert.match(tomlSection("vars"), new RegExp(`^WINDOW_DAYS\\s*=\\s*"${DEFAULT_WINDOW_DAYS}"`, "m"));
  assert.match(tomlSection("vars"), /^FIXTURES_ICS\s*=\s*"off"/m, "fixtur.es ships switched off");
  assert.match(tomlSection("cache"), /^enabled\s*=\s*true/m);
  assert.match(tomlSection("observability"), /^enabled\s*=\s*false/m, "no request logs: they would keep club ids and IPs");
  assert.doesNotMatch(toml, /^\[secrets\]/m, "a Worker without secrets must still deploy");
  assert.doesNotMatch(toml, /^\s*(ODDS_API_KEY|REFRESH_TOKEN)\s*=/m, "no secret in the file");
  assert.doesNotMatch(toml, /^\[(env|observability\.logs)/m);
});

test("every variable, secret and binding the code reads is explained in wrangler.toml and README.md", () => {
  const used = new Set();
  for (const [, text] of sources) for (const match of text.matchAll(/\benv\??\.([A-Z][A-Z_]+)\b/g)) used.add(match[1]);
  assert.deepEqual([...used].sort(), ["FIXTURES", "FIXTURES_ICS", "ODDS_API_AUTH", "ODDS_API_KEY", "REFRESH_TOKEN", "WINDOW_DAYS"]);
  for (const name of used) {
    assert.ok(readme.includes(name), `README.md does not mention ${name}`);
    assert.ok(toml.includes(name), `wrangler.toml does not mention ${name}`);
  }
  assert.match(toml, /wrangler@4 secret put <NAME>/);
  assert.match(readme, /secret put ODDS_API_KEY/);
  assert.match(readme, /secret put REFRESH_TOKEN/);
});

test("README.md names the same URLs, sports, files and agent as the code", () => {
  assert.match(ODDS_API_BASE, /^https:\/\/api\.the-odds-api\.com\/v4\/sports$/);
  assert.ok(readme.includes("/v4/sports/<sport>/events?apiKey=...&dateFormat=iso"));
  for (const sport of ODDS_SPORTS) assert.ok(readme.includes(sport.key), sport.key);
  assert.equal(ICS_BASE, "https://ics.fixtur.es/v2/league");
  assert.ok(readme.includes(`${ICS_BASE}/<name>.ics`));
  for (const file of ICS_FILES) assert.ok(readme.includes(file.key), file.key);
  assert.equal(USER_AGENT, "match-fixtures-worker/1.0");
  assert.ok(readme.includes(`User-Agent: ${USER_AGENT}`));
  assert.equal(STATE_KEY, "state:v1");
  assert.ok(readme.includes("`state:v1`"));
});

test("README.md states the numbers of the code", () => {
  assert.equal(DEFAULT_WINDOW_DAYS, 45);
  assert.match(readme, /keeps the next 45 days/);
  assert.equal(STATE_TTL_SECONDS, 14 * 24 * 3600);
  assert.match(readme, /expires 14 days after its last write/);
  assert.equal(CARRY_OVER_SECONDS, 3 * 24 * 3600);
  assert.match(readme, /last\s+good fetch is at most 3 days old/);
  assert.equal(VALIDATOR_MAX_AGE_SECONDS, 20 * 3600);
  assert.match(readme, /at least every 20\s+hours/);
  assert.equal(MAX_ODDS_BODY_BYTES, 256 * 1024);
  assert.equal(MAX_ICS_BODY_BYTES, 1536 * 1024);
  assert.match(readme, /over 256 KB \(Odds API\) or 1\.5 MB \(fixtur\.es\) is refused/);
  assert.equal(MAX_UNMATCHED, 50);
  assert.match(readme, /at most 50/);
  assert.equal(MIN_PREFIX_LENGTH, 4);
  assert.match(readme, /4\+ characters/);
  assert.match(readme, /public, max-age=300/);
  assert.match(readme, /Retry-After`?: 900|`Retry-After: 900`/);
  assert.match(readme, /8 calls a day/);
});

test("README.md commands exist: npm scripts and files it refers to", () => {
  for (const script of ["test", "keys", "keys:check", "deploy"]) assert.ok(pkg.scripts[script], script);
  assert.match(readme, /`npm test`/);
  assert.match(readme, /`npm run keys`/);
  assert.match(readme, /`npm run keys:check`/);
  for (const file of ["src/index.js", "src/refresh.js", "src/sources.js", "src/ics.js", "src/odds.js", "src/merge.js", "src/clubs.js", "src/club-keys.json",
    "src/state.js", "src/dates.js", "scripts/build-club-keys.mjs", "scripts/measure-cpu.mjs", "test/e2e.test.js", "test/cpu.test.js", "test/config.test.js"]) {
    assert.ok(readme.includes(file), `README.md does not mention ${file}`);
    assert.ok(existsSync(path(`../${file}`)), `${file} does not exist`);
  }
  assert.match(readme, /npx wrangler@4 kv namespace create FIXTURES/);
  assert.match(readme, /npx wrangler@4 deploy --dry-run --outdir/);
  assert.match(readme, /4\.69\.0/, "the [cache] block needs wrangler 4.69.0 or newer");
  assert.match(toml, /4\.69\.0/);
});

test("nothing in README.md or wrangler.toml looks like a real secret, e-mail of the owner or repository name", () => {
  for (const text of [readme, toml]) {
    // A KV namespace id is 32 hex characters and is allowed on its own `id = "..."` line (README step 2); nothing else is.
    assert.doesNotMatch(text.replace(/^\s*id\s*=\s*"[0-9a-f]{32}"\s*$/gim, ""), /[0-9a-f]{32}/i, "no 32-character key or id");
    assert.doesNotMatch(text, /onurercan|pofuduk|weathertalking/i);
  }
});
