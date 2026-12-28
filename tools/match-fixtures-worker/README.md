# Match-day fixtures (Cloudflare Worker)

Feeds "Maç Günü" (see `MATCHDAY.md`): the app asks `GET /next?club=<clubId>` and gets the club's next match (teams,
competition, kick-off, venue name) as small JSON. The app never downloads a whole fixture feed.

A cron runs twice a day (06:10 and 18:10 UTC), reads the fixture sources, matches the team names to the 652 clubs of the
bundled catalog (`tools/club-catalog/out/clubs.json`; the Worker carries its folded names as `src/club-keys.json`, see
"Club keys" below), keeps the next 45 days, and stores one small JSON value in Workers KV. `/next` only reads that value.

## What it sees, what it stores
- A request is answered and forgotten. While answering, Cloudflare and the Worker see the caller's IP address and the club id
  in the URL; **the Worker logs and stores neither** (no cookies, no analytics, no CORS headers). Workers Logs are switched
  off in `wrangler.toml` because their request logs would keep the full URL, all headers and the IP for 7 days.
- Stored in KV: the one `state:v1` value (the merged matches, per-source status and counters, the ETag/Last-Modified of
  the fixtur.es files). Nothing about callers. It expires 14 days after its last write.
- The only outgoing requests are to the Odds API and (when switched on) fixtur.es, with the generic
  `User-Agent: match-fixtures-worker/1.0`. Cloudflare adds a `CF-Worker` header to every outgoing request; it names the
  zone that owns the Worker (for a workers.dev Worker presumably your workers.dev subdomain) and cannot be removed. If you do
  not want your name in it, pick a neutral workers.dev subdomain.
- Secrets (`ODDS_API_KEY`, `REFRESH_TOKEN`) are read only from the Worker's environment. They never appear in a response,
  in `/status`, in the stored state, in a log line or in an error message (errors are fixed phrases such as `HTTP 429`).

## Accounts you need
- Cloudflare (the free plan is enough, see the limits below).
- The Odds API, free "Starter" key: https://the-odds-api.com/ (500 credits a month; the `/events` calls used here cost 0).
- fixtur.es: **not yet**. No fixtur.es request is made until its operator has agreed in writing (see "fixtur.es").

## Setup (you; wrangler is run as `npx wrangler@4`, which needs Node 18+ and always resolves to a current wrangler)
1. **Log in**: `npx wrangler@4 login`. Check `npx wrangler@4 --version`: the `[cache]` block of `wrangler.toml` needs 4.69.0
   or newer.
2. **KV namespace**, in this folder:
   ```powershell
   npx wrangler@4 kv namespace create FIXTURES
   ```
   Done on 2026-12-22 for the owner's account: its `id` is in `wrangler.toml`. In another account, paste the `id` it prints
   there instead (this is the only edit the file needs; the id is not a secret). Alternative: delete the `id` line and let `wrangler deploy` create and write it in.
3. **Check the bundle** before the first deploy (writes files to a temp folder, deploys nothing):
   ```powershell
   npx wrangler@4 deploy --dry-run --outdir "$env:TEMP\match-fixtures-dist"
   ```
   It must finish without errors. This is what proves that the JSON import in `src/index.js`
   (`import clubKeys from "./club-keys.json" with { type: "json" }`) bundles and that every key of `wrangler.toml` is
   accepted. Before that, `npm test` must be green (it also fails when `src/club-keys.json` is out of date).
4. **Check the Odds API key** (do this yourself; the key goes into no file). The first call should list the four soccer keys
   below (it lists only sports that are in season, see the note), the second must answer `x-requests-last: 0` and `x-requests-remaining: 500` (the call is free):
   ```powershell
   $key = Read-Host "Odds API key"
   curl.exe -s "https://api.the-odds-api.com/v4/sports/?apiKey=$key" | Select-String -Pattern "soccer_turkey_super_league|soccer_uefa_champs_league|soccer_uefa_europa_league|soccer_uefa_europa_conference_league" -AllMatches | ForEach-Object { $_.Matches.Value } | Sort-Object -Unique
   curl.exe -s -D - -o NUL "https://api.the-odds-api.com/v4/sports/soccer_turkey_super_league/events?apiKey=$key&dateFormat=iso"
   ```
   A sport that is out of season may be missing from `/v4/sports` (`?all=true` lists all of them): that is not an error,
   `/events` still answers with an empty list. Optional: the vendor documents an `x-api-key` header as
   "extra privacy". If this call also works, the Worker can use it (`ODDS_API_AUTH = "header"` in `[vars]`):
   `curl.exe -s -D - -o NUL -H "x-api-key: $key" "https://api.the-odds-api.com/v4/sports/soccer_turkey_super_league/events?dateFormat=iso"`.
5. **Deploy**: `npx wrangler@4 deploy`. If it asks you to register a workers.dev subdomain (first deploy of a new account),
   choose a neutral name: it becomes part of the address in the apps and is visible to the Odds API in the `CF-Worker` header.
   Note the address it prints (`https://match-fixtures-worker.<your-subdomain>.workers.dev`). Deploy prints the startup
   time; it must stay well below 1 s.
6. **Store the secrets** (paste at the prompt; nothing is written to a file):
   ```powershell
   npx wrangler@4 secret put ODDS_API_KEY
   npx wrangler@4 secret put REFRESH_TOKEN
   ```
   `REFRESH_TOKEN` is optional but you want it for the first run: a deployed cron cannot be started by hand. Make one with
   `$b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); -join ($b | ForEach-Object { $_.ToString("x2") })`
   (Windows PowerShell and PowerShell 7) and keep it in your password manager.
7. **First run** (otherwise `/next` answers 503 until the next 06:10 or 18:10 UTC; a new cron can take 15 minutes to start):
   ```powershell
   $token = Read-Host "Refresh token"
   curl.exe -s -X POST -H "Authorization: Bearer $token" "https://<worker address>/refresh"
   ```
   It answers `{"ok":true}`. `{"ok":true,"status":"unconfigured"}` means no source is switched on (`ODDS_API_KEY` missing,
   mistyped or empty: nothing was fetched or written). `{"error":"refresh failed","detail":"every enabled source failed ...
   (oddsApi: HTTP 401 (...))"}` means every source failed and says why (`/status` stays empty after a first failed run, because
   nothing is written then); any other `refresh failed` is a KV problem. A Cloudflare **error 1102** page instead of JSON
   means the run exceeded the 10 ms CPU limit (see "Cost and limits"): try once more, then consider Workers Paid. Without
   `REFRESH_TOKEN` the address does not exist (404). Anyone with the token can start runs, one KV write each (1,000 a day on
   the free plan): keep it secret, and replace it (`secret put REFRESH_TOKEN`) if it ever leaks.
8. **Check**:
   - `https://<worker address>/status` shows when the state was written (`generatedAt`, `ageMinutes`), the `windowDays`, how
     many `matches` it holds, how many fixtures were `dropped` (neither team in the catalog), the `unmatched` team names (see
     below) and per source (`oddsApi`, `fixturEs`) `enabled`, `ok`, `fetchedAt`, `count`, `skipped`, `error`. KV is eventually
     consistent: right after the first write, some locations answer `no data yet` for about a minute.
   - `https://<worker address>/next?club=Q6601875` (Fenerbahçe). Many clubs will legitimately answer `"match":null`: the Odds
     API lists roughly the current round only, and has no Turkish Cup.
   - Cache: the second identical `/next` request should carry `Cf-Cache-Status: HIT`
     (`curl.exe -s -D - -o NUL "https://<worker address>/next?club=Q6601875"`).
   - Test the iOS and Android apps against the real workers.dev address. All `*.workers.dev` traffic passes Cloudflare's
     Browser Integrity Check, which can answer error 1010 to clients with a default library User-Agent; if that happens,
     send a descriptive User-Agent from the app.

## What the apps get
`GET /next?club=<id>`: `id` must be a club id of the bundled catalog (Wikidata `Q...` or `manual:<slug>`), and the query must be
exactly that one parameter (no spaces, no extra or repeated parameter: each other spelling would be a cache key of its own),
else `400 {"error":"unknown club"}`. Answer, exactly the contract of `MATCHDAY.md` (every key always present):
`{"club","generatedAt","match": null | {"id","competition","uefa","home","away","kickoffUtc","dateOnly","venueName","venueLat","venueLon"}}`.
`venueLat`/`venueLon` are always `null` (the app takes the stadium from its catalog). `kickoffUtc` and `dateOnly`: exactly
one is set; a date-only match means the time is not known. The match is the club's first one that is not finished and
still relevant: a timed one until 3 hours after its kick-off, a date-only one through its UTC day (the app calls a date-only
match passed at the stadium's local midnight, which is never later than the end of the UTC day for grounds at UTC or east of
it, so the club's following match is not hidden). Two sources listing one match (same two clubs, in either home/away order,
within 36 hours; an unresolved spelling is matched through its opponent when the competition is the same) are stored once,
the timed one winning, a club id one source could not resolve taken from the other; two
fixtures of one source are never merged. A fixture whose two sides resolve to the same club is dropped. Names with a lone
surrogate are answered with U+FFFD (Swift's `JSONDecoder` refuses the escape).

| Answer | When |
|---|---|
| 200, `Cache-Control: public, max-age=300` | state present (`match` may be `null`) |
| 400 `{"error":"unknown club"}` | missing, empty or unknown club |
| 503 `{"error":"no data yet"}`, `Retry-After: 900` | no state yet, or an unreadable one |
| 500 `{"error":"temporarily unavailable"}` | KV failed (no detail is sent) |
| 404 / 405 (`Allow: GET, HEAD`) | other paths / methods |
| `POST /refresh` | 200 `{"ok":true}`, 500 `{"error":"refresh failed"}`, 401 for a wrong token; 404 unless `REFRESH_TOKEN` is set |

`HEAD` works like `GET` without a body. `GET /status` is for you (no secrets, no club ids, no per-request data).
Every answer is `application/json; charset=utf-8`; everything except a good `/next` is `Cache-Control: no-store`.
The app must treat 1010/1027/5xx/timeouts as "no match known" and degrade quietly.

## Sources
- **The Odds API** (on as soon as `ODDS_API_KEY` is set). `GET /v4/sports/<sport>/events?apiKey=...&dateFormat=iso` for
  `soccer_turkey_super_league` (Süper Lig), `soccer_uefa_champs_league`, `soccer_uefa_europa_league`,
  `soccer_uefa_europa_conference_league`, one after the other. No venue, no score, no Turkish Cup. A start at exactly
  00:00:00 UTC is treated as "time not known" (date only). Names are spelled sometimes with and sometimes without
  diacritics (`Gazişehir Gaziantep`, `Kasimpasa SK`): the club matching folds both.
- **fixtur.es** (off). League ICS files `superlig`, `turkish-cup`, `champions-league`, `europa-league`,
  `uefa-conference-league` under `https://ics.fixtur.es/v2/league/<name>.ics`, UTC times, conditional GET.
- **By hand** (`src/hand-kept.js`): the Turkish Cup and the Süper Kupa, which the Odds API does not list. Rows are typed from the
  programme the federation (tff.org) publishes, round by round, in Turkish time; `/next` looks at them beside the stored matches,
  so a change is live with `npx wrangler@4 deploy` and `/status` does not count them. A match that is moved must be moved here too.

### Settings
| Name | Where | Meaning |
|---|---|---|
| `ODDS_API_KEY` | secret | the Odds API key; without it the Odds API source is off |
| `REFRESH_TOKEN` | secret, optional | enables `POST /refresh` (the way to run a refresh by hand) |
| `FIXTURES_ICS` | `[vars]`, `"off"` | `"on"` switches fixtur.es on (only after written permission) |
| `WINDOW_DAYS` | `[vars]`, `"45"` | days ahead that are kept, an integer 1...120, anything else means 45 |
| `ODDS_API_AUTH` | `[vars]`, not set | `"header"` sends the Odds API key as `x-api-key` instead of in the URL |
| `FIXTURES` | KV binding | the namespace that holds `state:v1` |

### fixtur.es: the switch
Do not turn it on before the operator (De Agendamakers B.V., info@agendamakers.nl) has answered in writing; the site has no
terms page and no permission has been given yet. Draft of the request: the Worker fetches the 5 league files up to 2x a day
(`MATCHDAY.md` suggests up to 4x), for a free, ad-free, account-free app; only derived next-match data is served; the source
is credited; please announce changes. When permission exists: set `FIXTURES_ICS = "on"` in `[vars]` of `wrangler.toml` and run
`npx wrangler@4 deploy` (do not set it in the dashboard: the next deploy would overwrite it). `"off"` (or anything but `"on"`)
makes the Worker forget those fixtures at the next run. Take the Türkiye Kupası rows out of `src/hand-kept.js` in the same deploy (two sources for one match otherwise). Requests are sequential, with `If-None-Match` / `If-Modified-Since`
from the stored validators (a 304 reuses that file's previous fixtures), but a file is downloaded in full at least every 20
hours so that matches that came into the window are not missed. A response over 256 KB (Odds API) or 1.5 MB (fixtur.es) is refused, counted in bytes while it streams in (a real answer is about 6 KB and 100 KB). A redirect from the Odds API is an error and is not followed, so the key is never sent to another address; fixtur.es redirects are followed.

## Matching team names (`/status` "unmatched")
A team name is matched exactly as the app does (`ClubName.fold` + `ClubCatalog.lookup`): fold (Turkish case rules, accents,
punctuation, FK/SK/FC/A.Ş. dropped); exactly one club with that folded name or alias wins; two clubs on one name match
nothing; failing that, a folded name of 4+ characters that starts exactly one club's folded name or alias is used. A fixture
where neither team matches is dropped (`dropped` in `/status`); where one matches, it is kept with the other name left as is.
`/status` lists the names that matched nothing (distinct, sorted, at most 50). Most are clubs the catalog does not hold
(lower leagues, Russia): ignore those. To add a real alternative spelling of a catalog club: add `addAliases` to a patch of
that club in `tools/club-catalog/overrides.json`, run `node tools/club-catalog/build.mjs` (it also rewrites the generated
app files), run the platform catalog tests as `tools/club-catalog/README.md` says, run `npm run keys` in this folder (it rewrites
`src/club-keys.json`; `npm test` fails while that file is stale), and redeploy the Worker. Do not add bare words several clubs
share. The fixtures get the club's id at the next refresh (cron or `POST /refresh`), not at the deploy.
Apps that are already out do not know the new spelling and find the stadium by the team's name: add it to `LATE_SPELLINGS` in
`src/clubs.js` too, then `/next` sends them the club's catalog name instead.

### Club keys
Folding about 2,000 club names and aliases costs about 9 ms of CPU on a cold isolate, which is the whole 10 ms of Workers
Free. So the Worker does not fold the catalog at run time: `src/club-keys.json` holds every folded name once
(`{version, ids, exact: {foldedName: [clubIds]}}`), made from `tools/club-catalog/out/clubs.json` by
`scripts/build-club-keys.mjs` (`npm run keys`; `npm run keys:check` only compares). Only the team names of the
fixtures are folded at run time (about 130 per run). `test/club-keys.test.js` keeps the file equal to what the catalog and
`fold` give and the index over it identical to the index over the catalog.

## Cost and limits (Cloudflare free plan)
- **Odds API budget**: cron twice a day x 4 sports = 8 calls a day. `/events` is free (0 credits); after every response the
  Worker reads `x-requests-last`, and if it is present and not `0` it stops all further Odds calls of that run and records
  `x-requests-last was not 0` as the source's error, so a change on the vendor's side costs at most one credit per run.
  Check `x-requests-remaining` now and then in the vendor's dashboard (it should stay at 500).
- **Requests**: 100,000 a day for the whole account (a cache hit counts too), KV reads 100,000 a day, KV writes 1,000 a day
  (this Worker writes twice a day). At most 5 cron triggers on the free plan; the rain-map trigger uses one.
- **CPU: 10 ms per invocation on the free plan**, for requests and cron runs alike (waiting for `fetch` and KV is free).
  A Worker has no CPU clock to read, so these are Node numbers (`test/cpu.test.js`, `node scripts/measure-cpu.mjs <scenario>`:
  a fresh process per run, wall time of the synchronous work), measured on the dev laptop; a cold isolate may differ. The
  table shows the range over several runs, not the best one (a second check of the Odds-only cron gave 7.3, 8.2, 8.6, 12.5 and
  12.5 ms: two of five over the limit). Check the real figure after the first deploy under Worker > Metrics > CPU time
  (P50 / P99).

  | What | Cold | Warm | Fits 10 ms? |
  |---|---|---|---|
  | club index (precomputed keys) + 3 lookups | 0.7-1.5 ms | | yes |
  | `GET /next`, state of 70 matches (32 KiB) | 1.4-2.8 ms | 0.5 ms | yes |
  | `GET /next`, state of 320 matches (143 KiB) | 1.8-2.9 ms | 0.9 ms | yes |
  | cron, Odds API only (4 sports x 18 events), first run | 6.8-12.5 ms | 2.5 ms | borderline (median 8.6) |
  | the same, a later run (reads the state in KV) | 7.5-10.3 ms | 3 ms | borderline (75-100% of the limit) |
  | cron, Odds API + 5 fixtur.es files (2,572 events, 0.8 MB) | 50-75 ms | 30-38 ms | **no** (5-7 times the limit) |

  The cron runs twice a day, so every run is cold. With only the Odds API (the shipped setting) it is at the limit, not
  safely under it: if the dashboard shows `Exceeded CPU limit` for the cron (a failed run: the old state stays, and the next
  run tries again), the options are Workers Paid (5 USD a month, 30 s CPU) or fewer sports per run. **Switching fixtur.es on needs Workers Paid**: one cold season file of 500 events costs about 10 ms
  (parse, resolve, merge), and no change of the code brings five files under 10 ms. Two things already keep the Odds API run
  small: the club names are precomputed (see "Club keys"; that step was 9 ms) and each fixture time is parsed once per run.
  `/next` never builds anything: it checks the club id against a set, parses the state and picks a match.
- A deploy starts with a cold edge cache (Workers Cache is per version).
- If the free daily limit is ever hit, Cloudflare answers error 1027; the app must cope.

## When something fails
- Failure is per unit (one Odds sport or one fixtur.es file). A unit that fails keeps its previous fixtures while its last
  good fetch is at most 3 days old, then drops them. The other units are replaced as usual. An answer with an empty list is
  a good answer (end of season, winter break), not a failure.
- If every enabled source failed and nothing can be carried over, the run **throws** (a failed run under Worker > Settings >
  Trigger Events, last 100 runs) and the previous state is left untouched, however old: `/next` keeps answering from it
  until it expires after 14 days. If there is no previous state, `/next` answers 503.
- No source enabled (no `ODDS_API_KEY`, `FIXTURES_ICS` off): the run logs one fixed line, writes nothing and succeeds.
- `HTTP 401` from the Odds API means a wrong key or no credits left (the vendor uses one status for both); `429` means
  throttled; `422` would be a request bug.
- Not retried inside a run: the next cron is hours away.
- **How to see it**: `/status` shows `generatedAt` / `ageMinutes` (more than about 780 means the cron has been failing for a
  run or two) and per source `ok` and `error`. The cause of a run that threw (nothing written) is under Worker > Settings >
  Trigger Events or live in `npx wrangler@4 tail`; `POST /refresh` shows it in `detail`. There is no alert: look now and then.
- **Reset**: a corrupt or foreign value is replaced by the next run on its own (`/next` answers 503 until then). To delete the
  value by hand: `npx wrangler@4 kv key delete "state:v1" --binding FIXTURES --remote`, then `POST /refresh`.
- Known limits of the merge: both sources must agree within 36 hours (a postponement known to only one source can leave the
  first source's old time in front); two matches of one club within 36 hours against opponents the catalog does not know are
  kept apart only if their competition labels differ; a fixture with neither team in the catalog is dropped; more than two
  sources are not supported.

## Files
`src/index.js` (routes, `scheduled`), `src/refresh.js` (one run), `src/sources.js` (the two fetchers), `src/ics.js` and
`src/odds.js` (parsers), `src/merge.js` (window, merge, choice of the next match), `src/clubs.js` (name folding, club index),
`src/club-keys.json` (generated, see "Club keys"), `src/state.js` (the KV value), `src/hand-kept.js` (cup matches typed in), `src/dates.js` (UTC date helpers).
`scripts/build-club-keys.mjs` writes the keys file, `scripts/measure-cpu.mjs` measures CPU. Tests: `test/*.test.js`.

## Tests
`npm test` (Node 22, no dependencies, no network, no accounts: the clock, `fetch` and KV are injected; about 250 tests, 6 s).
- `test/e2e.test.js` runs the real default export (`scheduled` and `fetch`) with the real parsers and the real catalog over
  synthetic fixtur.es-style ICS files and Odds API style JSON, a fake KV, a fake network and a frozen clock (2026-12-18):
  first run, 304s, failures and carry-over, the same match spelled differently by both sources, secrets nowhere.
- `test/golden/next-<name>.json` are the exact `/next` answers of that run (pretty printed). The Swift and Kotlin
  `NextMatchResponse` decoders are tested against these files, so they are the contract. A normal run compares;
  `$env:UPDATE_GOLDEN = "1"; npm test` rewrites them (read the diff, then `Remove-Item Env:UPDATE_GOLDEN`). The Android repo
  keeps a copy: `npm run golden:sync` copies them to `core\src\test\resources\matchday\golden\` of the Android repo (path in
  `scripts/sync-golden.mjs`; `npm run golden:check` only compares). `test/golden-sync.test.js` compares the real copy when that repository is on the
  machine (and skips otherwise), so a changed golden file fails this suite until it is synced and committed on both sides.
- `test/cpu.test.js` prints the CPU numbers above and fails when `/next` or the Odds API cron exceeds its budget (10 ms x
  `CPU_BUDGET_SCALE`, default 1.5 for a busy machine; set it to 1 for the strict check).
- `test/review-gaps.test.js` pins what a mutation review found unpinned (competition labels and `uefa` flags, error phrases,
  the all-failed rule, short months and `+05:30`, prefix anchoring, lone surrogates).
- `test/clubs.test.js` compares the Worker's name folding with `tools/club-catalog/build.mjs` for every name of the catalog, so
  a change to the fold rules must be made in all of Swift, Kotlin, `build.mjs` and `src/clubs.js`, then `npm run keys`.
- `test/config.test.js` keeps this README and `wrangler.toml` in line with the code (variable names, URLs, numbers).

## Known differences from the Swift/Kotlin parser
- ICS rows with a local time (no `Z`: floating, or with a `TZID`) are **skipped and counted**. The Swift/Kotlin parser also
  resolves known time zone ids; the Worker does not resolve zones (the fixtur.es feeds are UTC).
- A kick-off at exactly 00:00:00 UTC is a placeholder (date only) for every source, UEFA rows included, as in the apps.
- Odd input only, the same kind of accepted differences as in `MATCHDAY.md`: years before 1000 are refused (Swift/Kotlin accept
  1..9999); text is ordered by UTF-16 code unit (Swift: by Unicode scalar, which differs only beyond the Basic Multilingual
  Plane); trimming and upper-casing follow the Unicode tables of the JavaScript engine. The parser also counts an event it
  could not read in `skipped` (Swift drops it silently).

## Licences and notes
- **The Odds API** (terms last updated 31 Aug 2026; check again before release): storing the data and showing it in a free
  or commercial app is allowed, attribution is not required (a short "Fixtures: The Odds API" line is optional). Reselling or
  offering the data "through your own API, data feed or downloadable files" is not. This Worker is a small own API, but it
  serves only one derived next match per club, no odds, to your own free app: probably fine, but the text names "your own
  API". Send one e-mail to team@the-odds-api.com asking: (1) is this use acceptable, (2) does `/events` keep working for a free
  key whose 500 credits are used up, (3) how far ahead does `/events` list soccer events, (4) what is the free plan's rate
  limit, (5) what is the JSON body of 401/422/429 errors. The vendor sees the Worker's egress IP and the key, never an app
  user. Keep the key private.
- **fixtur.es**: see above, nothing is fetched without written permission.
- **Club data**: the catalog is generated from Wikidata (CC0) and checked by hand (`tools/club-catalog/README.md`).
- A match the sources do not list yet is simply `null`; it is not guessed.
