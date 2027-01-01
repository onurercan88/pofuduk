import Foundation
import WidgetKit
import PofudukCore

/// Composition root. Features receive protocols only.
@MainActor
final class DependencyContainer {
    let speech: SpeechServicing
    /// "Gerçekçi ses": the same object as `speech`. nil when the model is not in the app, and for tests that hand in their own speech.
    let realisticVoice: RealisticVoiceControlling?
    /// "Pofuduk'tan Video Gönder"; nil where the realistic voice is not in the app.
    let clips: ClipStudio?
    let speechRecognizer: SpeechRecognizing
    let location: LocationServicing
    let alertRepository: WeatherAlertRepository
    let summaryEngine: WeatherSummaryEngine
    let personality: CharacterPersonalityEngine
    let now: () -> Date
    let notifications: NotificationCoordinator
    let preferencesStore: UserPreferencesStore
    let quizHistoryStore: QuizHistoryStore
    let adventureScoreStore: WeatherAdventureScoreStore
    let skyWorldProgressStore: SkyWorldProgressStoring
    /// Tests and previews hand in their own speech: the quiz and the games then get a silent one too.
    private let usesInjectedSpeech: Bool
    /// One of their own for the quiz and the games, so that the home screen's subtitles stay untouched; "Gerçekçi ses" speaks there too.
    private let makeGameSpeech: @MainActor () -> SpeechServicing
    /// Non-nil = start in clearly labelled demo mode (previews, tests, CI screenshots).
    let initialDemoScenario: MockWeatherData.Scenario?
    /// Apple's geocoding for a place name in a question that no offline list knows; replaced in tests.
    let searchPlaces: @MainActor (String) async -> [Place]
    private let liveRepository: WeatherRepository
    /// DEBUG screenshots only: the header shows `now()` instead of the wall clock.
    private(set) var isClockFixed = false
    private let cacheStore: WeatherCacheStore
    private let watchSync = WatchSyncService.shared
    /// Where the home screen widget reads its forecast (App Group).
    private let widgetDefaults: UserDefaults
    private let longRange: LongRangeForecastService
    private let rainMap: RainMapProviding
    /// nil until the owner runs the fixtures Worker (`MatchDayServiceURL`).
    private let matchDay: MatchDayService?
    /// Who says that the App Store has a newer version ("Pofuduk'un yeni sürümü var."); nil = nobody is asked.
    private let storeVersions: StoreVersionSource?
    /// Open-Meteo's ensemble API as a second source for the long-range screen, for when the published data is
    /// missing or old, and for places abroad, which it does not cover. On since 2026-12-01, because the scheduled
    /// publishing never ran, so in practice this is the data source. Open-Meteo has not yet answered whether a free,
    /// ad-free app counts as non-commercial use (RELEASE_CHECKLIST.md); if the answer is no, set this back to false
    /// (the screen then shows the published data only, and has nothing for places abroad).
    static let usesOpenMeteoBackup = true
    /// The same condition for Open-Meteo's ECMWF ensemble, the second model of the long-range report: its snow and
    /// the comparison with the first. Set both to false if Open-Meteo says no.
    static let usesOpenMeteoECMWF = true
    /// And for the GEM ensemble of Canada and the ICON ensemble of the Deutscher Wetterdienst, two more models the report
    /// is compared with (temperatures and rain, no snow). Each is up to three requests per report.
    static let usesOpenMeteoGEM = true
    static let usesOpenMeteoICON = true
    static var comparisonModels: [OpenMeteoComparisonModel] {
        var models: [OpenMeteoComparisonModel] = []
        if usesOpenMeteoGEM { models.append(.gem) }
        if usesOpenMeteoICON { models.append(.icon) }
        return models
    }

    init(speech: SpeechServicing? = nil,
         realisticVoice: RealisticVoiceControlling? = nil,
         clips: ClipStudio? = nil,
         speechRecognizer: SpeechRecognizing? = nil,
         location: LocationServicing? = nil,
         notifications: NotificationCoordinator? = nil,
         preferencesStore: UserPreferencesStore? = nil,
         quizHistoryStore: QuizHistoryStore? = nil,
         adventureScoreStore: WeatherAdventureScoreStore? = nil,
         skyWorldProgressStore: SkyWorldProgressStoring? = nil,
         alertRepository: WeatherAlertRepository? = nil,
         summaryEngine: WeatherSummaryEngine = WeatherSummaryEngine(),
         personality: CharacterPersonalityEngine = CharacterPersonalityEngine(),
         liveRepository: WeatherRepository? = nil,
         matchDay: MatchDayService? = nil,
         initialDemoScenario: MockWeatherData.Scenario? = nil,
         searchPlaces: (@MainActor (String) async -> [Place])? = nil,
         storeVersions: StoreVersionSource? = nil,
         widgetDefaults: UserDefaults? = nil,
         now: @escaping () -> Date = { Date() }) {
        // Created here (main actor) rather than as default arguments, which are evaluated nonisolated.
        let keychain = KeychainSecretStore()
        keychain.seedFromEnvironmentInDebug()
        let http = URLSessionHTTPClient()
        usesInjectedSpeech = speech != nil
        self.quizHistoryStore = quizHistoryStore ?? UserDefaultsQuizHistoryStore()
        self.adventureScoreStore = adventureScoreStore ?? UserDefaultsWeatherAdventureScoreStore()
        self.skyWorldProgressStore = skyWorldProgressStore ?? DefaultsSkyWorldProgressStore()
        let ownVoice = speech == nil ? RealisticSpeechService.make() : nil
        self.realisticVoice = realisticVoice ?? ownVoice
        self.speech = speech ?? ownVoice ?? SpeechService()
        let isInjected = speech != nil
        makeGameSpeech = { () -> SpeechServicing in
            if isInjected { return PreviewSpeechService() }
            if let ownVoice { return ownVoice.forGame() }
            return SpeechService()
        }
        self.clips = clips ?? Self.makeClips(voice: ownVoice?.voice, http: http, now: now)
        self.speechRecognizer = speechRecognizer ?? SpeechRecognitionService()
        self.location = location ?? LocationService(ipProvider: Self.makeIPProvider(keychain: keychain, http: http))
        self.alertRepository = alertRepository
            ?? MGMAlertRepository(provider: ConfiguredMGMWarningProvider(feedURL: Self.mgmFeedURL, http: http))
        self.summaryEngine = summaryEngine
        self.personality = personality
        self.initialDemoScenario = initialDemoScenario
        self.searchPlaces = searchPlaces ?? { await PlaceSearch.search($0, turkeyOnly: false) }
        self.now = now
        self.widgetDefaults = widgetDefaults ?? SharedForecast.defaults
        let cache: WeatherCacheStore = liveRepository == nil
            ? FileWeatherCacheStore(directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Weather"))
            : InMemoryWeatherCacheStore()
        self.cacheStore = cache
        // Published GEFS files + place height; kept on disk only outside tests, like the forecast cache.
        self.longRange = .published(http: http, directory: liveRepository == nil
            ? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("LongRange")
            : nil, openMeteoBackup: Self.usesOpenMeteoBackup, openMeteoECMWF: Self.usesOpenMeteoECMWF,
                                          comparisonModels: Self.comparisonModels)
        self.rainMap = PublishedRainMapProvider(http: http)
        let forecasts = liveRepository ?? Self.makeLiveRepository(keychain: keychain, http: http, cache: cache)
        self.liveRepository = forecasts
        self.matchDay = matchDay ?? Self.matchDayServiceURL.map { url in
            // The last days at the ground are an extra: the match does not wait long for them.
            MatchDayService(matches: WorkerNextMatchProvider(http: http, baseURL: url), weather: forecasts,
                            pastWeather: OpenMeteoPastWeather(http: URLSessionHTTPClient(timeout: 5, retry: false)))
        }
        self.storeVersions = storeVersions ?? Self.makeStoreVersions()
        self.preferencesStore = preferencesStore ?? UserPreferencesStore()
        self.notifications = notifications ?? NotificationCoordinator(
            scheduler: UserNotificationService(), store: NotificationPreferenceStore(),
            morningStore: MorningBriefingStore(), log: UserDefaultsNotificationLog(), now: now)
    }

    /// The forecast is asked from Open-Meteo itself: see `ClipForecast`.
    private static func makeClips(voice: RealisticVoicing?, http: HTTPClient, now: @escaping () -> Date) -> ClipStudio? {
        guard let voice else { return nil }
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Clips")
        return ClipStudio(voice: voice, forecast: ClipForecast(openMeteo: OpenMeteoProvider(http: http)), now: now,
                          maker: ClipMaker(voice: voice, folder: folder))
    }

    /// Background refresh (best effort): fresh forecast for the last known place → replan notifications.
    /// Never asks for location in the background and never runs in demo mode.
    func backgroundRefresh() async {
        // Runs for the notifications and/or for the Apple Watch app (which shows what the iPhone last fetched).
        let planningNotifications = notifications.preferences.isEnabled
        guard initialDemoScenario == nil, planningNotifications || watchSync.isWatchAppInstalled,
              let place = location.backgroundPlace,
              let snapshot = try? await liveRepository.snapshot(for: place, forceRefresh: true) else { return }
        // Another place was chosen meanwhile, or none is left ("Verilerimi sil").
        guard location.backgroundPlace == place else { return }
        publishToWidget(snapshot)
        await publishToWatch(snapshot)
        guard planningNotifications else { return }
        let warnings: [OfficialWarning]
        if case .available(let list) = await alertRepository.warnings(for: place, at: now()) { warnings = list } else { warnings = [] }
        await notifications.refresh(snapshot: snapshot, warnings: warnings)
    }

    /// Starts the link to the Apple Watch app. Called once at launch.
    func startWatchSync() {
        watchSync.start()
    }

    /// Sends a summary of a real forecast to the watch app. Never demo data (same rule as notifications).
    func publishToWatch(_ snapshot: WeatherSnapshot) async {
        guard initialDemoScenario == nil, snapshot.source != .demo, watchSync.mightHaveWatchApp else { return }
        let usesApple = snapshot.source == .appleWeather || snapshot.crossCheckSource == .appleWeather
        let attribution = usesApple ? await watchSync.appleAttribution() : nil
        watchSync.send(WatchGlanceBuilder.make(snapshot: snapshot, now: now(), attribution: attribution))
    }

    /// Stores a real forecast for the home screen widget, which then draws it. Never demo data, and of an older copy of
    /// what it has only the place's label.
    func publishToWidget(_ snapshot: WeatherSnapshot) {
        guard initialDemoScenario == nil, let new = WidgetForecast(snapshot),
              let forecast = WidgetForecast.toStore(stored: SharedForecast.read(from: widgetDefaults), new: new, now: now()),
              SharedForecast.write(forecast, to: widgetDefaults) else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: PofudukHomeWidgetKind.kind)
    }

    /// Production container: live data unless the launch argument `-pofuduk.demoScenario <name>` is given.
    static func app() -> DependencyContainer {
        let defaults = UserDefaults.standard
        #if DEBUG
        // CI/dev only: `-pofuduk.manualPlate 6` preselects a province (skips the permission flow).
        if let plate = defaults.string(forKey: "pofuduk.manualPlate").flatMap(Int.init),
           let province = TurkishProvinces.all.first(where: { $0.plate == plate }) {
            UserDefaultsLocationPreferenceStore().save(LocationPreference(mode: .manual, manualPlace: province.place))
        }
        #endif
        let raw = defaults.string(forKey: "pofuduk.demoScenario")
        let scenario = raw.flatMap(MockWeatherData.Scenario.init(rawValue:))
        #if DEBUG
        // Store screenshots: `-pofuduk.fixedHour 11` freezes the demo clock at today 11:00 Istanbul time,
        // so a sunny scene never turns into night just because CI runs in the evening.
        if scenario != nil, let hour = defaults.string(forKey: "pofuduk.fixedHour").flatMap(Int.init) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = MockWeatherData.istanbul.timeZone
            if let fixed = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) {
                let container = DependencyContainer(initialDemoScenario: scenario, now: { fixed })
                container.isClockFixed = true
                return container
            }
        }
        #endif
        return DependencyContainer(initialDemoScenario: scenario)
    }

    /// The stack is shared with the watch app (`PofudukAppleShared/LiveWeatherRepository.swift`).
    private static func makeLiveRepository(keychain: KeychainSecretStore, http: HTTPClient, cache: WeatherCacheStore) -> WeatherRepository {
        var weatherAPI: WeatherProvider?
        if keychain.value(for: KeychainSecretStore.weatherAPIKey) != nil {
            weatherAPI = WeatherAPIProvider(http: http, apiKey: { keychain.value(for: KeychainSecretStore.weatherAPIKey) })
        }
        return LiveWeatherRepository.make(http: http, cache: cache, weatherAPI: weatherAPI)
    }

    /// "Verilerimi sil": cached forecasts (including long-range data and place heights), location choice and last place, notification + morning settings
    /// and delivery log (pending notifications cancelled), personalization and sound preference, the quiz history and its voice switches, the mini game's best score, the videos made to share, the summary the Apple Watch stored, and the home screen widget's forecast.
    /// The developer API key in the Keychain is not user data and is kept.
    func deleteAllData() async {
        await cacheStore.removeAll()
        await longRange.removeAll()
        await matchDay?.clear()
        clips?.erase()
        location.reset()
        watchSync.clear()
        SharedForecast.clear(in: widgetDefaults)
        WidgetCenter.shared.reloadTimelines(ofKind: PofudukHomeWidgetKind.kind)
        await notifications.reset()
        preferencesStore.clear()
        UserDefaults.standard.removeObject(forKey: "pofuduk.soundOn")
        quizHistoryStore.clear()
        adventureScoreStore.clear()
        skyWorldProgressStore.erase()
        UserDefaults.standard.removeObject(forKey: QuizViewModel.readKey)
        UserDefaults.standard.removeObject(forKey: QuizViewModel.feedbackKey)
    }

    func makeQuizViewModel(defaults: UserDefaults = .standard) -> QuizViewModel {
        let voice = makeGameSpeech()
        let preferences = preferencesStore.load()
        voice.setVoice(preferences.voiceIdentifier)
        voice.setPitch(preferences.voiceTone.pitchMultiplier)
        var seed: UInt64?
        var marksCorrectOption = false
        var quizClock: () -> Date = { Date() }
        #if DEBUG
        // UI tests: a repeatable game, options that say which one is right, and a slower countdown: the test's own
        // work between two taps can take longer than a question's 30 seconds on a CI runner.
        seed = defaults.string(forKey: "pofuduk.quizSeed").flatMap { UInt64($0) }
        marksCorrectOption = defaults.bool(forKey: "pofuduk.quizMarkCorrect")
        let slowdown = defaults.double(forKey: "pofuduk.quizClockSlowdown")
        if slowdown > 1 {
            let opened = Date()
            quizClock = { opened.addingTimeInterval(Date().timeIntervalSince(opened) / slowdown) }
        }
        #endif
        let quiz = QuizViewModel(bank: try? QuizResources.loadBank(), historyStore: quizHistoryStore, speech: voice,
                                 rate: SpeechService.defaultRate * Float(preferences.clampedSpeechRate),
                                 defaults: defaults, seed: seed, now: quizClock)
        quiz.marksCorrectOption = marksCorrectOption
        return quiz
    }

    /// The Sky World gets its own voice and sounds, and a 3D scene when the device can draw one (never under tests).
    func makeSkyWorldCoordinator(defaults: UserDefaults = .standard) -> SkyWorldCoordinator {
        let isInjected = usesInjectedSpeech
        let preferences = preferencesStore.load()
        var forcesFlat = isInjected
        var seed: UInt64?
        #if DEBUG
        // UI tests: the flat world (no GPU needed) and a repeatable storm.
        forcesFlat = forcesFlat || defaults.bool(forKey: "pofuduk.skyFlat")
        seed = defaults.string(forKey: "pofuduk.skySeed").flatMap { UInt64($0) }
        #endif
        return SkyWorldCoordinator(store: skyWorldProgressStore,
                                   makeSpeech: makeGameSpeech,
                                   voice: (preferences.voiceIdentifier, preferences.voiceTone.pitchMultiplier,
                                           SpeechService.defaultRate * Float(preferences.clampedSpeechRate)),
                                   wants3D: !isInjected, forcesFlat: forcesFlat, gameSeed: seed,
                                   homeSoundOn: { defaults.object(forKey: "pofuduk.soundOn") == nil || defaults.bool(forKey: "pofuduk.soundOn") })
    }

    /// The mini game's voice is made only when it is opened.
    func makeWeatherAdventureViewModel(defaults: UserDefaults = .standard) -> WeatherAdventureViewModel {
        var configuration = WeatherAdventureConfiguration.standard
        var seed: UInt64?
        #if DEBUG
        // UI tests: a short, repeatable game; "forgiving" = only the first collision counts, so it is always won.
        seed = defaults.string(forKey: "pofuduk.gameSeed").flatMap { UInt64($0) }
        if let seconds = defaults.string(forKey: "pofuduk.gameDuration").flatMap({ Double($0) }), seconds > 0 {
            configuration.duration = seconds
        }
        if defaults.bool(forKey: "pofuduk.gameForgiving") { configuration.invulnerability = 3600 }
        #endif
        return WeatherAdventureViewModel(configuration: configuration, scoreStore: adventureScoreStore,
                                         makeSpeech: makeGameSpeech, seed: seed)
    }

    func makeUpdateCardModel(defaults: UserDefaults = .standard) -> UpdateCardModel {
        let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return UpdateCardModel(notice: UpdateNotice(installed: installed.flatMap { AppVersion($0) }, defaults: defaults),
                               source: storeVersions, now: now)
    }

    /// Only the app people install asks. Tests and the CI pictures are debug builds.
    private static func makeStoreVersions() -> StoreVersionSource? {
        guard !isDebugBuild else { return nil }
        return AppStoreVersionSource(http: URLSessionHTTPClient(timeout: 10, retry: false))
    }

    private static var isDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    /// The fixtures Worker's address from Info.plist (`MatchDayServiceURL`); empty until the owner has deployed it.
    private static var matchDayServiceURL: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "MatchDayServiceURL") as? String,
              let url = URL(string: raw), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    /// Authorized MGM CAP feed URL from Info.plist (`MGMWarningFeedURL`). Empty until MGM grants written
    /// permission → the app shows "unavailable" + the official MGM page. See API_INTEGRATIONS.md.
    private static var mgmFeedURL: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "MGMWarningFeedURL") as? String,
              !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return URL(string: raw)
    }

    /// IP lookup is offered only when a WeatherAPI key exists (no other IP service is used).
    private static func makeIPProvider(keychain: KeychainSecretStore, http: HTTPClient) -> LocationProvider? {
        guard keychain.value(for: KeychainSecretStore.weatherAPIKey) != nil else { return nil }
        return WeatherAPIIPLocationProvider(http: http, apiKey: { keychain.value(for: KeychainSecretStore.weatherAPIKey) })
    }

    func weatherRepository(demoScenario: MockWeatherData.Scenario?) -> WeatherRepository {
        if let demoScenario {
            let fixed = now()   // demo data follows the container clock (deterministic tests/previews)
            return DemoWeatherRepository(scenario: demoScenario, now: { fixed })
        }
        return liveRepository
    }

    var demoPlace: Place { MockWeatherData.istanbul }

    /// - Parameter snowy: demo mode only: the cold sample with snow, for the snowy demo scenario.
    func longRangeService(demo: Bool, snowy: Bool = false) -> LongRangeForecasting {
        guard demo else { return longRange }
        let fixed = now()
        return LongRangeForecastService.demo(now: { fixed }, snowy: snowy)
    }

    /// The published rain map; in demo mode, drawn sample showers.
    func rainMapProvider(demo: Bool) -> RainMapProviding {
        demo ? DemoRainMapProvider() : rainMap
    }

    /// "Maç Günü" is hidden until there is a fixtures service. The sample match is for development and CI only: in a
    /// released app it would promise something that is not there.
    func offersMatchDay(demo: Bool) -> Bool {
        #if DEBUG
        if demo { return true }
        #endif
        return matchDay != nil
    }

    func matchDayService(demoScenario: MockWeatherData.Scenario?) -> MatchDayService? {
        guard offersMatchDay(demo: demoScenario != nil) else { return nil }
        guard let demoScenario else { return matchDay }
        let fixed = now()
        return MatchDayService.demo(weather: weatherRepository(demoScenario: demoScenario), now: { fixed })
    }

    func makeHomeViewModel() -> HomeViewModel {
        HomeViewModel(container: self)
    }
}
