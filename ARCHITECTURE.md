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
  Quiz/               Meteorology quiz rules (bank, selection, countdown, scoring, joker, history) — see "Quiz"
Pofuduk/              iOS app (SwiftUI, MVVM), generated Xcode project via XcodeGen (project.yml)
PofudukWatch/         Apple Watch app (watchOS 10+, companion embedded in the iPhone app); shares Pofuduk/Character
PofudukAppleShared/   Apple Weather provider, device location and the forecast stack, compiled into both the iPhone and the watch app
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
- **Two sources, one stored `WatchGlance` (newest `generatedAt` wins):** the iPhone's summary, shown while it is fresh (same result on both devices, no extra request); otherwise the watch fetches by itself (decided 2026-12-03, so the iPhone need not be opened first). `WatchOwnFetch.isNeeded` (Core, tested) decides: nothing stored, or stale/expired, and no failed attempt in the last 5 min. `WatchWeatherFetcher`: own location (`CoreLocationProvider`, When In Use, ~1 km, one fix; Pofuduk explains before the system asks, a button on the watch starts the prompt) → `LocationResolver` (the iPhone's rules, incl. "Son bilinen konum" ≤ 12 h) → `LiveWeatherRepository` (Apple Weather → Open-Meteo, cache, Apple "now" cross-check, Open-Meteo precipitation second opinion) → `WatchGlanceBuilder`. Problems are shown in words with a button (`WatchFetchProblem`). Background: `.backgroundTask(.appRefresh)`, scheduled for when the reading stops being fresh (`WatchOwnFetch.nextBackgroundRefresh`, system decides the real time), uses the last place and never asks for location. The manual place chosen on the iPhone is not mirrored (the watch uses its own location); the complication makes no request, it reads the stored glance.
- Shared with the iPhone app in `PofudukAppleShared/`: `AppleWeatherProvider`, `AppleWeatherConditionsProvider`, `CoreLocationProvider`, `LiveWeatherRepository` (the forecast stack, one place for both apps). The watch needs the WeatherKit capability on its App ID (`<APP_BUNDLE_ID>.watchkitapp`, enabled in the developer portal by hand) and `com.apple.developer.weatherkit` in its entitlements.
- The iPhone sends after every successful live refresh and after a background refresh (which now also runs when the watch app is installed, even with notifications off). Demo data is never sent. "Verilerimi sil" sends a clear message: the watch also drops its cache and last place.
- Freshness (`WatchGlance.freshness`): **fresh** until `expiresAt` (30 min); **stale** up to 6 h (shown with "Eski veri · 11.40 itibarıyla"); **expired** after 6 h or when the local day changes (no weather, "Güncel veri yok"). The 6 h limit is the iPhone cache's `maxStaleAge`.
- Attribution on the watch: Apple Weather mark + legal address (from the iPhone's summary, or from WeatherKit itself when the watch fetched), Open-Meteo "CC BY 4.0" when used, "Örnek veri" label. The only thing the watch loads itself is the Apple Weather mark image (Apple's server, as on the iPhone); if it cannot, the name is shown as text. No MGM warnings (switched off).
- Bundle IDs: iPhone `$(APP_BUNDLE_ID)`, watch `$(APP_BUNDLE_ID).watchkitapp`; `testflight.yml` sets `APP_BUNDLE_ID` (not `PRODUCT_BUNDLE_IDENTIFIER`, which hits every target).
- CI: job `watch` in `ios.yml` builds scheme `PofudukWatch` (simulator and the real watch, `arm64_32`: 32-bit `Int`) and saves a screenshot of every state (`-pofuduk.watchScenario`, DEBUG only) as artifact `watch-screenshots`.
- **Complication** (WidgetKit, `PofudukWatchWidget`, embedded in the watch app, `.accessoryCircular/Rectangular/Inline/Corner`, decided 2026-12-03): reads the glance the watch app stored in the **App Group** `group.$(APP_BUNDLE_ID)` (`PofudukWatchShared/SharedGlance`; same device only), makes no request, no location. Content and the timeline are in Core (`WatchComplicationContent`, `WatchTimelinePlan`, tested): entries at "now", the end of the 30-minute window (shown as old: clock icon + "Eski veri · 11.40") and `expiredFrom` (6 h / new day: "Güncel veri yok"), so it never shows an old reading as current even if a reload is late. The watch app calls `WidgetCenter.reloadTimelines` after each stored/cleared glance and handles `.backgroundTask(.watchConnectivity)` so a summary sent while it was not running is stored. Tapping opens the watch app (Apple Weather mark + legal link + sources are there; a widget can't load the mark image). CI shows the views in a DEBUG gallery (`-pofuduk.watchScenario complications`); real faces are checked on a watch. Needs the App Group registered for the watch app and the extension (`<APP_BUNDLE_ID>.watchkitapp.widget`); `testflight.yml` signs the nested bundles ad hoc with their entitlements (inside out) and checks the group in the archive and in the signed IPA.

## Quiz ("Bilgi Yarışması", 2026-12-07)
- Rules are values in `PofudukCore/Quiz` (`QuizSession` takes the time as an argument; the countdown is computed from timestamps). Screens, the ticker, voice and VoiceOver handling are in `Pofuduk/Features/Quiz/` (`QuizViewModel`).
- Questions: five JSON files in `Pofuduk/Features/Quiz/Resources/` (50/40/35/25/15), in the app bundle only (not a package resource, so the watch app stays small); `QuizBankTests` reads and checks them on Windows. Every question names the page it was checked against.
- History: `Codable` in `UserDefaults` behind `QuizHistoryStore` (the project has no SwiftData).
- The quiz speaks with its own `SpeechService`, so it never touches the home subtitles.
- No caption bubble in the quiz: `QuizNarration` says where each spoken sentence stands on screen, and the word is marked there.

## Mini game ("Pofuduk'un Hava Macerası", 2026-12-08)
- Rules are values in `PofudukCore/MiniGame`: `WeatherAdventureSession` (invitation → countdown → playing → result), `WeatherAdventureEngine` (time moves only through `advance(by:)`; object positions follow from the time), `WeatherAdventureSpawner` (rows by arrival time, never all three lanes, spaced so any gap can be reached; tested with a late-reacting player).
- `Pofuduk/Features/MiniGame/`: `WeatherAdventureViewModel` (the one owner of the state), `WeatherAdventureScene` (SpriteKit, only draws; no SpriteKit physics), SwiftUI views for the bar, buttons and cards. The scene is made on "Hadi oynayalım!" and released on leaving.
- Pofuduk in the scene is the app's `CharacterFigure` rendered to textures. Sound effects are synthesized in Core (no audio files). The game never uses weather data.
- It is part of the home screen (it takes the character's place), not a sheet or page.
- Audio session: a `SpeechService` closes it only while it is still the owner (no other voice has opened it since) and the category is still its own; the effects (`.ambient`) take over without closing it and hand it back when the game closes. Closing it right after a stop stalled the main thread and cut the first effect.

## Sky World ("Pofuduk'un Gökyüzü Dünyası", decided 2026-12-11) — full analysis in the owner's session notes
- **3D with RealityKit via `ARView(cameraMode: .nonAR)`** (UIViewRepresentable). `RealityView` is iOS 18+, so it is not used and the iOS 17 target stays. Also avoided (iOS 18+): `ParticleEmitterComponent`, `OpacityComponent` (particles are a few pooled entities, density follows the graphics-quality setting). Meshes come from `MeshDescriptor`. No SceneKit. No RealityKit physics: rules are in Core (deterministic, tested on Windows); RealityKit only draws and animates.
- **Core (`PofudukCore/SkyWorld`)**: islands/games/difficulty (`SkyIsland`, `SkyGame`, `SkyDifficulty`), progress + stores (`SkyWorldProgress`, UserDefaults JSON `pofuduk.skyWorld.progress.v1`, tolerant decoding; the project has no SwiftData), rewards/accessories/daily tasks (`SkyRewardEngine`: one place for stars, badges, accessories; nothing random, nothing taken away, the same on every difficulty; daily tasks have no streak), texts (`SkyWorldTexts`, tone-checked by tests), round clock (`SkyRoundClock`), layout + camera plan, the soft cloud body (`CloudMeshBuilder`: smooth-union of ellipsoids marched from the centre → one closed mesh with gradient normals), the 13 character clips (`PofudukPoseSampler`, parametric, Reduce Motion = lower intensity), and one engine per game (`StormEscape*`, `StarCatcher*`; both fair by construction, tests fly them with a late-reacting player).
- **App (`Pofuduk/Features/SkyWorld`)**: World, Islands, Character, MiniGames, Audio, Accessibility, ViewModels, Views. Opens like the quiz (`fullScreenCover`), has its own `SpeechService` and `SubtitleTrack`, every spoken line has a caption, play works with sound off. The island list is always on screen next to the 3D view (accessibility + tests); if no Metal device exists (CI runner) or the player chooses "Düz görünüm", the world is drawn flat in SwiftUI.
- **Game scene (Fırtına Vadisi)**: driven by a `CADisplayLink` through `SkyRoundClock` → `StormEscapeEngine`. In the 3D world it has its own non-AR `ARView` (`StormEscapeStage`: pooled entities, made once per open world) over the 2D sky and ground; in the flat world (or without Metal) the 2.5D `Canvas` with the 2D `CharacterFigure`. Both use the screen projection in core `StormSceneModel.swift`: the 3D camera sits at the origin and every object is the inverse projection of its flat spot, so hits and looks match (checked by core tests). The world's per-frame subscription is off while any game covers it. Hazards are told apart by shape/pattern as well as colour; lightning flashes are soft and off under Reduce Motion.
- **Güneş Adası (Yıldız Avcısı)**: a top-down `Canvas` sky that scrolls toward Pofuduk, who steers in two axes (relative finger drag, four arrow buttons, VoiceOver actions). Core `StarCatcherEngine` in isotropic units (1 = half the sky width); each hazard row keeps a gap clear and star trails lead from gap to gap. Shared game pieces: `MiniGames/SkyGameComponents.swift`.
- **Yağmur Ormanı (Su Döngüsü Macerası)**: a puzzle, not a real-time game. Core `WaterCycleEngine`: six steps (question → carry pieces → explanation) and then the four names of the cycle put in order; `WaterStage` holds the texts and the scenes (positions as shares of the picture). No countdown (`SkyRoundClock.startWithoutCountdown`); only Usta times a question, and not with easy controls or VoiceOver. Pofuduk reads aloud here (nothing moves fast). Every piece can be dragged, tapped, or its destination tapped.
- **Karlı Dağlar (Kar Tanesi Atölyesi)**: four puzzles on a six-armed crystal (missing arm, turn the rings, rebuild the broken arm, memory). Core `SnowflakeEngine` + `SnowGeometry` (every arm the same, so the answer can always be worked out; `SnowflakeTuning` per mode). Buttons do everything; dragging an arm up, turning a ring and tilting the finished crystal are extras. The 3D look at the crystal is a thin plate projected in the Core (`SnowPose`) and drawn with `Canvas`, not RealityKit. Only Usta has a clock (not with easy controls or VoiceOver).
- **Gökkuşağı Adası (Gökkuşağını Kurtar)**: four puzzles, each repairing a quarter of the rainbow (put in order, missing colour, remember the row, solve the clues). Core `RainbowEngine` + `RainbowClueMaker` (every clue set has exactly one answer and none to spare); no colour is told by colour alone (shape + name); offered crystals never include a colour already shown; Usta's strip comes from the second rainbow (order reversed). Everything is tapped.
- **3D world**: the view is clear over a SwiftUI sky gradient; Pofuduk flies to a chosen island and home (`SkyFlight`, a plain cut with Reduce Motion); each island has its weather made of a fixed set of entities reused every frame (`SkyIslandWeather` + `SkyIslandWeatherNode`, thinned by the effects setting, frozen with Reduce Motion); going into a game and back passes through a cloud curtain (`SkyCloudCurtain`).
- **VoiceOver in the flying games**: they say which way the next gap lies (`SkyGuide`), and one step that way goes all the way into it. Captions are also posted as announcements.
- **Home screen**: tapping Pofuduk now offers the Sky World ("Hey! Sana göstermek istediğim çok güzel bir yer var…"). "Pofuduk'un Hava Macerası" is unchanged and stays one tap away as a third button in the same bubble.
- **Privacy**: no network, location, microphone, account, ad, purchase or external link. Progress stays on the device and is erased by "Verilerimi sil". `PrivacyInfo.xcprivacy` (UserDefaults, CA92.1) already covers it; the public page `docs/gizlilik.html` gets a row. Not aimed at the Kids Category; a parental gate comes before any external link or purchase is ever added.

## Conversation: outlook questions and other places (2026-12-15, owner's report)
- **Outlook** (`Conversation/WeatherOutlookEngine.swift`): "Kar ne zaman yağacak?", "Ne zaman güneşli günler olacak?" (topics `.snow`, `.sunny`) and "Yağmur ne zaman yağacak?" with nothing falling today look at the coming days when no day was named (`ResolvedQuery.looksAhead`, kept through follow-ups by `datePhrased`). Order: now/today → `snapshot.daily` (global, has the sky) → the long-range days after its last day (`OutlookDay`, likelihoods only: it says "yağış ihtimali düşük", never "güneşli", and not "kar yok" when the source has no snow numbers). The app fetches the long-range report only when `WeatherAnswerEngine.needsLongRange` says so (failure or no coverage = the regular forecast alone). With long-range days the answer ends with a sentence and `Briefing.action = .openLongRange(place)`; `HomeView` shows it as a button under the bubble (`HomeViewModel.performAnswerAction`).
- **Places beyond the 81 provinces** (`Data/WorldCities.swift`, `WeatherQueryParser+Places.swift`, `PlaceMention.swift`): 219 cities (Europe, Asia, a few other continents) are matched offline like provinces (`ResolvedQuery.namedPlace`, multi-word names, case suffixes; an alias that is also a Turkish word is not matched by its own name). A name no list knows becomes `placeMention`, looked up by the app with Apple geocoding (`PlaceSearch`, worldwide, injected as `DependencyContainer.searchPlaces`); a result counts only if its name or district matches (`PlaceMention`; countries/regions are refused) and is then called what was asked ("Kadıköy", not "İstanbul"). Two strengths: with an apostrophe ("Kadıköy'de") it is a sure name, and if not found the answer says so instead of speaking for another place; without one, the single word of the question that is no everyday word ("kadıköyde hava", "urla yarın hava nasıl") is only a guess (`placeMentionIsGuess`: must match exactly; otherwise dropped and the question answered as asked, keeping the conversation's place). Two or more unfamiliar words = a sentence about something else, nothing is looked up. Answers for such a place start with "X için bakıyorum." The location picker lists the same cities under Avrupa / Asya / other (`WorldCities.search`), so one can be the home place; its Apple search stays Turkey-only. Forecast providers are global; the long-range ensemble, MGM warnings, the rain map and traffic are Turkey-only and are not offered for them.

## Required engines (spec §28) — status in PROJECT_STATUS.md
WeatherSummaryEngine, ClothingRecommendationEngine, WeatherQueryParser, WeatherIntentResolver, WeatherAlertMatcher, CharacterPersonalityEngine, LocationResolver, TravelWeatherSummaryEngine, RainNotificationEngine, MorningBriefingEngine, ForecastDateResolver, WeatherProviderFallbackEngine. All engines live in `PofudukCore/Engines`.

## Rules
- No networking, business logic or speech in SwiftUI views.
- Dependency injection through `DependencyContainer`. Every external integration sits behind a protocol.
- Every snapshot carries its source, retrieval time and expiry. The UI shows it as stale or demo when it is one.
