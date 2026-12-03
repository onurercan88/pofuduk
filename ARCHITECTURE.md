# Pofuduk — Architecture

## Overview
```
PofudukCore/          Swift Package: pure Foundation. Builds and tests on macOS, iOS AND Windows.
  Models/             Weather, place, alert, character, briefing models
  Protocols/          Provider/repository contracts
  Engines/            Business engines (deterministic, configurable thresholds)
  Speech/             Sentence segmentation + subtitle state machine (no AVFoundation)
  DateTime/           Turkish time/date formatting, forecast date resolution
  Mock/               Deterministic sample data — previews, tests, labelled demo mode only
  LongRange/          Ensemble long-range analysis (GRIB2, NOAA GEFS) — see LONG_RANGE_FORECAST.md
  Watch/              WatchGlance: the summary the Apple Watch shows (DTO, short Turkish sentence, freshness rule, source credits)
Pofuduk/              iOS app (SwiftUI, MVVM), generated Xcode project via XcodeGen (project.yml)
PofudukWatch/         Apple Watch app (watchOS 10+, companion embedded in the iPhone app); shares Pofuduk/Character
  App/                PofudukApp, AppCoordinator, DependencyContainer
  Core/Speech/        AVSpeechSynthesizer adapter (SpeechService)
  Data/Repositories/  Repository implementations (Demo now; WeatherAPI/Open-Meteo/MGM in Phase 3/10)
  Features/Home/      Home screen views + HomeViewModel
  Character/          Character rendering, accessories, weather effects (replaceable)
  DesignSystem/       Colours, gradients, typography, reusable components
backend/              (Later) ASP.NET Core Minimal API — optional, not required for MVP
```

## Key decisions
| Decision | Why |
|---|---|
| Domain logic lives in the `PofudukCore` SPM package | It is testable without a simulator, including on the Windows dev machine. It also keeps UI and logic apart. |
| Protocol names drop the `I` prefix (`WeatherProvider` = spec `IWeatherProvider`, likewise `WeatherRepository`, `LocationProvider`, `MGMWarningProvider`, `WeatherAlertRepository`) | Swift API design guidelines. |
| MVP character uses SwiftUI shapes + `TimelineView`/`Canvas` | No dependency, vector, supports Reduce Motion. |
| Future character assets: **Rive** preferred over Lottie | Rive has built-in state machines with inputs (mood, theme, speaking), which fits the interactive states. Lottie is linear timelines only. The swap point is `CharacterView(appearance:)`, which takes a `CharacterAppearance` value. |
| One `AVSpeechUtterance` per sentence | `didStart` gives exact sentence sync, `willSpeakRange` gives word highlight. Subtitles = the same strings → exact match. No timing estimates. |
| Engines use injected `Calendar`/`TimeZone`/`now` | Deterministic tests, and correct destination timezones. |
| Configurable thresholds (`WeatherThresholds`) | Interpretation can be tuned without touching the UI. |
| XcodeGen `project.yml` instead of committed `.pbxproj` | The project can be generated reproducibly, and the file is diff-friendly. |
| Swift 5 language mode for now | Lowers the risk of strict-concurrency errors that can't be verified on Windows. Move to Swift 6 once Mac CI exists. |

## Data flow (Home)
```
HomeViewModel ──► WeatherRepository.snapshot(for: Place) ──► WeatherSnapshot
      │                                                    (source, retrievedAt, expiresAt)
      ├──► WeatherSummaryEngine.analyze(snapshot, now) ──► WeatherAnalysis
      ├──► CharacterPersonalityEngine.briefing(analysis, style) ──► Briefing (sentences)
      │                                       └──► CharacterAppearance (mood + theme)
      └──► SpeechService.speak(sentences) ──callbacks──► SubtitleTrack (current sentence/word)
```

## Apple Watch (companion, decided 2026-12-02)
```
iPhone: WeatherSnapshot ──► WatchGlanceBuilder (same engines as the briefing) ──► WatchGlance (~1 KB JSON)
        ──► WatchSyncService: WCSession.updateApplicationContext (only the newest value is kept)
Watch:  WatchSessionReceiver ──► GlanceStore (UserDefaults) ──► RootView, freshness recomputed every minute
```
- The watch has **no weather request, location or WeatherKit of its own**: it shows what the iPhone last fetched, so both always agree and nothing new is collected. A standalone watch (own WeatherKit + location) was left for later.
- The iPhone sends after every successful live refresh and after a background refresh (which now also runs when the watch app is installed, even with notifications off). Demo data is never sent. "Verilerimi sil" sends a clear message.
- Freshness (`WatchGlance.freshness`): **fresh** until `expiresAt` (30 min); **stale** up to 6 h (shown with "Eski veri · 11.40 itibarıyla"); **expired** after 6 h or when the local day changes (no weather, "Güncel veri yok"). The 6 h limit is the iPhone cache's `maxStaleAge`.
- Attribution on the watch: Apple Weather mark + legal address (the iPhone passes WeatherKit's URLs, the watch has no entitlement), Open-Meteo "CC BY 4.0" when used, "Örnek veri" label. The only thing the watch loads itself is the Apple Weather mark image (Apple's server, as on the iPhone); if it cannot, the name is shown as text. No MGM warnings (switched off).
- Bundle IDs: iPhone `$(APP_BUNDLE_ID)`, watch `$(APP_BUNDLE_ID).watchkitapp`; `testflight.yml` sets `APP_BUNDLE_ID` (not `PRODUCT_BUNDLE_IDENTIFIER`, which hits every target).
- CI: job `watch` in `ios.yml` builds scheme `PofudukWatch` (simulator and the real watch, `arm64_32`: 32-bit `Int`) and saves a screenshot of every state (`-pofuduk.watchScenario`, DEBUG only) as artifact `watch-screenshots`.
- **Complication** (WidgetKit, `PofudukWatchWidget`, embedded in the watch app, `.accessoryCircular/Rectangular/Inline/Corner`, decided 2026-12-03): reads the glance the watch app stored in the **App Group** `group.$(APP_BUNDLE_ID)` (`PofudukWatchShared/SharedGlance`; same device only), makes no request, no location. Content and the timeline are in Core (`WatchComplicationContent`, `WatchTimelinePlan`, tested): entries at "now", the end of the 30-minute window (shown as old: clock icon + "Eski veri · 11.40") and `expiredFrom` (6 h / new day: "Güncel veri yok"), so it never shows an old reading as current even if a reload is late. The watch app calls `WidgetCenter.reloadTimelines` after each stored/cleared glance and handles `.backgroundTask(.watchConnectivity)` so a summary sent while it was not running is stored. Tapping opens the watch app (Apple Weather mark + legal link + sources are there; a widget can't load the mark image). CI shows the views in a DEBUG gallery (`-pofuduk.watchScenario complications`); real faces are checked on a watch. Needs the App Group registered for the watch app and the extension (`<APP_BUNDLE_ID>.watchkitapp.widget`); `testflight.yml` signs the nested bundles ad hoc with their entitlements (inside out) and checks the group in the archive and in the signed IPA.

## Required engines (spec §28) — status in PROJECT_STATUS.md
WeatherSummaryEngine, ClothingRecommendationEngine, WeatherQueryParser, WeatherIntentResolver, WeatherAlertMatcher, CharacterPersonalityEngine, LocationResolver, TravelWeatherSummaryEngine, RainNotificationEngine, MorningBriefingEngine, ForecastDateResolver, WeatherProviderFallbackEngine. All engines live in `PofudukCore/Engines`.

## Rules
- No networking, business logic or speech in SwiftUI views.
- Dependency injection through `DependencyContainer`. Every external integration sits behind a protocol.
- Every snapshot carries its source, retrieval time and expiry. The UI shows it as stale or demo when it is one.
