# Maç Günü (match-day weather) — design and status

Owner idea (2026-12-18): the user picks the football club they support; Pofuduk finds the club's next match, takes the weather at the stadium where it is played (kick-off hour if the time is known, otherwise the day), says a short Turkish comment, and lists the last 5 days of weather there. Both platforms, same behaviour (see `ios-android-parity`). Logic lives in `PofudukCore` / Android `core`; this file is the shared contract both ports follow.

## Decisions (owner, 2026-12-18)
- TheSportsDB Premium (9 USD/month) rejected; the free route was chosen instead. Nothing keyed ships in the app; the owner enters keys himself.
- Fixtures come from an owner-run Cloudflare Worker (cron, small KV copy of the next ~16 days, `GET /next?club=<id>`). The app never downloads whole feeds.
- Sources: **fixtur.es league ICS** (`https://ics.fixtur.es/v2/league/{superlig|turkish-cup|champions-league|europa-league|uefa-conference-league}.ics`; no key, UTC `DTSTART`) as primary, **only after written permission** from its operator (De Agendamakers B.V., info@agendamakers.nl; the site has no terms page). Meanwhile the licensed route: **The Odds API** free key (`/v4/sports/{key}/events`, 0 credits; keys `soccer_turkey_super_league`, `soccer_uefa_champs_league`, `soccer_uefa_europa_league`, `soccer_uefa_europa_conference_league`; no Turkish Cup), optionally **OddsPapi** for the cup. Not allowed: UEFA match API, ESPN, Fixture Download, SofaScore/FotMob (terms). TFF HTML and Sporx calendar only as cross-checks, after asking.
- Stadium coordinates: bundled club table generated once from Wikidata (CC0; `P115` → `P625`) and reviewed by hand; the fixture's own venue overrides it. Never query Wikidata/Nominatim from the app.
- Weather: Open-Meteo for the last 5 days (`past_days=5`, 5 daily rows D-5..D-1, label "analysis"); kick-off hour from the app's normal forecast (about 10 days); beyond the horizon say "henüz tahmin yok" (v1: no "typical weather"). Open-Meteo free terms hold only while the app has no ads/subscriptions.
- The chosen club is stored on the device only and cleared by "Verilerimi sil".

## Facts that shape the code (checked 2026-12-18)
- ICS rows: `SUMMARY:Home - Away` (finished ones add ` (2-1)`), `DTSTART:20261218T170000Z` (UTC), or date-only `DTSTART;VALUE=DATE:...`, or `T000000Z` midnight; `STATUS` is always CONFIRMED, so it says nothing. `LOCATION` exists only on UEFA rows.
- No source has a real "kick-off confirmed" flag. Rule: a time is **final** if it has a time of day and the match is within 10 days, or the match is a UEFA fixture; **provisional** if the time is more than 10 days away (template slots, e.g. rounds 17-19); **unknown** if date-only, midnight-UTC or missing → day comment, text "saat kesinleşmedi".
- Venue = home team's ground, never the favourite club's; Fenerbahçe–Galatasaray is Kadıköy only when Fenerbahçe is listed home. Neutral venues (Süper Kupa, finals) need the fixture venue or a manual override. Kick-off is converted in the stadium's IANA zone, not the phone's.
- Next 15 days contain no UEFA club match (winter break, resumes 19-21 Jan 2027); Süper Lig 18-21 Dec, Turkish Cup round 5 22-24 Dec.
- Team names differ per source (`Genclerbirligi`, English Odds API names, TFF upper-case legal names): matching goes through an alias table with Turkish folding (İ→i, I→ı, then ı→i ş→s ğ→g ç→c ö→o ü→u, drop FK/SK/FC/A.Ş.).

## Contract
`GET /next?club=<clubId>` → `{ "club": "Q6601875", "generatedAt": "2026-12-18T06:00:00Z", "match": null | { "id": "...", "competition": "Süper Lig", "uefa": false, "home": "Kasımpaşa", "away": "Fenerbahçe", "kickoffUtc": "2026-12-18T17:00:00Z" | null, "dateOnly": "2026-12-18" | null, "venueName": null | "…", "venueLat": null | 41.03, "venueLon": null | 28.97 } }`.
Core parses this plus the raw ICS (`FixtureFeedParser`, used by the Worker tests and demo mode) into `MatchFixture`.

## Work breakdown (tick when done, on both platforms)
- [x] 1. Core slice 1 (2026-12-18, both platforms, same behaviour, mirrored tests): `MatchFixture`, `NextMatchResponse`, `IcsFixtureParser`, `KickoffRule`, `ClubName.fold`, `ClubCatalog`, `VenueResolver`, `MatchDayHorizon`, `KickoffHours`. Behaviour notes: a floating ICS time (no `Z`, no `TZID`) is skipped, never guessed; a kick-off at exactly 00:00 UTC is a placeholder (unknown); `Fenerbahçe S.K.` folds like `Fenerbahçe`; two clubs on one folded name never resolve (nil); venue = fixture venue, else home club. Accepted differences (odd input only, probed 2026-12-18): JSON-parser leniency (duplicate keys, `01.5`, trailing comma), zone ids such as `EST` or `GMT+3` count on iOS only, tzdata versions (Havana, Casablanca), tie-break order of same-kick-off events with exotic characters, U+200B trimming.
- [x] 2. Club catalog (2026-12-18): `tools/club-catalog` (six regional shards in `data/`, `overrides.json`, dependency-free `build.mjs` + `build.test.mjs`, README) builds the shipped table: 652 clubs in 52 countries (Turkey 55 = Süper Lig, TFF 1/2/3; England/Scotland/Wales/N. Ireland 68; Ireland 6; the other top leagues of Europe plus every 2026-27 UEFA club), each with aliases, ground name, coordinates and time zone. Generated `FootballClubs.swift` / `FootballClubs.kt` embed the identical JSON and define `ClubCatalog.bundled`; mirrored `MatchDayCatalogDataTests`. Coordinates come from Wikidata (CC0), checked against Wikipedia, other-language wikis and OSM: the check found 9 wrong or stale grounds (Baník Ostrava, Gent, AGF, Araz, Daugavpils, Narva Trans, Pardubice, Kristiansund, Podbrezová) plus Pyunik, all fixed in `overrides.json` with reasons. Name matching was tried with 2,462 feed-style spellings (TFF upper case, Odds-API names, football-data short names); the gaps found are aliases now, the rest are listed as accepted in the README. Open: Eyüpspor, Daugavpils and Pyunik grounds once more before release; HamKam/Kongsvinger (play-off 21 Dec 2026) and Bucaspor 1928.
- [ ] 3. Worker (`tools/match-fixtures-worker`): cron fetch + merge + KV + `/next`, with `worker.test.js`; owner stores secrets and deploys.
- [ ] 4. `PastWeatherProvider` (Open-Meteo `past_days`), `MatchDayCommentary` (Turkish, spoken-text rules, foreign names), `MatchDayService`, preferences `favouriteClubId`.
- [ ] 5. Screens (iOS SwiftUI, Android Compose): club picker in settings, "Maç günü" card and screen, attribution (Apple Weather, Open-Meteo CC BY 4.0), demo mode, CI pictures.
- [ ] 6. Privacy: `PRIVACY.md`, `docs/gizlilik.html`, App Store privacy answers, Play data safety (new third-party host sees the IP and the club id).

## Owner actions
1. Ask fixtur.es for written permission (draft: Worker fetches the 5 league ICS up to 4×/day, free ad-free account-free app, only derived next-match data is served, source credited, ask for change notice). No fixtur.es code ships before a reply.
2. Register a free The Odds API key and store it as a Worker secret; check `/v4/sports` lists the Turkish league as active and `/events` costs 0 credits.
3. Optional: ask TFF whether a Worker may read the Süper Lig and Cup fixture pages for a free non-commercial app with attribution.

## Not in v1
"Typical weather for this date", club crests/logos (brand question), match questions in the voice parser (`Futbol maçı kaç kaç bitti?` stays UNKNOWN), live scores.
