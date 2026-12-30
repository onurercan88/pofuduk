# Club catalog (Maç Günü)

Builds the club table the apps ship: club names, aliases, colours and the ground (name, coordinates, time zone). The app never
asks Wikidata or Nominatim; it only reads this table (see `MATCHDAY.md`). Plain Node 18+, no dependencies.

```powershell
node tools\club-catalog\build.mjs                              # writes all outputs (Android repo: C:\Source\PofudukAndroid)
node tools\club-catalog\build.mjs --android D:\src\PofudukAndroid
node tools\club-catalog\build.mjs --check                      # writes nothing, exit 1 if a generated file is stale
cd tools\club-catalog; node --test                             # build.test.mjs
```

| File | What |
| --- | --- |
| `data/*.json` | Regional shards, the reviewed raw data: `{region, clubs:[{id, name, aliases, country, league, stadium:{name,lat,lon}, source, confidence, note}], unresolved}`. `id` is the club's Wikidata item. |
| `overrides.json` | Manual decisions that win over the shards (below). |
| `colors.json` | The clubs' colours for Pofuduk's scarf on the match-day screen (below). |
| `build.mjs` | Reads all of them, checks, writes the outputs. Exports its functions for the tests. |
| `out/clubs.json` | The shipped JSON `{"clubs":[{"id","name","aliases","colors"?,"stadium":{"name","aliases"?,"lat","lon","timezone"}}]}`, compact, no trailing newline. |
| `out/report.json` | Dropped aliases, merged duplicates, overrides applied, clubs without colours, clubs per country. |
| `PofudukCore/.../Data/FootballClubs.swift`, `<android>/core/.../data/FootballClubs.kt` | Generated. Both embed the identical JSON text (one club per source line) and define `ClubCatalog.bundled`. Never edit by hand; the next build overwrites them. |

Order: the clubs pinned in `overrides.json` (`pinFirst`: Fenerbahçe, Galatasaray, Beşiktaş, Trabzonspor), the other Turkish
clubs by folded name, then all others by folded name.

## What the build checks (it stops on any of these)
- Shard shape, text cleanliness (no control, format or private-use characters), ids (`Q123`, or `manual:<slug>` for manual clubs), latitude and longitude ranges.
- The ground lies inside a generous bounding box of its country (`COUNTRY_BOXES`; catches swapped or mistyped coordinates).
- One stadium name means one place: the same folded name may not be used for grounds more than 1 km apart (the app finds a stadium by name).
- **Name folding** is `ClubName.fold` re-implemented exactly (`ClubName.swift` / `ClubName.kt`). Two clubs may not share a folded name or alias. Two **names** that fold alike fail the build (rename one in `overrides.json`). A colliding **alias** is dropped, never a club: from every club whose name it is not, and printed and listed in `out/report.json`. An alias that folds to nothing is dropped; one that repeats its own club's key is just removed.
- A time zone for every club: `COUNTRY_TIMEZONES`, with `ZONE_RULES` for Spain (Canary Islands), Portugal (Azores, Madeira) and Kazakhstan (by ground), or the `timezone` set in an override. Every zone is validated with `Intl.DateTimeFormat`; a country without a zone fails.
- The same id in two shards is merged if it is the same country and the grounds are within 500 m (the first shard by file name wins the name, the other names become aliases); otherwise an error.

## overrides.json
Every entry needs a `reason`; an entry whose club is gone fails the build, so a stale override cannot hide.
- `patches`: `{id, set:{name, country, timezone, stadium:{name,lat,lon}}, addAliases, removeAliases, reason}`. A patch that only restates the shard (pins it against a later refresh) is reported as such.
- `manualClubs`: `{id:"manual:<slug>", name, aliases, country, stadium:{name,lat,lon}, timezone?, reason}`.
- `removeClubs`: `{id, reason}`.
- `stadiumNames`: `{names:{"<name in the shard>":"<shown name>"}, reason}`. The app says the ground aloud, so grounds in Turkey are shown by their Turkish name; the shard's name is shipped as `stadium.aliases` (UEFA fixtures use the English one). A name no club uses any more fails the build.
- `pinFirst`: `{ids:[...], reason}`.

## colors.json
`{"_about":"...", "colors":{"<club id>":{"colors":["#RRGGBB", ...], "source":"..."}}}`: one to three colours of a club, the main one first (the wool of the scarf, its stripes, its fringe). The build stops on an id no club has, a colour that is not `#RRGGBB`, more than three, a missing `source`, and two colours of one club that look alike (`colorDistance` under `MIN_COLOR_DISTANCE`: the stripes would not show). A club without an entry ships without `"colors"` and Pofuduk wears no scarf for it; `out/report.json` lists them. Colours are facts, not a crest or a kit: never add those. The match-fixtures Worker reads only ids, names and aliases, so a colour change needs no `npm run keys` and no deploy.

After editing the shards, overrides or colours: run the build, then `scripts\swift-core.cmd test --filter MatchDay` and, in the Android repo, `scripts\gradle.cmd :core:test --tests "*matchday*"`. The two platform tests (`MatchDayCatalogDataTests` / `MatchDayCatalogDataTest`) check the data again with the apps' own `fold`.

## Refreshing a shard from Wikidata
1. Take the club list of the league from the current season page on Wikipedia and the Wikidata item (`Q...`) behind each club article.
2. For each club read `P115` (home venue), then `P625` (coordinate location) of that stadium item. Public endpoints only, **one request at a time**, a descriptive `User-Agent`, back off on HTTP 429 / `Retry-After`. `wbgetentities` takes 50 ids per call and is gentler than SPARQL:
   `https://www.wikidata.org/w/api.php?action=wbgetentities&ids=Q6601875|Q495299&props=claims|labels&format=json`
3. `P115` is often stale or missing (clubs that moved, groundsharing, temporary grounds). Compare with the season page and the club's infobox; write the current ground, the stadium item's coordinates (5 decimals), and say in `note` where the ground came from; mark `confidence` (`high`, `medium`, `low`). Put anything that must survive the next refresh in `overrides.json`.
4. Write `data/<region>.json` in the shard shape (UTF-8, no BOM), run the build, read `out/report.json`.
5. Aliases: real alternative spellings only (feed names like `Genclerbirligi`, `Man City`). No bare nicknames or single words that other clubs share (`Real`, `United`, `City`); the build would drop them anyway.

## Licence
Wikidata's structured data is CC0 (public domain). Club names, stadium names and coordinates are facts taken from Wikidata and, where Wikidata was stale, from Wikipedia as facts (nothing is copied as prose; the `note` fields are our own wording). No crests or logos. The shipped table adds no ads or tracking. If a source needs an attribution line, put it in the app's data-sources screen.

## Open points before release
- Eyüpspor: Wikipedia prose disagrees with itself about the ground; the 2026-27 table, infobox and trwiki agree on Esenyurt (re-checked 2026-12-18, see its override). Look again just before release.
- Low-confidence grounds (see the `reason` in `overrides.json`): Daugavpils (OSM point only), Pyunik (sources conflict, season table used), EB/Streymur, AC Oulu, Qarabağ (club article and season table name different grounds, catalog keeps the club article), Atert Bissen (village centre).
- Known name-matching gaps, accepted: a bare `Paris` resolves to Paris FC, `FC Inter` to Inter Milan (Inter Turku), `Bohemians` to the Irish club, `Real Betis B` to Real Betis, and a single generic word that is the start of exactly one club (`Spartak`, `Red Star`, `Queen's Park`) resolves approximately to that club. Fixture feeds for the leagues we cover do not use these spellings.
- HamKam / Kongsvinger: only one plays in Eliteserien 2027 (play-off second leg 21 Dec 2026); remove the loser with a `removeClubs` entry.
- Bucaspor 1928 has no usable Wikidata item (item mix-up); add it as a manual club once a ground with coordinates is confirmed.
