# Pofuduk — Project Status

_Last updated: 2026-12-01_

## Environment
- Dev machine: Windows 11, no Xcode. Swift 6.4.2 → `PofudukCore` builds and tests here (`scripts\swift-core.cmd test`); console demo with live data via `.\scripts\pofuduk.cmd Ankara --ses` (Turkish voice "Microsoft Tolga").
- Repo `onurercan88/pofuduk` is **public** (since 2026-11-15; free CI). GitHub Actions (`macos-latest`, Xcode 26.6) builds and tests the app on every push except `.md`-only ones. It also takes screenshots and records the guided tour video (artifact `screenshots`).
- TestFlight: `.github/workflows/testflight.yml` (manual run) ✅ works. Membership active (individual), App ID `com.pofuduk.app`, App Store Connect app "Pofuduk: Konuşan Hava Durumu", secrets set. Archive is unsigned; export signs for App Store (no registered device needed). First build 0.1.0 (2) uploaded 2026-11-15.

## Phase checklist
### Phase 1 — Architecture ✅
- [x] PRD, ARCHITECTURE, ROADMAP, API_INTEGRATIONS, PRIVACY, DEVELOPMENT
- [x] Core models (weather, place, alerts, character, briefing) + provider protocols
- [x] Environment inspection

### Phase 2 — Visual MVP ✅ (visuals reviewed via CI screenshots + tour video)
- [x] `WeatherSummaryEngine` (thresholds, rain likely/possible, intensity from amounts only, wind, UV, swing, stale) — tested
- [x] `CharacterPersonalityEngine` (friendly/playful/calm, warnings first, serious mode, demo/stale disclosure) — tested
- [x] `SubtitleTrack` + `SentenceSegmenter` — tested
- [x] Demo data (`MockWeatherData`, always labelled "Örnek veri")
- [x] XcodeGen `project.yml`, App shell, DI container, coordinator
- [x] Character: cloud body, 11 moods, blink, speaking mouth, sunglasses/umbrella/scarf, weather effects, Reduce Motion
- [x] Home: header, hero temp, character, subtitle bubble with word highlight, play/pause/stop/replay, sound toggle, transcript, hourly, tomorrow, advice, MGM status, demo scenario picker, source footer
- [x] `SpeechService` (AVSpeechSynthesizer, one utterance per sentence, interruption pause)
- [x] App unit tests (6, HomeViewModel) + UI smoke test (1) — pass in CI on an iOS simulator
- [x] Compile on Xcode 26.6 (CI)
- [x] Visual review: CI saves screenshots of 6 scenarios in light mode and 3 in dark mode (artifact `screenshots`). Fixed the overlapping outlines in the cloud body and the scarf position.
- [x] Turkish TTS confirmed on the CI simulator: the highlighted word moves forward from the real `willSpeakRange` callbacks.
- [ ] Turkish speech listened to on a real device
- [ ] App icon artwork

### Phase 3 — Weather integration ✅
- [x] Provider terms checked (WeatherAPI: commercial OK on free; Open-Meteo: non-commercial only)
- [x] `HTTPClient` abstraction + URLSession implementation (works on iOS and Windows)
- [x] `OpenMeteoProvider` (WMO codes, local-time parsing, UV from the current hour) — fixture-tested; live call checked from Windows
- [x] `WeatherAPIProvider` (condition codes, rain/snow probability, astro times, key never logged) — fixture-tested
- [x] `WeatherProviderFallbackEngine` (WeatherAPI → Open-Meteo)
- [x] `CachedWeatherRepository` (30-min freshness, offline stale fallback ≤ 6 h, still flagged stale) + file cache
- [x] Keychain key store (DEBUG env-var seeding); app runs live by default, demo only via launch argument
- [x] Error UI (error mood, honest unavailable briefing, retry card); attribution + disclaimer footer
- [ ] Exact WeatherAPI disclaimer wording (check before release)
- [x] Simulator screenshot showing live Open-Meteo data (CI `live-light.png`)
- [ ] Polish: the subtitle sentence transition slides in from the bottom edge and briefly overlaps the progress dots; switch to a small offset + fade

### Phase 4 — Location ✅ (CI: builds, 12 VM + 1 UI tests pass; permission sheet screenshot reviewed)
- [x] `LocationResolver` policy: explain first, When In Use only, IP only on explicit opt-in, never silent fallback — tested
- [x] `LocationPreference` persisted (UserDefaults; only the user's choice, never GPS fixes)
- [x] Offline list of 81 provinces with Turkish-aware search; district/city search via MapKit (TR only)
- [x] `WeatherAPIIPLocationProvider` (approximate, offered only when a WeatherAPI key exists) — tested
- [x] `CoreLocationProvider`: one-shot ~1 km fix, reverse geocoding in Turkish, place time zone
- [x] Permission explanation sheet, denied/unavailable alternatives with a Settings link, picker, "Yaklaşık konum" badge
- [x] No weather is shown or spoken until a location exists (no hard-coded Istanbul in live mode)
- [x] Subtitle transition polish (small offset + fade)
- [x] Network: one retry on transport errors; failure reason shown in the retry card; transport error codes logged (no URLs)
- [ ] Live-data CI screenshot is best-effort: on 2026-11-14 the GitHub macOS runner could not reach api.open-meteo.com (app −1001 timeouts; host curl failed too). The app showed the correct honest error. Likely IP throttling of shared runners → another reason for WeatherAPI + backend proxy in production.
- [ ] Real-device test of the permission prompt, GPS fix and district search (not possible in CI)

### Phase 5 — Turkish voice & conversation ✅ (CI: 75 core, 16 VM, 1 UI tests pass; ask bar screenshot reviewed)
- [x] `WeatherQueryParser`: deterministic Turkish (dates, weekdays, weekend, day parts, "saat 17.00", provinces with case suffixes, topics) — tested
- [x] `WeatherIntentResolver` + `ConversationManager`: follow-ups inherit date/day part/city; 10-minute context; reset on location change — tested
- [x] `ForecastDateResolver`: weekend/weekday rules, midnight, other time zones, DST, provider coverage — tested
- [x] `WeatherAnswerEngine`: overview, temperature (day/part/hour), rain/timing, umbrella, wind, UV, basic clothing, going out; honest "no forecast yet" outside range; natural "Bu akşam / Bu sabah"
- [x] `WeatherQueryService` (asks about another province fetch that province's forecast)
- [x] `ConversationViewModel` + AskBar (suggestions, text, send); answers spoken via the same TTS + subtitle pipeline
- [x] Microphone: Speech framework tr-TR, permission asked on first tap, on-device recognition required where supported, server use disclosed, 10 s auto-stop, listening/thinking moods
- [ ] District-level questions ("Kaş'ta") fall back to the current place (the answer names the place); geocoding in questions comes in Phase 9
- [ ] Turkish voice selection UI and speech-rate setting → Phase 11 (settings)
- [ ] Real-device test of the microphone (simulator CI covers only the logic, using a stub recognizer)

### Phase 6 — Clothing recommendations ✅ (CI: 83 core, 17 VM, 1 UI tests pass; detail screen screenshot reviewed)
- [x] `ClothingRecommendationEngine`: deterministic, configurable `ClothingRules` (felt-temperature bands, layering spread, wind chill, active hours); uses actual temp, feels-like, wind/gusts, rain (likely vs possible; snow → boots), UV, and the morning/evening spread
- [x] Explains "why" (each reason tied to a data point); no hourly data → no advice
- [x] Added to the main briefing only when noteworthy (cold, hot, layers, chill, wind, likely rain); one sentence, no umbrella/UV repetition
- [x] Conversation "ne giysem?" uses the engine
- [x] Home card + detail screen (today/tomorrow, items, reasons, "Pofuduk anlatsın", non-medical disclaimer)
- [x] Tests: hot, cold, windy, rainy, large morning/evening difference, mild day not noteworthy, no data, tomorrow + briefing

### Phase 7 — Weather notifications ✅ (CI: 96 core, 20 VM, 1 UI tests pass)
- [x] `RainNotificationEngine`: rain/snow soon (user lead time + probability threshold), heavy rain (amounts only), thunderstorm, strong wind, tomorrow's temperature change, verified MGM warnings; 6 h trust horizon; never from stale forecasts; source in every message
- [x] Quiet hours (wrap midnight); only orange/red official warnings break through (time-sensitive)
- [x] Dedup via delivery log (delivered → never re-sent; pending → replaced by newer forecast)
- [x] Per-category preferences, lead time, threshold, quiet hours (settings screen via bell button)
- [x] Permission asked only when the user enables notifications; denied → explained + Settings link
- [x] `UNUserNotificationCenter` scheduling; `BGAppRefreshTask` best-effort refresh using the last coarsened place (no background location)
- [x] Demo data never schedules notifications
- [x] NOTIFICATIONS.md: local vs backend/APNs comparison; PRIVACY.md updated
- [ ] Real-device check of delivery and background refresh (can't be verified in simulator CI)
- [ ] Time-sensitive delivery needs the Time Sensitive Notifications entitlement (release setup)

### Phase 8 — Morning briefing "Pofuduk Günaydın" ✅ (CI: 105 core, 24 VM, 1 UI tests pass)
- [x] `MorningBriefingEngine`: greet once per day between the chosen time and noon; morning start temp → afternoon peak, rain by time of day (likely vs possible), wind, UV, clothing, MGM warnings first (serious tone), demo/stale disclosure
- [x] Settings: on/off, 07:00 / 07:30 / 08:00 / 08:30 / custom, speak automatically or text only, text-notification alternative, location shortcut (reached from the bell → "Pofuduk Günaydın")
- [x] Greeting when the app opens or returns from the background in the morning; sleepy-to-awake animation
- [x] Optional morning notification at the chosen time from the latest daily forecast (not sent if the forecast would be >18 h old at delivery; source + time stated; deduplicated; quiet hours don't apply because the user chose the time)
- [x] Demo data follows the container clock (deterministic tests)

### Phase 9 — Travel weather "Seyahat Hava Durumu" ✅ (CI: 113 core, 27 VM, 1 UI tests pass; travel screen not yet screenshotted)
- [x] `TravelWeatherSummaryEngine`: departure → return days (max 7) in the destination's time zone; comparison with origin ("İstanbul'dan biraz daha serin"); rain by time of day; wind; later days in one line each; packing advice from the clothing engine; "less certain" note from day +3; missing days stated; time-zone difference stated
- [x] `DestinationResolver`: offline province match + Apple geocoding (districts, cities abroad)
- [x] `TravelWeatherService` (origin failure doesn't block the destination), `TravelWeatherViewModel`, travel screen (search, dates, summary, daily rows, packing, "Pofuduk anlatsın"), home card
- [x] Conversation: "Yarın Bursa'ya gideceğim", "Hafta sonu Antalya'ya gitmek istiyorum", "İstanbul'dan Ankara'ya yolculuk" → travel answer; unknown destination → honest prompt
- [x] No route or road information is ever claimed (footnote on the screen)
- [ ] Saved trips (future feature per spec)

### Phase 10 — MGM official warnings ✅ code / ⛔ live data blocked on MGM permission (CI: 122 core, 32 VM, 1 UI tests pass)
- [x] Investigation: no documented/authorized MGM feed; legal notice requires prior permission; MeteoAlarm excludes Turkey (details in API_INTEGRATIONS.md, with a draft request to MGM)
- [x] `WeatherAlertMatcher` (active, ≥ yellow, province/district, sorted by severity) — tested: none, yellow, orange, red, expired, not yet valid, another province, district
- [x] `CAPWarningParser` (CAP 1.2, Turkish info preferred, awareness level / severity) — tested
- [x] `MGMMeteoAlarmParser` + `MGMWarningFeedParser` (JSON of MGM's warning map, per level and province; JSON or CAP picked automatically) — tested, **not enabled** (no permission; district names unknown; details in API_INTEGRATIONS.md)
- [x] `ConfiguredMGMWarningProvider` + `MGMAlertRepository`: off until an authorized feed URL is configured; a failure is "unavailable" with the official page (verified URL)
- [x] Banner (level text + distinct shape per level, validity, "+N"), detail screen (level, hazard, area, start/end, description, official source, "forecasts are never warnings" note), warning mode for any verified warning, warnings first in briefings, MGM notifications (Phase 7)
- [ ] **Blocked externally:** live warnings need written permission and a feed from MGM

### Phase 11 — Personality & personalization ✅ (CI: 126 core, 35 VM, 1 UI tests pass; settings screen not yet screenshotted)
- [x] `UserPreferences` (style: Samimi/Şakacı/Sakin, Kısa/Ayrıntılı, speech rate 0.8–1.25×, Turkish voice, subtitle size), stored on device only
- [x] Style/length change tone only; facts identical across styles; no humour during storms or orange/red warnings; short briefings keep current conditions, rain and strong wind — tested
- [x] Voice picker (installed tr-TR voices, best quality first; help text if none installed), speed slider, "Sesi dene"
- [x] Subtitle size (Dynamic Type styles, still scales with iOS text size) for the bubble and transcript
- [x] Settings screen (gear): Pofuduk, Ses, Altyazılar, Konum, Bildirimler, Pofuduk Günaydın, units (°C, km/sa), language (Türkçe), data sources, privacy, "Verilerimi sil" (confirmation; clears cache, location, notifications + log, morning, preferences, sound, conversation), Hakkında
- [x] Character reaction: tapping idle Pofuduk → happy (celebrating in playful style); tapping while speaking → pause/resume

### Phase 12 — Quality & release prep ✅ (CI: 130 core incl. 4 integration [+1 opt-in live], 36 VM + icon, 5 UI incl. accessibility audit — all pass)
- [x] Integration tests (provider → fallback → cache → briefing → subtitles; conversation over WeatherAPI; notifications + morning); opt-in live test (`POFUDUK_LIVE_TESTS=1`, passes from Windows)
- [x] UI tests: home controls, typed question → answer, settings, clothing + travel screens
- [x] Apple accessibility audit passes. It found and we fixed: accent contrast, the night theme with dark text, the demo badge, decorative text without Dynamic Type, and the clipped question field. Contrast is skipped only for content covered by the ask bar (logged).
- [x] Hero temperature scales with Dynamic Type; character animation 30 fps
- [x] Security, performance, error-handling and privacy reviews (RELEASE_CHECKLIST.md); `PrivacyInfo.xcprivacy`
- [x] App icon rendered from the character in CI (opaque 1024 px) and added to the asset catalog
- [x] README.md, RELEASE_CHECKLIST.md, APP_STORE_METADATA.md (Turkish metadata, keywords, privacy label, screenshot plan)
- [ ] Before release (see RELEASE_CHECKLIST.md): Open-Meteo confirmed 2026-12-02 that a free, ad-free release counts as non-commercial; Apple developer account/signing; real-device checks; MGM permission (optional; the app works with the official link meanwhile); WeatherAPI only with the backend proxy

### After Phase 12 (2026-11-15)
- [x] Windows console demo (`PofudukDemo` + `scripts\pofuduk.cmd`): live Open-Meteo briefing, clothing, notification plan, Q&A, `--ses` with Tolga
- [x] CI guided tour recording (`DemoTourUITests`, skipped in normal runs; step capped at 15 min, non-blocking)
- [x] Bug fixed: an answer asked while the briefing was speaking stayed at "hazırlanıyor" (AVSpeechSynthesizer drops utterances queued during `stopSpeaking`). Now `speak()` waits up to ~1 s for the stop to complete. Covered by fast `SpeechServiceTests` (real synthesizer; started and finished events). The tour video confirms it.
- [x] Reduce Motion / still renders freeze with open eyes
- [x] Docs: DEVICE_TESTING.md (iPhone test guide, TestFlight setup), Open-Meteo and MGM request drafts (API_INTEGRATIONS.md)
- [x] TestFlight upload (build 0.1.0 (2))
- [x] Real-iPhone test (3 internal testers via TestFlight; voice questions work)

### Device feedback (2026-11-19)
- [x] Cloudy weather showed the rainy character: look now = weather now (+ rain within 1 h); words keep the rest-of-day outlook (`outlookTheme`)
- [x] "Cloudy" while raining: Open-Meteo current precipitation amount overrides a dry weather code
- [x] 2026-12-04 "Yağmurlu" while it was not raining (Küçükçekmece, code 61 with 0.03 mm): a rain code with < 0.1 mm now shows drizzle at most (tests; not released, not committed yet). Apple's own "now" was not visible, so a wrong Apple label would not change.
- [x] 2026-12-04 Owner report: after a long idle Pofuduk asks "Neredesin?" or says "Konumunu bulamadım" although location is allowed; closing and re-opening fixes it. Code review, not reproduced: (a) `LocationResolver` tries the device fix a second time before "Konumunu bulamadım" (only when no last-known place within 12 h; tests; the watch shares it, so its failing foreground fetch can take up to 24 s); (b) `CoreLocationProvider.settledPermission()` waits up to 1.5 s for iOS to report the real permission before the explanation is shown (iPhone only; the watch still reads `device.permission` directly). Committed (`de7ee7d`, CI green) but not released; needs a device check after a long idle (CI only compiles).
- [x] Version 1.0.13 in `project.yml` (2026-12-04): holds the rain-label fix (`16b805d`) and the location fixes (`de7ee7d`); TestFlight build 33 (run 47334634960) processed and tried on a phone by the owner, then submitted to App Review the same day; approved and released automatically: on 2026-12-05 the App Store page shows 1.0.13 as released about 8 h earlier (the owner told me; confirmed on the public page). The location error still appeared on it (see the 2026-12-05 report below).
- [x] 2026-12-04 Owner report: a rain notice arrived ~1 h after the forecast time in its text ("saat 18:34 itibarıyla" is the forecast's retrieval time, not a delay: notices fire `lead` minutes before the rain). Real defect found: "Yaklaşık N dakika içinde" was fixed at planning time, so a notice firing later was off by the lead time. `RainNotificationEngine` now uses minutes only for a notice that goes out right away, otherwise "Saat 15.00 civarında" (as on Android; test). Not committed, not released.
- [x] 2026-12-05 Owner report (also on 1.0.13): with location allowed, the app showed "Konumunu bulamadım / Konum izni verilmedi" (no "Tekrar dene" on that sheet; reopening fixed it). Code review, not reproduced: (a) `CoreLocationProvider.failure(code:status:)`: Core Location's `denied` error counts as a refusal only if the authorization status really is denied/restricted, otherwise a failed fix (retried once, then "Tekrar dene"); (b) `HomeViewModel.sceneDidBecomeActive` retries the location when a failure sheet (denied / services off / no fix) is on screen, e.g. on return from iOS Settings, and the sheet goes away once a place is found. Tests added (CoreLocationProviderTests, HomeViewModelTests); app layer compiles only on CI. Not committed, not released; needs a device check.
- [x] 2026-12-05 Owner saw "Son bilinen konum · yenilemek için aşağı çek" on build 34 (the device fix failed, so the last place within 12 h is shown, by design; with a recent last place the resolver does not retry, so the badge stayed until he pulled down). `HomeViewModel` now tries the fix once more by itself: 3 s after such a load and when the app comes back to the foreground. A found place in the same district only drops the badge (no reload, speech is not interrupted); another place loads its forecast; a failed attempt changes nothing. Tests added (HomeViewModelTests); CI green (`60f615c`, run 47558612586). TestFlight build 35 (run 47561046582, `main` at `60f615c`) built and uploaded (workflow green), processed in App Store Connect ("Ready to Submit", internal group "Dahili Test", 2026-12-06). After the owner tried it on a phone, 1.0.14 (build 35) was sent to App Review on 2026-12-06 (What's New approved, in APP_STORE_METADATA.md; automatic release, no phased release, rating kept); status "Waiting for Review". Build 34 stays in TestFlight, unused.
- [x] Version 1.0.14 in `project.yml` (2026-12-05): 1.0.13 is live, so its version train is closed. Holds the notification wording fix (`df16424`) and the location failure fix (`2f76cda`, CI green). TestFlight build 34 (run 47505794183, `main` at `88928a8`) built and uploaded (workflow green), processed in App Store Connect ("Ready to Submit", internal group "Dahili Test", 2026-12-05); for a phone check after a long idle; not submitted to App Review.
- [x] Default speech ~7% faster
- [x] Time-of-day briefing: afternoon = rest of day, evening/night = tonight's low + tomorrow
- [x] Lip sync from the spoken word's letters (`LipSync`); storm = umbrella hat + nervous (not angry) face; windy = kite
- [x] Cross-check current conditions with Apple WeatherKit (capability enabled, entitlement, attribution, CI entitlement check) — see API_INTEGRATIONS.md
- [x] Verify on device that WeatherKit answers (owner: all good, 2026-11-19)
- [x] Refresh left the bubble at "hazırlanıyor" → refresh speaks; 4 s watchdog shows text if speech never starts
- [x] Tap reactions (glasses toss, umbrella twirl, hat flip, dance + giggle on a separate synthesizer)

### App Store 1.0 (started 2026-11-19)
- [x] Decisions: WeatherKit as primary forecast (licence blocker gone), GitHub Pages for privacy/support, Turkey only, version 1.0.0
- [x] `AppleWeatherProvider` + `AppleWeatherSnapshotBuilder` (tested); cross-check skipped when Apple is already the source
- [x] Privacy/support pages in `docs/` (GitHub Pages)
- [x] GitHub Pages live (https://onurercan88.github.io/pofuduk/), CI green (5201a7f), TestFlight 1.0.0 uploaded (run 44586219944)
- [ ] Device check of the WeatherKit forecast on 1.0.0 (not done before submission)
- [x] Store screenshots: `store-screenshots.yml` (iPhone 17 Pro Max, 1320×2868); chosen 6 in `store-screenshots/` (gitignored)
- [x] App Store Connect: description, keywords, promo text, URLs, review notes, subtitle, categories (Weather/Lifestyle), content rights, age rating 4+, free, Türkiye only, App Privacy "Data Not Collected" (published)
- [x] Screenshots attached (6.9" slot; required 6.1"/6.3" slot uses them scaled), copyright + review contact (owner), build 7 attached, age rating incl. new Shared Location/Dating questions, release: automatic after approval
- [x] Submitted for App Review 2026-11-19 (1.0.0 build 7) — "Waiting for Review"

### Device layout check (2026-11-20)
- [x] `device-matrix.yml`: 6 iPhone sizes × normal/XXXL/AX5; no crashes or faults; TestFlight build 7: 0 crashes
- [x] Fixed: page clipped on both edges on 375 pt iPhones (SE, mini); header/hero/clothing at accessibility text sizes; lightning flash showed a box on wide screens
- [x] 1.0.0 live in Türkiye (2026-11-20). 1.0.2 (build 9: layout fixes + no "yağış beklenmiyor" while precipitating now; replaced 1.0.1) approved 2026-11-23. 1.0.4 (build 11: location fix at launch, clearer MGM card, speech-friendly text, tone setting, better-voice hint; replaced 1.0.3) live 2026-11-24. 1.0.6 (build 13: location coarse fixes, shared request, last-known fallback; rain wording while already raining; umbrella answer follows hourly forecast; replaced 1.0.5) approved, Ready for Distribution (seen 2026-11-26). 1.0.7 (build 14: microphone crash/no-input fix) approved. 1.0.10 (build 17: missed-rain fix, rain answer while raining, no drizzle/no-rain contradiction; replaced 1.0.8) submitted for review 2026-11-30; approved (2026-12-02 Apple closed the 1.0.10 train: a 1.0.10 TestFlight upload was refused). `project.yml` is now 1.0.11.
- [x] Missed rain (2026-11-30): Open-Meteo second opinion for Apple forecasts, rain shown in wet windy hours, remaining mm told. iOS CI green; tried on TestFlight (user: no problems). Open-Meteo non-commercial confirmation: received 2026-12-02 (positive).
- [x] TestFlight 1.0.11 (build 19) uploaded 2026-12-02 (run 46844349555; first try as 1.0.10 was refused, train closed). Includes the missed-rain fix and the long-range screen (Open-Meteo source on). iOS CI on that commit: only `testHomeAccessibilityAudit` timed out (code identical to the green 6186b8b). **Build 20** (run 46866998294, `502b21c`, iOS CI green on `581059f`) adds the ECMWF snow source and the negative-rain-sum fix. **Build 21** (run 46891528131, `ff6ea4c`, iOS CI green) adds the GEFS–ECMWF model comparison; **Build 22** (run 46914185023, `cea27b9`, iOS CI green) names the days really compared ("2–3. gün" instead of "İlk üç gün" when today is partial). **Build 23** (run 46936278431, `0cf32c7`, iOS CI green on re-run) adds the humidity chart and the corrected note under the scenario agreement. **Build 24** (run 46964729124, `77dd6a6`, iOS CI green on re-run) adds the GEM and ICON comparison and the several-models text; device test pending. **Build 29** (run 47051978911, `40278e8`, iOS CI green; builds 25–28 came from another branch, the watch work) adds the shortened several-models text and each model's own run time in the header. **Build 30** (run 47068268795, `bfede53`, iOS CI green) is the release candidate: also the location of the fallback forecasts goes out with two decimals. Owner (2026-12-03): device test, licence texts (ECCC, DWD), App Store privacy answers and the release pages are OK; still to do: merge `release-docs` and push it with the release, submit in App Store Connect. Live GEFS/ECMWF run (Istanbul) agreed with the report text. Device test pending (Turkish voice, VoiceOver, large text, real report: snow, "iki modele dayanıyor", comparison sentences, ECMWF attribution).
- [x] Re-test 1.0.11 on device: Turkish voice, VoiceOver, large text, real long-range report (owner: OK, 2026-12-03)
- [x] 1.0.11 (build 30, not the watch build 31) submitted to App Review 2026-12-03 12:46 local, status "Waiting for Review"; releases automatically after approval. App Privacy label published the same day: Coarse Location (App Functionality, not linked, no tracking). Next: wait for review (up to 48 h); the watch branch joins `main` only after 1.0.11 is live.

## Apple Watch app (since 2026-12-02; in `main` since 2026-12-03, not released) — ARCHITECTURE.md "Apple Watch"
- [x] Design agreed 2026-12-02 (owner): companion watchOS 10+ app fed by the iPhone over WatchConnectivity. Changed 2026-12-03 (owner: "saat kendi çeksin"): the watch also fetches by itself when the iPhone's summary is not fresh (see the last items). Complication (WidgetKit) done (below).
- [x] `WatchGlance` + builder (`PofudukCore/Watch`): short sentence from the briefing engines, fresh/stale/expired rule, source credits, versioned JSON; 28 tests pass on Windows.
- [x] Code: `PofudukWatch/` (SwiftUI, shared `Pofuduk/Character`), `WatchSyncService` on the iPhone, `project.yml` target + `APP_BUNDLE_ID`, `ios.yml` job `watch` (build + screenshots of every state).
- [x] CI (2026-12-03, runs 46969146885, 46974144923): job `watch` green (builds, screenshots looked at: first screen, sentence, stale, expired, empty, sources, largest text); iPhone job `app` "Build and test" green with the embedded watch app (run 46969146885); run 46966629937's `app` job failed only because no macOS runner took it. The last commit (watch view only) had its `app` job still queued.
- [x] TestFlight (2026-12-03, owner approved the upload; run 47040516117, 1.0.11, branch build): archive + export (WeatherKit entitlement present) + upload succeeded with the embedded watch app. First try (run 47040123404) failed at archive: the watch is built for the device (arm64_32, 32-bit `Int`) and `GRIB2Decoder` compared an `Int` with `0xFFFF_FFFF`; fixed (UInt32, long-range tests pass) and CI job `watch` now also builds `generic/platform=watchOS`.
- [x] Complication (2026-12-03, owner approved the design: all four families, Apple Weather credit stays in the app): Core `WatchComplicationContent` + `WatchTimelinePlan` (17 tests; the rectangular line shows only the precipitation outlook, the range sentence was cut off there), widget extension `PofudukWatchWidget`, App Group `group.<APP_BUNDLE_ID>` shared with the watch app, `.backgroundTask(.watchConnectivity)`, DEBUG gallery screenshots in job `watch`. CI (runs 47043528053, 47044780073): `watch` (simulator + real-watch build, extension embedded, gallery screenshots looked at) and `core` green; the iPhone job `app` was still running when written (run 47040505805's `app` failed only on `testHomeAccessibilityAudit` "Audit failed to complete in time", a runner timeout, not a code error). **TestFlight (2026-12-03, owner approved):** App Group `group.com.pofuduk.app` registered and attached to the watch App ID (the API key cannot do this: export failed with "Authentication failed" in run 47047660677), widget App ID `com.pofuduk.app.watchkitapp.widget` registered with the group (done by hand in the developer portal); run 47050928046 archived, exported (WeatherKit and App Group verified in the signed IPA) and uploaded 1.0.11. **Not yet tried on a real watch** (faces, Smart Stack, how quickly it refreshes); App Store Connect processing not checked.
- [ ] Not done: check in App Store Connect that the build finished processing and that the watch App ID `com.pofuduk.app.watchkitapp` exists (created by the export, not seen by us); real watch test (does the legal link open, is the Apple mark image loaded, battery with the animated character); App Store Connect watch screenshots (needs the owner's OK); version/release is the owner's call.
- [x] Watch fetches by itself (2026-12-03; CI run 47061264164: `app`, `watch` incl. `arm64_32`, `core` all green; new state screenshots looked at, a spinner layout fix followed in f18d6f0, its `watch` job green, its `app` job still running when written; iPhone `app` job of the complication run 47044780073 passed on re-run, the earlier failures were different UI tests each time, so most likely flaky): Core `WatchOwnFetch` + `WatchFetchProblem` (11 tests); `PofudukWatch/WatchWeatherFetcher` (own When In Use location, same Apple Weather/Open-Meteo stack), `GlanceStore.refresh`, `.backgroundTask(.appRefresh)`; the three Apple files moved to `PofudukAppleShared/` (+ `LiveWeatherRepository`, now also used by the iPhone `DependencyContainer`); watch entitlement `com.apple.developer.weatherkit`, watch `NSLocationWhenInUseUsageDescription`; `testflight.yml` checks WeatherKit in the watch app; privacy docs updated (PRIVACY.md, `docs/gizlilik.html`). Design: notes `watch-standalone-proposal.md`.
- [x] TestFlight (2026-12-03, owner approved): WeatherKit capability added to the watch App ID `com.pofuduk.app.watchkitapp` in the developer portal (by hand); run 47073654387, 1.0.11 **build 31** from the branch: archive, export (WeatherKit and App Group present in the signed watch app) and upload succeeded. Build 30 came from `main` just before and lacks the watch; build 31 lacks `main`'s newer commits (long-range run times and text, 2-decimal fallback location) until `main` is merged into the branch — testers get the highest build number.
- [x] Hold lifted: the owner said 1.0.11 is published (App Store Connect, looked at later the same day, still showed iOS 1.0.11 "Waiting for Review", not live), so `main` was merged into this branch (merge commit 8dc259b, no conflicts; `main`'s public texts kept, the watch rows and paragraphs are still in `docs/gizlilik.html` and `PRIVACY.md`). CI run 47080849836 on the merged branch: `watch`, `core`, `app` all green. **In `main` (2026-12-03, owner: "main'e birleştir"):** fast-forward push `6a86507..8864e7b`; the watch texts in `docs/gizlilik.html` are now public, before a release has the watch. No TestFlight build has been made from the merged code yet; a new build from `main` carries the watch. Version **1.0.12** chosen by the owner (2026-12-03, "1.0.12"; 1.0.11 is the version still waiting for review in App Store Connect), `project.yml` bumped. **TestFlight (2026-12-03, owner approved):** run 47098589014, 1.0.12 **build 32** from `main` (04aa8ff): archive, export (entitlements verified) and upload succeeded; owner tried build 32 (2026-12-03): "çalışıyor" (not given: which parts, iPhone and/or watch); processing in App Store Connect not checked. What's New text (drafted in `APP_STORE_METADATA.md`, owner: "olduğu gibi kalsın, App Store Connect'e gir"), watch screenshots and the review submission: **1.0.11 is approved ("Ready for Distribution", build 30, seen in App Store Connect 2026-12-03).** The 1.0.12 page was then created ("Prepare for Submission", owner approved), the texts above entered and saved (checked after a reload), build 32 selected (Included Assets shows the Apple Watch). **Apple Watch screenshots uploaded (owner approved, 3 of 10, 416×496, checked after a reload):** first screen, summary with sources, "Eski veri" state, from the CI `apple` and `stale` scenarios (no "Örnek veri" badge; the iPhone store shots are demo data without the badge too). The built-in browser cannot pick files and blocks localhost, so the three PNGs went through a temporary branch `tmp-watch-store-shots` (fetched by the page, branch deleted afterwards). **App Privacy for the watch (2026-12-03, owner: "aynı kalsın"):** label unchanged (Coarse Location, App Functionality, not linked; same ~1 km 2-decimal coordinates to the same two services, nothing new); looked at in App Store Connect, nothing edited. The public privacy page's "Son güncelleme" was changed from 2 to 3 Aralık 2026 (owner OK), because the watch rows were added on 3 December. **Submitted to App Review (2026-12-03 ~23:30 local, owner: "Notu ekle ve gönder"):** 1.0.12 build 32, status "Waiting for Review" (Apple says up to 48 hours, e-mail when done); release automatic, no phased release, rating kept (same as 1.0.11); no extra questions at submit. An English Apple Watch note was appended to the App Review notes first. Tag `v1.0.12` (annotated) points at 04aa8ff, the source of build 32 (owner OK). Next: wait for the review. App Store privacy answers for the watch's own location/forecast are the owner's to review (the label is Coarse Location; the watch sends the same ~1 km coordinates).
- [x] Owner tried build 31 on a real watch (2026-12-03): "saat çalışıyor", the background refresh works too, and the complication (found under the face's complication slots, not as a face of its own) "gayet güzel görünüyor". Not given: how often the refresh runs, which faces and sizes were tried, whether the stale/"Güncel veri yok" states and the tap-to-open were seen.
- [ ] Not done: App Store Connect processing of build 31 not checked. Real watch test (still open unless the owner says it was checked): location prompt, WeatherKit on the watch, background refresh frequency, no iPhone nearby. Manual place from the iPhone is not mirrored.

## Long range — "Önümüzdeki Günlerde Hava Nasıl?" (since 2026-11-30; screen in `main`, not released) — LONG_RANGE_FORECAST.md
- [x] Stage 1: sources, terms and architecture checked and recorded
- [x] GEFS provider: complete-run check, own GRIB2 reader, 31 members (2 m, 850 hPa, precipitation, TMAX/TMIN), cache; ensemble statistics + plain technical report; 225 core tests pass (1 skipped, Windows)
- [x] First milestone: live Istanbul run (06Z, 31/31 members, 1984/1984 files); mean/spread checked against NCEP `geavg`/`gespr`
- [x] Publishing code: Turkey region job (`PofudukForecastJob`), `.github/workflows/forecast-data.yml`, `PublishedEnsembleProvider`; checked locally end to end (24 h)
- [x] Published data live: first manual run 2026-11-30 (34 min, 600 cells, 16 days, 0 failed files; iOS CI green); app-side read = direct NOAA report
- [x] Interpretation, scenario-agreement and plain Turkish summary engines (console only); 240 core tests pass (1 skipped, Windows); checked on published data for Istanbul, Erzurum, Antalya; iOS CI green (9d4ea49)
- [x] Terrain height correction (GEFS surface height + Open-Meteo/Copernicus place height, 6.5 °C/km): 247 core tests pass (1 skipped); 14 cities: mean difference to Open-Meteo 2.90 → 1.44 °C, airport observations 1.45 → 1.05 °C; Antalya still ~4 °C off (LONG_RANGE_FORECAST.md §4b)
- [x] `ef415cc` builds on iOS CI (run 46500647328) and in the Linux data job (run 46506507294)
- [x] Published data carries the model height: manual run 46580798560 (2026-12-01, 18Z, 34 min, 600 cells, 0 failed); Antalya report from the published data applies +4.4 °C
- [x] App screen (2026-12-01): home card, report, two charts, scenario agreement, details, sample data in demo mode, "Delete my data", attributions; 253 core tests pass (1 skipped, Windows). Two visual defects seen in CI screenshots (grey box behind the header character in dark mode, cut-off last chart date) fixed in `18ac41f`. UI audit on this screen runs without contrast (Apple's check flags high-contrast text; `ContrastTests` computes the colours, 5.4–12.6:1); chart marks and the system "Kapat" button excluded
- [x] UI tests on CI: run 46713329359 (`366e073`) **green**, core and app (53 passed, no audit findings or timeouts, one pass). The long-range audit has been flaky: on that screen, text-size findings on plain text are only logged (agreed 2026-12-01) and a UI test saves pictures at the largest text size. The card test's earlier "not hittable" cause is unconfirmed
- [x] Chart dates sit under their day (`f87aca6`), seen on the rain chart at normal size (run 46713329359). Details section looks right; sources section seen with sample data only (real attributions and licence notes never seen on screen)
- [ ] Largest text size (pictures of run 46713329359, details closed): sentences and headings wrap without clipping; **defects**: the sample-data badge text spills out of its capsule (`Badge`, also used on the home screen, not checked there), and chart date labels overlap, the first one shows as "…". Fixed in `db718d5`, **not yet seen**: `Badge` uses a rounded rectangle; the three charts stop growing their labels at `.xLarge`. The next CI run also saves pictures of: details at the largest size, the screen with real data (source and licence notes), home at the largest size and the clothing sheet on a cloudy dark day (possible grey box behind the character, unchecked)
- [x] Open-Meteo confirmed (owner, 2026-12-02): a free, ad-free app is non-commercial use. If free limits are hit, a paid plan is bought (ensemble needs Professional, ~99 €/month unverified; key needs a proxy).
- [ ] Before release: `docs/gizlilik.html` + `docs/destek.html` (Open-Meteo also gets the ~1 km coordinates for the forecast); try on a device (Copernicus notice checked against the PDF 2026-12-01; page drafts in RELEASE_CHECKLIST.md)
- [x] Scheduled runs: **cancelled 2026-12-01** (user decision). The 4-a-day cron and then the hourly one (`ceef18f`) never fired: no `schedule` run in the whole repository in about 30 hours, also not after renaming the file to `forecast-data.yml` (same workflow id 437406613; no GitHub Actions incident; similar unresolved reports on GitHub Community). `forecast-data.yml` is now started by hand only (how to restore the schedule is in its header). The published data is therefore stale (the last hand-started run, morning of 2026-12-01) and the long-range screen reads Open-Meteo (switch below); no GitHub Support request was sent
- [x] Plan B for the data (agreed 2026-12-01; LONG_RANGE_FORECAST.md 4f), all in `main`, iOS CI green: data older than 72 h is not shown (`maximumRunAge`, `tooOld`); Open-Meteo answer reader (`OpenMeteoEnsemble`, checked against real answers and, opt-in, live on 2026-12-01 and 2026-12-02), provider with the run time from the model's `meta.json`, service fallback (published data missing/old -> newer backup run; separate cache folder; out-of-coverage never rescued). `DependencyContainer.usesOpenMeteoBackup` is **on** (user decision 2026-12-01, after the scheduled publishing never ran), so with stale published data the report comes from Open-Meteo: snow comes from ECMWF (below), there is no 850 hPa air-mass sentence; the published GEFS files (with snow and 850 hPa) are used only while a hand-started data run is under 18 h old. Open-Meteo confirmed non-commercial use (above). Dropped for now: separate data repository with GitHub Pages and an external trigger (only if published data is wanted again)
- [x] Voice (stage 8): `LongRangeNarration` + `Briefing.followUps` + question topic `.longRange`; "Pofuduk anlatsın" button and "Detaylı hava analizini anlat." question; parts told one after another. In `main`, iOS CI green. Not listened to with a real Turkish voice yet (see LONG_RANGE_FORECAST.md 4d; device test of build 22 pending)
- [x] Snow, wind, pressure (agreed 2026-12-01; LONG_RANGE_FORECAST.md 4e): data layer, analysis, Turkish text, narration parts, report cards, wind and pressure charts, snow charts (share of snowy scenarios, depth), snowy sample (demo scenario `snowy`); checked against two real NOAA files (gep01 f024, gec00 f006 of 2026-12-01 12Z, Istanbul). In `main`, iOS CI green. Snow for the Open-Meteo path comes from ECMWF (next item); the published data lacks the new variables until the data job runs with the new code
- [x] Snow for the Open-Meteo path (2026-12-02, TestFlight builds 20 and later, iOS CI green): ECMWF IFS 0.25° ensemble (`OpenMeteoECMWF`, `usesOpenMeteoECMWF = true`) as a second request, daily snow statistics taken over by day where the windows match; real answer checked (Erzurum, 16 days, 51 members); Also fixed: tiny negative 6 h rain sums (−0.03 to −0.6 mm) made the whole report unreadable. Open: 06/18 UTC IFS runs may be shorter than 15 days (report then says "snow only to day N"); GEFS vs ECMWF snow depth differ ~2×; no observation check.
- [x] GEFS vs ECMWF comparison (2026-12-02, TestFlight builds 21 and 22, iOS CI green): ECMWF now also gives daily highs/lows; `ModelComparisonEngine` compares whole common days (highs by period: ≤2 °C agree, ≤4 differ, above that disagree; rain: one ≥60 % and the other <30 % = clash); sentences in the reliability section (and the spoken part) and in the "Model karşılaştırması" row of the details card. Renamed snow-only names to second-model names (`OpenMeteoECMWF`, `usesOpenMeteoECMWF`, cache folder `open-meteo-ecmwf`). Titles name the days really compared ("2–3. gün" when today is partial). 365 core tests pass (3 skipped, the opt-in live tests). Live run 2026-12-02 (Istanbul, 6 requests): highs within ±2 °C, no rain clash, text as expected. No observation check.
- [x] Humidity chart (2026-12-02, `0cf32c7`, iOS CI green on re-run 46933895493; first run 46924655322: `core` cancelled before it started, home audit "Contrast failed" on the date line, not seen again): data, daily means and the "humid/dry" sentence existed; new "Nem grafiği (%)" (median and 80 % band, no value for a partial day) via `LongRangeChartDay.humidity`; also the note under the scenario agreement no longer says other models aren't compared once they are (`agreementNote`); 367 core tests pass (3 skipped)
- [x] ICON / GEM and the models' consensus (2026-12-02, `77dd6a6`, iOS CI green on the re-run of run 46945644460; first attempt: two home-screen tests, accessibility audit timeout and the transcript sheet, failed once): `OpenMeteoComparisonModel` `.gem` (`cmc_gem_geps`, 21 members, 16 days) and `.icon` (`dwd_icon_global_eps_native`, 40 members, 7.5 days; the seamless and regridded names have no status file); the report compares each with the main model (`otherModels`, `otherComparisons`), the text names the models, says per period who agrees and whether all agree; credits and links for DWD and ECCC; switches `usesOpenMeteoGEM`/`usesOpenMeteoICON`; up to 12 requests per report; 391 core tests pass (4 skipped, live). Live check of all four models passed (2026-12-02, 12 requests: GEM compared 14 days, ICON 6, highs within 1.8 °C on average, a few rain clashes). Open: ECCC and DWD licence texts compared by the owner before release; the reliability text was shortened afterwards (about a third, also read aloud; local, iOS CI pending); privacy pages updated (on branch release-docs, not pushed)
- [x] Model run times (2026-12-03, `40278e8`, iOS CI green, run 47045556670; the shortened several-models text of `0e0f738` is green too): the long-range header lists every model's own run (name, members, local time, "eski" past 18 hours) through `LongRangeAnalysis.modelRuns`; core 393 tests pass

## Known limitations
- MGM: no authorized machine-readable source → the app shows "unavailable" + the official page (https://www.mgm.gov.tr/meteouyari/turkiye.aspx, verified).
- Licences: WeatherAPI terms were checked (commercial OK on the free plan). Open-Meteo's free API is non-commercial; Open-Meteo confirmed on 2026-12-02 that this free, ad-free app qualifies.
- Turkish TTS needs a tr-TR voice on the device or simulator. Without one, subtitles are shown instead.
- UI tests run slowly while the app is speaking (XCUITest waits for an idle app), so speech is covered by unit-level tests instead.
