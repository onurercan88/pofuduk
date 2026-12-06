# Pofuduk — API Integrations

Terms were checked on 2026-11-14 against the official pages. Check them again before release.

## Provider order (decided 2026-11-19 for the 1.0 release)
Apple Weather (WeatherKit) → WeatherAPI (only with a key, not shipped) → Open-Meteo (last fallback). WeatherKit removes the Open-Meteo licence blocker: commercial use is allowed and 500,000 calls/month are free.

Precipitation second opinion (2026-11-30): an Apple Weather forecast is also checked against Open-Meteo (~1 km coordinates, cached 15 min, 5 s timeout). Precipitation from either source counts for "now" and the next 24 hours; nothing else is taken. The Open-Meteo free-API terms (non-commercial) now apply to every refresh, not only to the fallback: revisit before adding ads or payments. No radar source is usable for Turkey (Apple next-hour rain not offered; RainViewer free tier is personal use only).

## WeatherAPI.com — optional (when a key is configured)
- Free plan: 100,000 calls/month, **3-day forecast**, hourly data included, alerts "Limited". **Commercial use is allowed** on Free ("free for commercial use").
- Attribution: Free users must credit WeatherAPI.com by name or logo. The app shows a "Powered by WeatherAPI.com" link in the footer.
- ⚠ Terms require showing end users a specific weather disclaimer. The app shows a generic Turkish disclaimer. **The exact required wording must be checked before release.**
- Adapter: `PofudukCore/Providers/WeatherAPIProvider.swift`. Uses `forecast.json?q=lat,lon&days=3&aqi=no&alerts=no`, maps condition codes to `WeatherCondition`, and uses max(chance_of_rain, chance_of_snow) as the precipitation probability.
- Key handling: never in source or binary. Read from the Keychain (`KeychainSecretStore`). In DEBUG builds the scheme environment variable `WEATHERAPI_KEY` is copied into the Keychain once. Production should route through the backend proxy (Phase "Further releases"), because a key inside a shipped app can be extracted.

## Open-Meteo — last fallback / development (console demo)
- The free API is **non-commercial only**. Apps "that have subscriptions or display advertisements" count as commercial. Limits: 600/min, 5,000/hour, 10,000/day, 300,000/month. Attribution: CC BY 4.0. The footer links to open-meteo.com.
- A free, ad-free release without in-app purchases very likely counts as non-commercial; confirm with info@open-meteo.com before submission. Once ads, subscriptions or a paid version are added: buy the "API Standard" plan (separate endpoint plus key) or self-host.
- Observed 2026-11-14: requests from GitHub's shared macOS runners timed out (−1001), while the same request from a home connection worked. Don't depend on Open-Meteo from shared or cloud IPs.
- `current=` has no `uv_index` → the current UV is taken from the current hour's hourly value.
- "Now" condition (`OpenMeteoProvider.currentCondition`): the measured `current.precipitation` (sum of the preceding 15 min) beats the weather code both ways. A dry code with ≥ 0.1 mm becomes drizzle (< 0.5) or rain; a rain code (61/63/80/81) with < 0.1 mm becomes drizzle at most (2026-12-04: code 61 with 0.03 mm showed "yağmurlu" while nothing fell). Heavy rain, storm and snow codes are never downgraded; an unknown amount leaves the code as is. The second-opinion merge uses this same value.
- Times are local ISO strings in the requested `timezone`. They are parsed with `LocalTimeParser` in the place's time zone, which handles DST correctly.

## Apple Weather (WeatherKit) — primary forecast + "now" cross-check
- Forecast: `AppleWeatherProvider` (app) asks for current + hourly + daily from local midnight for 7 days (coordinates rounded to 2 decimals) and converts to metric plain values; `AppleWeatherSnapshotBuilder` (Core, tested) maps them: condition via `AppleWeatherConditionMapper` (unknown → cloudy), chance 0–1 → %, daily rain total / max wind / max UV from that local day's hours, measured intensity ≥ 0.1 mm/h turns a dry "now" into drizzle/rain. Any WeatherKit error → `.network`, so the fallback engine moves on.
- Cross-check: only when the forecast came from a fallback provider. `CrossCheckedWeatherRepository` asks WeatherKit for current conditions only (`AppleWeatherConditionsProvider`) and skips snapshots already from Apple Weather.
- Merge (`CurrentConditionsReconciler`): precipitation reported by either source wins; a dry WeatherKit reading never removes provider precipitation; only a heavier kind replaces a lighter one; readings older than 30 min are ignored. Intensity >= 0.1 mm/h turns a dry Apple condition into drizzle/rain (>= 0.5).
- Best effort: 5 s timeout, failures ignored, skipped for demo and stale data, one call per ~1 km cell per 10 min. Free tier: 500,000 calls/month.
- Setup: WeatherKit enabled on App ID `com.pofuduk.app` (Capabilities + App Services, 2026-11-19); entitlement `com.apple.developer.weatherkit` via `project.yml`. The TestFlight workflow ad-hoc signs the unsigned archive with the entitlements file and fails if the exported IPA lacks it.
- Attribution (required): Apple Weather mark + legal link (`WeatherService.shared.attribution`) in the home footer whenever Apple data is used (forecast or cross-check); Settings › Veri kaynakları links the legal page.

## Fallback & cache
- `WeatherProviderFallbackEngine`: providers are tried in order (WeatherAPI → Open-Meteo). If all fail it reports the most informative error (rate limit or bad response before a network or missing-key error).
- `CachedWeatherRepository`: a cache entry younger than 30 minutes is returned without a network call. When every provider fails, a cached forecast up to 6 hours old is returned, still marked stale (the UI badge and the briefing say "güncel olmayabilir"). Older than that, the error is shown.
- Storage: JSON files in Caches/Weather (forecast + selected place only). SwiftData is reserved for user preferences and saved places, because a cache this simple doesn't need it.

## MGM (mgm.gov.tr) — official warnings
**Findings (2026-11-14):**
- Official warning page: https://www.mgm.gov.tr/meteouyari/turkiye.aspx (an HTML map; this is the app's fallback link).
- No documented public API, RSS or CAP feed for warnings. MEVBİS and "Ücretli Ürünler" are MGM's data sales channels.
- The legal notice (https://www.mgm.gov.tr/site/yasal-uyari.aspx) forbids copying or redistributing content "önceden izin alınmadan ve kaynak gösterilmeden" (without prior permission and without citing the source). So scraping is not an option.
- MeteoAlarm (EUMETNET, CC BY 4.0) does **not** include Turkey; the Turkey feed URLs return 404.
- Rechecked 2026-11-23: WeatherKit `weatherAlerts` sources are NWS, ECCC, SMN (Mexico) and MeteoAlarm, so no Turkish alerts; Apple's severe-weather country list doesn't name Turkey. The WMO alerting-authority entry for Türkiye has no CAP feed URL. The card text now says the app can't show MGM warnings yet (it read like a broken connection).

**Implementation:**
- `ConfiguredMGMWarningProvider` reads `MGMWarningFeedURL` from Info.plist (empty by default). When empty it returns `.unavailable` with the official page. A failed feed is also `.unavailable`, never "no warnings".
- `CAPWarningParser`: CAP 1.2 (the WMO standard). Turkish `<info>` is preferred; the MeteoAlarm-style `awareness_level` is used, else CAP severity (Moderate → yellow, Severe → orange, Extreme → red).
- `MGMMeteoAlarmParser` (2026-12-02): reads the JSON list MGM's own warning map is drawn from. The page (`meteouyari/turkiye.aspx`) calls `https://servis.mgm.gov.tr/web/meteoalarm/today` / `tomorrow` (alerts with `text`, `weather`, `towns` per level yellow/orange/red, `begin`/`end` UTC) and `meteoalarm/towns?id=<code>` (district page). One alert → one `OfficialWarning` per level and province. Town code = `900 + plate` + 2 digits (93401 = İstanbul). The list has no district names, so warnings are province-level (like MGM's own province map) until a name table exists; the `towns` response format has not been seen. `MGMWarningFeedParser` picks JSON or CAP from the first character, and `ConfiguredMGMWarningProvider` uses it.
- That service answered HTTP 500 to a plain GET (no browser headers) on 2026-12-02; no headers were faked. It is not a documented API, and the legal notice still applies, so the parser is **not enabled**: `MGMWarningFeedURL` stays empty.
- A document with no `<alert>` (CAP path) is "unavailable", not "no warnings"; an empty JSON list `[]` is "no warnings".
- `WeatherAlertMatcher`: active, yellow or higher, province matched ignoring Turkish letters, district-specific warnings only if the district matches.
- Forecasts are never turned into official warnings (no code path does this).

**To enable:** write to MGM (or buy through MEVBİS) asking for written permission to show official warnings in a mobile app, plus a machine-readable (CAP or the `meteoalarm` JSON above) feed and the access method it expects. Once permission is granted, set `MGMWarningFeedURL` in `project.yml` (`today` only so far; `tomorrow` would need a second URL).

Draft request (Turkish):
> Konu: Pofuduk mobil uygulamasında MGM meteorolojik uyarılarının gösterilmesi için izin talebi
> Sayın Yetkili, geliştirdiğimiz "Pofuduk" iOS hava durumu uygulamasında, kullanıcının bulunduğu il/ilçe için yayımlanan MGM meteorolojik uyarılarını (seviye, bölge, geçerlilik süresi, açıklama) kaynak göstererek ve resmi sayfanıza bağlantı vererek göstermek istiyoruz. Bu amaçla kullanılabilecek resmi, makine tarafından okunabilir bir veri kaynağı (tercihen CAP formatında) olup olmadığını ve kullanım koşullarını bildirmenizi rica ederiz. Özellikle meteouyari sayfanızın kullandığı servis.mgm.gov.tr/web/meteoalarm/today ve /tomorrow servislerinin uygulamamızda kullanılmasına izin verilip verilmediğini, verilirse erişim yöntemini de öğrenmek isteriz. Saygılarımızla.

## Long-range models (GEFS, ECMWF, ICON, GEM)
Access, licences and attribution: LONG_RANGE_FORECAST.md. Only NOAA GEFS is implemented (core library and console demo, not yet in the app).

Place height for the temperature correction: Open-Meteo elevation API (`/v1/elevation`, coordinates rounded to ~1 km, answer cached on device). Data: Copernicus DEM GLO-90. Checked 2026-11-30 on open-meteo.com (docs, terms, licence): attribution to **both** Copernicus and Open-Meteo is required, with a link wherever the data are shown (CC BY 4.0); the free API is non-commercial only, same limits as above; the pages state no caching restriction. Copernicus licence ("Licence for the use of the Copernicus WorldDEM™-90", read 2026-12-01 by a research subagent: https://dataspace.copernicus.eu/sites/default/files/media/files/2025-06/copernicus_contributing_mission_data_access_v2_cop_dem_licenses.pdf): adapted data need the art. 6(b) notice, plus the art. 6(c) disclaimer (translation allowed) and no implied endorsement; no commercial-use or caching ban was found (inference). Both texts are in `OpenMeteoElevationProvider` and shown in the app; compare them with the PDF once more before release.

## Geocoding
- Apple `CLGeocoder` / MapKit search (no key) for manual city and destination selection (Phase 4/9).

## Traffic times to nearby districts (research 2026-12-06, prototype on branch `claude/traffic-eta-prototype`, not released)
Idea (user feedback): from the current district show drive times with traffic to 3 near and 3 farther districts ("Küçükçekmece → Bakırköy yoğun, 45 dk"). Sources checked from official pages:
- **Apple MapKit `MKDirections.calculateETA`** (on device, no key, no server, free): the pages do **not** say the time carries live traffic (`MKRoute.expectedTravelTime` says "ideal conditions"); no free-flow time field; `departureDate` exists but its effect for cars is not stated; throttling per device (`MKError.loadingThrottled`), no numbers. Needs a phone test: the prototype asks three ways (no date, departure now, departure 03:00 next night) and shows the differences. iOS only.
- Apple Maps Server API `/v1/etas`: returns expected and static time, 25,000 calls/day per team, but needs a JWT signed with a private key, so it needs a server of ours (the key cannot ship in the app).
- Google Routes Compute Route Matrix (TRAFFIC_AWARE = Pro SKU): `duration` and `staticDuration` per element, 10 USD per 1,000 elements, 5,000 free/month; one refresh of 6 places = 6 elements (about 0.06 USD); no congestion-level field; Google advises a proxy for client calls, key restriction for Routes API from an app was not confirmed.
- TomTom Matrix Routing v2: Türkiye listed with real-time traffic, `trafficDelayInSeconds` gives the free-flow gap, 2,500 free requests/month (cell-based billing likely), commercial use of the free tier and key locking not stated. HERE: pricing pages could not be read. İBB open data: no documented real-time API (only a daily min/max traffic index, İstanbul only). Not checked: Waze, Yandex, KGM.
- Apple Developer Program License Agreement's Maps section was **not read**: check it before a release (no navigation / route optimisation).
- Privacy if shipped: only district-centre coordinates (not the GPS fix) need to go to the provider; add a row to PRIVACY.md, `docs/gizlilik.html` and the App Store answers. Android has no MapKit equivalent: a keyed provider behind a proxy (the "backend proxy" above) would be needed there.
- Prototype: Core `NearbyDestinations` (picks the near and far rings), `TrafficReading` (ratio to the night time → akıcı / hafif yoğun / yoğun; thresholds are guesses), `IstanbulDistricts` (39 hand-rounded centres; no all-Turkey district catalogue yet); app screen Settings › Trafik denemesi (`Pofuduk/Features/Traffic`).
- **Phone test, MapKit (2026-12-06, build 37, one measurement, Sunday 17:22, from Küçükçekmece, 6 routes):** the ETA with departure at 03:00 the next night was 4–25 min shorter than the one for now on every route (ratio 1.18–1.75, e.g. Bağcılar 28 vs 16 min, Sarıyer 49 vs 30 min), and "no departure date" equalled "departure now" on every route. So the Apple ETA depends on the time of day and `departureDate` works for cars: a night-time departure can stand in for "no traffic". Not established: whether "now" is live traffic or the typical profile of that hour, the weekday rush hour, and the comparison with the Apple Maps app. Short routes (6–9 km) already differ by 36–75 %, so the label thresholds (15 % / 40 %) probably need an absolute delay as well (for example at least +10 min for "yoğun"). One refresh of 6 places needs 12 ETA requests (now + night); the "departure now" request adds nothing.
- Picker faults seen in that test, fixed on the branch: the user's own district appeared as a destination (the GPS point was 3.9 km from the hand-rounded centre; it is now left out by name too), and the far ring took provinces 100–200 km away (Tekirdağ 1 h 50, Bursa 2 h 19; now at most 75 km, districts first, province centres only to fill up). Found while fixing: a straight-line ring picks places across the sea (Yalova, 60 km straight, about 2 h by road, hence districts first) and the Princes' Islands, which have no road (never picked). From the same GPS point the picker now gives Bağcılar, Başakşehir, Bahçelievler (near) and Sarıyer, Silivri, Tuzla (far). Outside İstanbul the far ring is mostly empty until a district catalogue exists.
