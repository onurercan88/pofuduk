import XCTest
import Observation
import UserNotifications
import PofudukCore
@testable import Pofuduk

@MainActor
final class HomeViewModelTests: XCTestCase {
    struct FailingRepository: WeatherRepository {
        func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot { throw WeatherError.network }
    }

    struct DemoLikeRepository: WeatherRepository {
        /// The forecast starts here; a test with its own clock passes the same time to the container.
        var now = Date()
        func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
            var s = MockWeatherData.snapshot(.sunny, now: now, place: place)
            s.source = .openMeteo
            return s
        }
    }

    /// No connection until the test says so.
    @MainActor
    final class OfflineRepository: WeatherRepository {
        var isOffline = true
        var now: Date
        init(now: Date) { self.now = now }
        func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
            if isOffline { throw WeatherError.network }
            return try await DemoLikeRepository(now: now).snapshot(for: place, forceRefresh: forceRefresh)
        }
    }

    /// As the real one without a connection: no error, but the saved forecast once more, without what the second one had added.
    @MainActor
    final class SavedCopyRepository: WeatherRepository {
        var now: Date
        var isOffline = false
        init(now: Date) { self.now = now }
        func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
            var s = try await DemoLikeRepository(now: now).snapshot(for: place, forceRefresh: forceRefresh)
            s.crossCheckSource = isOffline ? nil : .openMeteo
            return s
        }
    }

    /// Counts how often it is asked; the forecast starts at the time the test says.
    @MainActor
    final class CountingRepository: WeatherRepository {
        var now: Date
        private(set) var requests = 0
        init(now: Date) { self.now = now }
        func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
            requests += 1
            return try await DemoLikeRepository(now: now).snapshot(for: place, forceRefresh: forceRefresh)
        }
    }

    /// The forecast of one place does not come until the test lets it; asked for again meanwhile, it fails.
    @MainActor
    final class HeldRepository: WeatherRepository {
        let heldPlace: String
        let now: Date
        private var waiting: CheckedContinuation<Void, Never>?
        var isHolding: Bool { waiting != nil }
        init(heldPlace: String, now: Date) {
            self.heldPlace = heldPlace
            self.now = now
        }
        func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
            if place.name == heldPlace {
                if isHolding { throw WeatherError.network }
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in self.waiting = continuation }
            }
            return try await DemoLikeRepository(now: now).snapshot(for: place, forceRefresh: forceRefresh)
        }
        func letGo() {
            waiting?.resume()
            waiting = nil
        }
    }

    @MainActor
    final class StubLocationService: LocationServicing {
        var preference = LocationPreference()
        var isIPAvailable = false
        var backgroundPlace: Place? { preference.backgroundPlace }
        var resolution: LocationResolution
        private(set) var permissionRequests = 0
        init(_ resolution: LocationResolution) { self.resolution = resolution }
        /// Runs while the place is being looked for.
        var whileResolving: (@MainActor () -> Void)?
        /// The place is not found while this is true.
        var isSearching = false
        func resolve() async -> LocationResolution {
            whileResolving?()
            while isSearching { try? await Task.sleep(for: .milliseconds(5)) }
            if preference.mode == .manual, let p = preference.manualPlace { return .resolved(p) }
            return resolution
        }
        func requestPermission() async { permissionRequests += 1 }
        func setMode(_ mode: LocationMode) { preference.mode = mode }
        func selectManual(_ place: Place) { preference = LocationPreference(mode: .manual, manualPlace: place) }
        private(set) var resets = 0
        func reset() { resets += 1; preference = LocationPreference() }
    }

    @MainActor
    final class StubRecognizer: SpeechRecognizing {
        var authorized = true
        var isOnDeviceSupported = true
        var startError: Error?
        private(set) var onResult: ((String, Bool) -> Void)?
        private(set) var stopCount = 0
        /// Runs while the permission question is "open".
        var duringAuthorization: (@MainActor () -> Void)?
        func requestAuthorization() async -> Bool { duringAuthorization?(); return authorized }
        func start(onResult: @escaping (String, Bool) -> Void) async throws {
            if let startError { throw startError }
            self.onResult = onResult
        }
        func stop() { stopCount += 1 }
    }

    /// Today at three in the afternoon in Istanbul, for tests whose answer says "Yarın": from midnight to six the answer
    /// names the day instead ("Pazar İstanbul'da …"), and CI runs at any hour.
    private nonisolated static func afternoon() -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = MockWeatherData.istanbul.timeZone
        return calendar.date(bySettingHour: 15, minute: 0, second: 0, of: Date())!
    }

    /// `places`: what a lookup of a name in a question finds (never the real geocoder in tests).
    private func makeDemoViewModel(speech: PreviewSpeechService, recognizer: StubRecognizer? = nil,
                                   places: [Place] = [], now: @escaping () -> Date = { Date() }) -> HomeViewModel {
        let recognizer = recognizer ?? StubRecognizer()
        let defaults = UserDefaults(suiteName: "HomeViewModelTests")!
        defaults.removePersistentDomain(forName: "HomeViewModelTests")
        let container = DependencyContainer(speech: speech, speechRecognizer: recognizer,
                                            location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                            liveRepository: FailingRepository(), initialDemoScenario: .rainyAfternoon,
                                            searchPlaces: { _ in places }, now: now)
        return HomeViewModel(container: container, defaults: defaults)
    }

    func testTypedQuestionIsAnsweredAndSpokenWithMatchingSubtitles() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech, now: Self.afternoon)
        await vm.onAppear()
        vm.conversation.inputText = "Yarın hava nasıl?"
        await vm.conversation.send()
        XCTAssertTrue(vm.spoken?.sentences.first?.hasPrefix("Yarın İstanbul'da") == true, vm.spoken?.fullText ?? "")
        XCTAssertEqual(speech.spokenSentences, vm.spoken?.sentences)
        XCTAssertEqual(vm.track.sentences, vm.spoken?.sentences)
        XCTAssertEqual(vm.conversation.history.count, 2)
    }

    /// "Sen: “…”" in the bubble: with the answer, also when it is told again, and with nothing else he says.
    func testTheQuestionStandsAboveItsAnswerOnly() async {
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), now: Self.afternoon)
        await vm.onAppear()
        XCTAssertNil(vm.track.question)
        await vm.conversation.ask("Yarın hava nasıl?")
        XCTAssertEqual(vm.track.question, "Yarın hava nasıl?")
        vm.stop()
        vm.togglePause()   // "Tekrar dinle"
        XCTAssertEqual(vm.track.question, "Yarın hava nasıl?")
        vm.previewVoice()
        XCTAssertNil(vm.track.question, "nobody asked for this")
        await vm.conversation.ask("Peki yağmur var mı?")
        XCTAssertEqual(vm.track.question, "Peki yağmur var mı?")
        await vm.refresh()
        XCTAssertNil(vm.track.question, "the weather again")
    }

    func testFollowUpQuestionKeepsTomorrow() async {
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), now: Self.afternoon)
        await vm.onAppear()
        await vm.conversation.ask("Yarın hava nasıl?")
        await vm.conversation.ask("Peki yağmur var mı?")
        XCTAssertTrue(vm.spoken?.fullText.hasPrefix("Yarın") == true, vm.spoken?.fullText ?? "")
    }

    func testQuestionAboutSomethingElseIsSaidNotUnderstoodAndKeepsTheConversation() async {
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), now: Self.afternoon)
        await vm.onAppear()
        await vm.conversation.ask("Yarın hava nasıl?")
        await vm.conversation.ask("Futbol maçı kaç kaç bitti?")
        XCTAssertEqual(vm.spoken?.restingMood, .thinking)
        XCTAssertTrue(vm.spoken?.fullText.contains("anlayamadım") == true, vm.spoken?.fullText ?? "")
        XCTAssertFalse(vm.spoken?.fullText.contains("derece") == true, "no guessed weather overview")
        XCTAssertTrue(vm.conversation.lastQuestionNotUnderstood)
        XCTAssertFalse(vm.conversation.suggestions.isEmpty)
        await vm.conversation.ask("Peki yağmur var mı?")
        XCTAssertFalse(vm.conversation.lastQuestionNotUnderstood)
        XCTAssertTrue(vm.spoken?.fullText.hasPrefix("Yarın") == true, "still about tomorrow: \(vm.spoken?.fullText ?? "")")
    }

    func testSuggestionsFollowTheLastQuestion() async {
        let vm = makeDemoViewModel(speech: PreviewSpeechService())
        await vm.onAppear()
        XCTAssertEqual(vm.conversation.suggestions.last, "Detaylı hava analizini anlat.")
        await vm.conversation.ask("Şemsiye gerekir mi?")
        XCTAssertFalse(vm.conversation.suggestions.contains("Şemsiye gerekir mi?"))
        vm.conversation.clearHistory()
        XCTAssertNil(vm.conversation.lastTopic)
    }

    func testClothingRecommendationIsAvailableAndSpeakable() async throws {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        await vm.onAppear()
        let today = try XCTUnwrap(vm.clothingToday)
        XCTAssertFalse(today.items.isEmpty)
        XCTAssertNotNil(vm.clothing(dayOffset: 1), "Demo data covers tomorrow")
        vm.speakClothing(today)
        XCTAssertEqual(speech.spokenSentences, today.sentences)
    }

    func testTomorrowCardHasWindAndTheClothingSheetOpensOnTheChosenDay() async throws {
        let vm = makeDemoViewModel(speech: PreviewSpeechService())
        await vm.onAppear()
        let tomorrow = try XCTUnwrap(vm.tomorrow)
        XCTAssertNotNil(tomorrow.windValueText, "Demo data has wind for tomorrow")
        XCTAssertNotNil(vm.clothing(dayOffset: 1))
        vm.openClothing(dayOffset: 1)
        XCTAssertTrue(vm.showClothing)
        XCTAssertEqual(vm.clothingSheetDay, 1)
        XCTAssertNotNil(vm.clothing(dayOffset: 0), "today's advice stays reachable")
        await vm.longRange.load()
        XCTAssertEqual(vm.longRange.nextDays?.days.count, 8, "demo forecast: today, tomorrow and 8 more days")
        XCTAssertGreaterThanOrEqual(vm.longRange.nextDays?.tendencies.count ?? 0, 5, "the report's days go on after them")
    }

    // MARK: - Notifications

    @MainActor
    final class StubScheduler: NotificationScheduling {
        var status: NotificationPermission
        var grantOnRequest: Bool
        private(set) var requests = 0
        private(set) var scheduled: [PlannedNotification] = []
        var isSlow = false
        private(set) var overlapped = false
        private var isReplacing = false
        init(status: NotificationPermission, grantOnRequest: Bool = true) {
            self.status = status
            self.grantOnRequest = grantOnRequest
        }
        func permission() async -> NotificationPermission { status }
        func requestAuthorization() async -> Bool {
            requests += 1
            status = grantOnRequest ? .authorized : .denied
            return grantOnRequest
        }
        func replacePending(with planned: [PlannedNotification], morningsOnly: Bool, now: Date) async {
            overlapped = overlapped || isReplacing
            isReplacing = true
            if isSlow { try? await Task.sleep(nanoseconds: 2_000_000) }
            isReplacing = false
            scheduled = (morningsOnly ? scheduled.filter { $0.category != .morningBriefing } : []) + planned
        }
    }

    struct FixedScenarioRepository: WeatherRepository {
        let scenario: MockWeatherData.Scenario
        let now: Date
        func snapshot(for place: Place, forceRefresh: Bool) async throws -> WeatherSnapshot {
            var s = MockWeatherData.snapshot(scenario, now: now, place: place)
            s.source = .openMeteo
            return s
        }
    }

    private func makeNotificationViewModel(scheduler: StubScheduler, demo: MockWeatherData.Scenario? = nil,
                                           enabled: Bool, hour: Int = 13, morning: MorningBriefingSettings? = nil,
                                           speech: PreviewSpeechService? = nil,
                                           location: StubLocationService? = nil) -> HomeViewModel {
        let suite = "HomeViewModelTests.notifications"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = NotificationPreferenceStore(defaults: defaults)
        var prefs = NotificationPreferences()
        prefs.isEnabled = enabled
        prefs.quietHours.enabled = false
        store.save(prefs)
        let morningStore = MorningBriefingStore(defaults: defaults)
        morningStore.save(morning ?? MorningBriefingSettings())
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: hour))!
        let coordinator = NotificationCoordinator(scheduler: scheduler, store: store, morningStore: morningStore,
                                                  log: InMemoryNotificationLog(), now: { now }, timeZone: { calendar.timeZone })
        let container = DependencyContainer(speech: speech ?? PreviewSpeechService(), speechRecognizer: StubRecognizer(),
                                            location: location ?? StubLocationService(.resolved(MockWeatherData.istanbul)),
                                            notifications: coordinator,
                                            liveRepository: FixedScenarioRepository(scenario: .rainyAfternoon, now: now),
                                            initialDemoScenario: demo, now: { now })
        return HomeViewModel(container: container, defaults: defaults)
    }

    // MARK: - Morning briefing

    func testMorningGreetingShownOncePerDay() async {
        let vm = makeNotificationViewModel(scheduler: StubScheduler(status: .notDetermined), demo: .rainyAfternoon,
                                           enabled: false, hour: 8)
        await vm.onAppear()
        XCTAssertTrue(vm.isMorningBriefing)
        XCTAssertEqual(vm.briefing?.sentences.first, "Günaydın! Ben Pofuduk.", "the first forecast of all")
        await vm.refresh()
        XCTAssertFalse(vm.isMorningBriefing, "Only the first opening of the day gets the greeting")
    }

    /// iOS opens the app by itself for the background refresh: "Günaydın" waits for somebody who hears it.
    func testNothingIsSaidOffScreen() async {
        let speech = PreviewSpeechService()
        let vm = makeNotificationViewModel(scheduler: StubScheduler(status: .notDetermined), enabled: false, hour: 8, speech: speech)
        vm.isOnScreen = false
        await vm.onAppear()
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertFalse(vm.isMorningBriefing)
        XCTAssertEqual(speech.spokenHistory, [])

        vm.isOnScreen = true
        await vm.sceneDidBecomeActive()
        XCTAssertTrue(vm.isMorningBriefing)
        XCTAssertEqual(speech.spokenHistory, [vm.track.sentences])
    }

    /// Nor is it used up while the map covers him.
    func testTheGreetingWaitsBehindTheRainMap() async {
        let speech = PreviewSpeechService()
        let vm = makeNotificationViewModel(scheduler: StubScheduler(status: .notDetermined), enabled: false, hour: 8, speech: speech)
        vm.isOnScreen = false
        await vm.onAppear()
        vm.isOnScreen = true
        vm.openRainMap()
        await vm.sceneDidBecomeActive()
        XCTAssertFalse(vm.isMorningBriefing)
        XCTAssertEqual(speech.spokenHistory, [])

        vm.showRainMap = false
        await vm.sceneDidBecomeActive()
        XCTAssertTrue(vm.isMorningBriefing)
        XCTAssertEqual(speech.spokenHistory, [vm.track.sentences])
    }

    func testNoMorningGreetingBeforeChosenTime() async {
        var m = MorningBriefingSettings()
        m.minuteOfDay = 9 * 60
        let vm = makeNotificationViewModel(scheduler: StubScheduler(status: .notDetermined), demo: .sunny,
                                           enabled: false, hour: 8, morning: m)
        await vm.onAppear()
        XCTAssertFalse(vm.isMorningBriefing)
    }

    func testTextOnlyMorningGreeting() async {
        var m = MorningBriefingSettings()
        m.speaksAutomatically = false
        let speech = PreviewSpeechService()
        let vm = makeNotificationViewModel(scheduler: StubScheduler(status: .notDetermined), demo: .sunny,
                                           enabled: false, hour: 8, morning: m, speech: speech)
        await vm.onAppear()
        XCTAssertTrue(vm.isMorningBriefing)
        XCTAssertTrue(speech.spokenSentences.isEmpty)
        XCTAssertEqual(vm.track.status, .finished, "Full text shown without speaking")
    }

    func testMorningNotificationScheduledWhenOptedIn() async throws {
        var m = MorningBriefingSettings()
        m.sendsNotification = true
        let scheduler = StubScheduler(status: .authorized)
        let vm = makeNotificationViewModel(scheduler: scheduler, enabled: true, hour: 21, morning: m)
        await vm.onAppear()
        let n = try XCTUnwrap(scheduler.scheduled.first { $0.category == .morningBriefing })
        XCTAssertEqual(n.title, "Günaydın! ☀️")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        XCTAssertEqual(calendar.dateComponents([.day, .hour, .minute], from: n.fireDate), DateComponents(day: 15, hour: 7, minute: 30))
    }

    /// The time of the morning has nothing to do with the forecast: the mornings are planned, the rain planned earlier is not lost.
    func testMorningsArePlannedWithoutAForecast() async throws {
        let (coordinator, scheduler) = try makeCoordinator()
        await coordinator.setEnabled(true)
        await scheduler.replacePending(with: [PlannedNotification(id: "rain", category: .rainSoon, fireDate: Self.noon.addingTimeInterval(3600),
                                                                  title: "", body: "", isTimeSensitive: false)], morningsOnly: false, now: Self.noon)
        await coordinator.setMorningNotification(true)
        XCTAssertTrue(coordinator.sendsMorningNotification)
        XCTAssertEqual(scheduler.scheduled.map(\.category), [.rainSoon] + Array(repeating: .morningBriefing, count: 7))
        XCTAssertEqual(coordinator.lastPlanned.count, 1, "Of the mornings only the next one is listed")
        await coordinator.update { $0.enabledCategories = [] }
        XCTAssertEqual(Set(scheduler.scheduled.map(\.category)), [.morningBriefing], "A type switched off does not come")
        await coordinator.setEnabled(false)
        XCTAssertFalse(coordinator.sendsMorningNotification, "The switch shows what really happens")
        XCTAssertTrue(scheduler.scheduled.isEmpty)
    }

    /// Allowed again in the iOS settings: the app notices when it comes back.
    func testPermissionChangedInTheSystemSettings() async throws {
        let (coordinator, scheduler) = try makeCoordinator()
        await coordinator.setMorningNotification(true)
        scheduler.status = .denied
        await coordinator.refreshPermission()
        XCTAssertFalse(coordinator.sendsMorningNotification)
        XCTAssertTrue(scheduler.scheduled.isEmpty)
        scheduler.status = .authorized
        await coordinator.refreshPermission()
        XCTAssertTrue(coordinator.sendsMorningNotification)
        XCTAssertEqual(scheduler.scheduled.count, 7)
    }

    /// The wheel of the time picker changes the time many times a second: only the last one counts.
    func testQuickChangesLeaveOnlyTheLastTime() async throws {
        let (coordinator, scheduler) = try makeCoordinator()
        await coordinator.setMorningNotification(true)
        scheduler.isSlow = true
        let changes = (0..<20).map { minute in Task { await coordinator.updateMorning { $0.minuteOfDay = 8 * 60 + minute } } }
        for change in changes { await change.value }
        XCTAssertFalse(scheduler.overlapped)
        XCTAssertEqual(scheduler.scheduled.count, 7)
        XCTAssertTrue(scheduler.scheduled.allSatisfy { $0.id.hasSuffix("-\(coordinator.morning.minuteOfDay)") })
    }

    func testTheMorningFollowsTheClockOfThePhone() throws {
        let now = Date()
        func trigger(_ category: NotificationCategory, after seconds: TimeInterval) -> UNNotificationTrigger {
            UserNotificationService.trigger(for: PlannedNotification(id: "x", category: category, fireDate: now.addingTimeInterval(seconds),
                                                                     title: "", body: "", isTimeSensitive: false), now: now)
        }
        let morning = try XCTUnwrap(trigger(.morningBriefing, after: 7200) as? UNCalendarNotificationTrigger)
        let next = try XCTUnwrap(morning.nextTriggerDate())
        XCTAssertEqual(next.timeIntervalSince(now), 7200, accuracy: 61)
        XCTAssertTrue(trigger(.morningBriefing, after: 2) is UNTimeIntervalNotificationTrigger, "Its minute has already begun")
        XCTAssertTrue(trigger(.rainSoon, after: 7200) is UNTimeIntervalNotificationTrigger)
    }

    private static let noon = Date(timeIntervalSince1970: 1_794_646_800) // 14 November 2026, 12:00 in Istanbul

    private func makeCoordinator() throws -> (NotificationCoordinator, StubScheduler) {
        let suite = "HomeViewModelTests.coordinator"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let scheduler = StubScheduler(status: .notDetermined)
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Istanbul"))
        return (NotificationCoordinator(scheduler: scheduler, store: NotificationPreferenceStore(defaults: defaults),
                                        morningStore: MorningBriefingStore(defaults: defaults), log: InMemoryNotificationLog(),
                                        now: { Self.noon }, timeZone: { zone }), scheduler)
    }

    func testLiveForecastSchedulesRainNotification() async throws {
        let scheduler = StubScheduler(status: .authorized)
        let vm = makeNotificationViewModel(scheduler: scheduler, enabled: true)
        await vm.onAppear()
        let rain = try XCTUnwrap(scheduler.scheduled.first { $0.category == .rainSoon })
        XCTAssertTrue(rain.body.contains("yağmur bekleniyor"), rain.body)
        XCTAssertTrue(rain.body.contains("Kaynak:"), "Source is always stated")
    }

    func testDemoDataNeverSchedulesNotifications() async {
        let scheduler = StubScheduler(status: .authorized)
        let vm = makeNotificationViewModel(scheduler: scheduler, demo: .rainyAfternoon, enabled: true)
        await vm.onAppear()
        XCTAssertTrue(scheduler.scheduled.isEmpty)
    }

    func testNotificationPermissionDeniedKeepsFeatureOff() async {
        let scheduler = StubScheduler(status: .notDetermined, grantOnRequest: false)
        let vm = makeNotificationViewModel(scheduler: scheduler, enabled: false)
        await vm.onAppear()
        await vm.notifications.setEnabled(true)
        XCTAssertEqual(scheduler.requests, 1, "Permission asked only when the user turns it on")
        XCTAssertFalse(vm.notifications.preferences.isEnabled)
        XCTAssertEqual(vm.notifications.permission, .denied)
        XCTAssertTrue(scheduler.scheduled.isEmpty)
    }

    // MARK: - Personalization

    private func makePersonalizedViewModel(speech: PreviewSpeechService, location: StubLocationService,
                                           matchDay: MatchDayService? = nil) -> HomeViewModel {
        let suite = "HomeViewModelTests.personalization"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: 13))!
        let container = DependencyContainer(speech: speech, speechRecognizer: StubRecognizer(), location: location,
                                            preferencesStore: UserPreferencesStore(defaults: defaults),
                                            liveRepository: FixedScenarioRepository(scenario: .rainyAfternoon, now: now),
                                            matchDay: matchDay, now: { now })
        return HomeViewModel(container: container, defaults: defaults)
    }

    // MARK: Realistic voice

    private func makeVoiceViewModel(_ voice: StubRealisticVoice?, defaults: UserDefaults) -> HomeViewModel {
        let now = ISO8601DateFormatter().date(from: "2026-11-14T10:00:00Z")!
        let container = DependencyContainer(speech: PreviewSpeechService(), realisticVoice: voice, speechRecognizer: StubRecognizer(),
                                            location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                            preferencesStore: UserPreferencesStore(defaults: defaults),
                                            liveRepository: FixedScenarioRepository(scenario: .rainyAfternoon, now: now),
                                            now: { now })
        return HomeViewModel(container: container, defaults: defaults)
    }

    func testTheRealisticVoiceFollowsItsSetting() async {
        let defaults = UserDefaults(suiteName: "voice-\(UUID().uuidString)")!
        let without = makeVoiceViewModel(nil, defaults: defaults)
        XCTAssertFalse(without.offersRealisticVoice, "not without the model")
        XCTAssertTrue(without.usesPhoneVoice, "whatever the setting says")

        let voice = StubRealisticVoice()
        let vm = makeVoiceViewModel(voice, defaults: defaults)
        XCTAssertTrue(vm.offersRealisticVoice)
        XCTAssertTrue(voice.isOn, "on until the user turns it off")
        XCTAssertEqual(voice.turns, [])
        XCTAssertFalse(vm.usesPhoneVoice, "Settings hides the phone's voices and their tone")
        XCTAssertFalse(vm.canImproveVoice, "a better system voice would not be heard")
        vm.updatePreferences { $0.realisticVoice = false }
        XCTAssertEqual(voice.turns, [false])
        XCTAssertTrue(vm.usesPhoneVoice)
        XCTAssertTrue(vm.canImproveVoice)
        XCTAssertFalse(makeVoiceViewModel(StubRealisticVoice(), defaults: defaults).preferences.realisticVoice, "off is kept too")
        vm.updatePreferences { $0.realisticVoice = true }
        XCTAssertEqual(voice.turns, [false, true])
        vm.updatePreferences { $0.speechRateMultiplier = 1.1 }
        XCTAssertEqual(voice.turns, [false, true], "other settings leave it alone")
        XCTAssertFalse(vm.realisticVoiceFailed)
        XCTAssertFalse(vm.usesPhoneVoice)
        voice.isUsable = false
        voice.onUsableChange?()
        XCTAssertTrue(vm.realisticVoiceFailed)
        XCTAssertTrue(vm.usesPhoneVoice, "it speaks now, so it can be chosen")

        let next = StubRealisticVoice()
        let reopened = makeVoiceViewModel(next, defaults: defaults)
        XCTAssertTrue(next.isOn, "the setting is kept")
        XCTAssertEqual(next.turns, [], "only the user's own change counts as another try")
        await reopened.onAppear()
        XCTAssertEqual(next.preparations, 1)
        reopened.updatePreferences { $0.realisticVoice = false }
        next.isUsable = false
        next.onUsableChange?()
        XCTAssertFalse(reopened.realisticVoiceFailed, "nothing to report about a voice that is off")
        XCTAssertEqual(next.turns, [false])
        await reopened.deleteAllData()
        XCTAssertEqual(next.turns, [false, false, true], "its files go, and it is as on the first day")
        XCTAssertTrue(next.isOn)
        XCTAssertTrue(reopened.preferences.realisticVoice)
    }

    func testTheRealisticVoiceIsNotLoadedForASilentApp() async {
        let defaults = UserDefaults(suiteName: "voice-\(UUID().uuidString)")!
        let voice = StubRealisticVoice()
        let vm = makeVoiceViewModel(voice, defaults: defaults)
        vm.toggleSound()
        await vm.onAppear()
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(voice.preparations, 0)
    }

    // MARK: Match day

    func testMatchDayIsHiddenUntilThereIsAFixturesService() async {
        let vm = makePersonalizedViewModel(speech: PreviewSpeechService(), location: StubLocationService(.resolved(MockWeatherData.istanbul)))
        await vm.onAppear()
        // The app's own setting (project.yml): empty until the owner has deployed the Worker.
        let address = Bundle.main.object(forInfoDictionaryKey: "MatchDayServiceURL") as? String ?? ""
        XCTAssertEqual(vm.offersMatchDay, !address.isEmpty)
        XCTAssertTrue(makeDemoViewModel(speech: PreviewSpeechService()).offersMatchDay, "the sample match, in debug builds")
    }

    func testWhatIsToldWhileTheWeatherLoadsGoesOn() async {
        let speech = PreviewSpeechService()
        let location = StubLocationService(.resolved(MockWeatherData.istanbul))
        let vm = makePersonalizedViewModel(speech: speech, location: location)
        let match = Briefing(sentences: ["Maç yarın, başlama saati 20.00."], restingMood: .happy, theme: .cloudy)
        location.whileResolving = { vm.present(match, aboutHome: false) }
        await vm.onAppear()
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertNotNil(vm.briefing)
        XCTAssertEqual(vm.spoken, match)
        XCTAssertEqual(vm.track.sentences, match.sentences)
        XCTAssertEqual(speech.spokenHistory, [match.sentences], "told once, not started again")
        location.resolution = .needsUserChoice(.permissionDenied)
        await vm.refresh()
        XCTAssertEqual(vm.loadState, .needsLocation)
        XCTAssertEqual(vm.track.sentences, match.sentences)
        location.whileResolving = nil
        await vm.refresh()
        XCTAssertNil(vm.spoken)
        XCTAssertNotEqual(vm.track.sentences, match.sentences)
    }

    func testAnAnswerFromBeforeThePlaceWasFoundGivesWayToTheWeather() async {
        let speech = PreviewSpeechService()
        let location = StubLocationService(.resolved(MockWeatherData.istanbul))
        let vm = makePersonalizedViewModel(speech: speech, location: location)
        let answer = Briefing(sentences: ["Önce bir konum seçmen gerekiyor."], restingMood: .happy, theme: .cloudy)
        location.whileResolving = { vm.present(answer) }
        await vm.onAppear()
        XCTAssertNil(vm.spoken)
        XCTAssertEqual(vm.track.sentences, vm.briefing?.sentences)
        // Asked again while the same place is refreshed: that answer is about the right place and goes on.
        await vm.refresh()
        XCTAssertEqual(vm.spoken, answer)
        XCTAssertEqual(vm.track.sentences, answer.sentences)
        // The sample of the voice is never kept.
        location.whileResolving = { vm.previewVoice() }
        await vm.refresh()
        XCTAssertNil(vm.spoken)
        XCTAssertEqual(vm.track.sentences, vm.briefing?.sentences)
    }

    func testTheChosenClubIsKeptToldAndDeleted() async {
        let speech = PreviewSpeechService()
        let service = MatchDayService.demo(weather: DemoWeatherRepository(scenario: .sunny), now: { Date() })
        let vm = makePersonalizedViewModel(speech: speech, location: StubLocationService(.resolved(MockWeatherData.istanbul)), matchDay: service)
        XCTAssertTrue(vm.offersMatchDay)
        XCTAssertEqual(vm.matchDay.state, .noClub)
        await vm.onAppear()
        let besiktas = ClubCatalog.bundled.match("Beşiktaş")
        vm.chooseClub(besiktas)
        await vm.matchDay.load()
        XCTAssertNotNil(besiktas)
        XCTAssertEqual(vm.preferences.favouriteClubId, besiktas?.id)
        XCTAssertEqual(vm.matchDay.report?.overview.title, "Beşiktaş – Örnekspor")
        XCTAssertNotNil(vm.matchCardSource, "sample data, and the home forecast is not")
        vm.showMatchDay = true
        XCTAssertTrue(vm.isCovered)
        vm.matchDay.narrate()
        XCTAssertEqual(vm.spoken, vm.matchDay.report?.briefing)
        await vm.deleteAllData()
        XCTAssertNil(vm.preferences.favouriteClubId)
        XCTAssertEqual(vm.matchDay.state, .noClub)
    }

    func testStyleAndSpeedPreferencesApply() async throws {
        let speech = PreviewSpeechService()
        let vm = makePersonalizedViewModel(speech: speech, location: StubLocationService(.resolved(MockWeatherData.istanbul)))
        await vm.onAppear()
        guard !vm.isMorningBriefing else { return }   // morning greeting has its own wording
        vm.stop()
        vm.updatePreferences { $0.style = .playful; $0.speechRateMultiplier = 1.2 }
        XCTAssertEqual(vm.preferences.style, .playful)
        XCTAssertEqual(vm.briefing?.sentences.last, "Ben uyardım, ıslanırsan beni suçlama!")
        vm.playOrReplay()
        XCTAssertEqual(speech.lastRate, SpeechService.defaultRate * 1.2, accuracy: 0.0001)
        vm.updatePreferences { $0.voiceIdentifier = "preview.tr" }
        XCTAssertEqual(speech.selectedVoice, "preview.tr")
        XCTAssertEqual(speech.pitch, VoiceTone.pofuduk.pitchMultiplier)
        vm.updatePreferences { $0.voiceTone = .natural }
        XCTAssertEqual(speech.pitch, 1.0)
        XCTAssertTrue(vm.canImproveVoice, "preview voice is Standart → settings shows the download hint")
    }

    // MARK: Introduction

    func testHeIntroducesHimselfOnlyOnce() async {
        let speech = PreviewSpeechService()
        let vm = makePersonalizedViewModel(speech: speech, location: StubLocationService(.resolved(MockWeatherData.istanbul)))
        await vm.onAppear()
        XCTAssertEqual(speech.spokenSentences.first, "İyi günler! Ben Pofuduk, havayı senin için kontrol ettim.")
        vm.stop()
        vm.togglePause()   // "Tekrar dinle"
        XCTAssertEqual(speech.spokenSentences.first, "İyi günler! Senin için hava durumunu inceledim.")
        await vm.refresh()
        XCTAssertEqual(speech.spokenSentences.first, "İyi günler! Senin için hava durumunu inceledim.")
        await vm.deleteAllData()
        XCTAssertEqual(vm.track.sentences.first, "İyi günler! Ben Pofuduk, havayı senin için kontrol ettim.", "a fresh start")
    }

    func testSomeoneWhoUsedAnOlderVersionKnowsHim() async {
        let speech = PreviewSpeechService()
        let location = StubLocationService(.resolved(MockWeatherData.istanbul))
        location.preference.lastPlace = MockWeatherData.istanbul
        let vm = makePersonalizedViewModel(speech: speech, location: location)
        await vm.onAppear()
        XCTAssertEqual(speech.spokenSentences.first, "İyi günler! Senin için hava durumunu inceledim.")
    }

    func testWithoutSoundHeIntroducesHimselfWhenFirstHeard() async {
        let speech = PreviewSpeechService()
        let vm = makePersonalizedViewModel(speech: speech, location: StubLocationService(.resolved(MockWeatherData.istanbul)))
        vm.toggleSound()
        await vm.onAppear()
        XCTAssertTrue(speech.spokenSentences.isEmpty)
        vm.toggleSound()
        vm.playOrReplay()
        XCTAssertEqual(speech.spokenSentences.first, "İyi günler! Ben Pofuduk, havayı senin için kontrol ettim.")
        vm.playOrReplay()
        XCTAssertEqual(speech.spokenSentences.first, "İyi günler! Senin için hava durumunu inceledim.")
    }

    func testAskedToSpeakBeforeAPlaceIsChosenHeSaysItThereOnly() async {
        let speech = PreviewSpeechService()
        let location = StubLocationService(.needsUserChoice(.permissionDenied))
        let vm = makePersonalizedViewModel(speech: speech, location: location)
        await vm.onAppear()
        vm.playOrReplay()
        XCTAssertEqual(speech.spokenSentences.first, "Merhaba! Ben Pofuduk.")
        vm.playOrReplay()
        XCTAssertEqual(speech.spokenSentences.first, "Merhaba!")
        await vm.selectPlace(MockWeatherData.istanbul)
        XCTAssertEqual(speech.spokenSentences.first, "İyi günler! Senin için hava durumunu inceledim.")
    }

    func testDeleteAllDataResetsEverything() async {
        let location = StubLocationService(.resolved(MockWeatherData.istanbul))
        let vm = makePersonalizedViewModel(speech: PreviewSpeechService(), location: location)
        await vm.onAppear()
        vm.updatePreferences { $0.style = .calm; $0.subtitleSize = .huge }
        await vm.conversation.ask("Yarın hava nasıl?")
        await vm.deleteAllData()
        XCTAssertEqual(vm.preferences, UserPreferences())
        XCTAssertEqual(location.resets, 1)
        XCTAssertTrue(vm.conversation.history.isEmpty)
        XCTAssertNil(vm.track.question)
        XCTAssertTrue(vm.isSoundOn)
    }

    func testASecondTapWhileInvitedReacts() async {
        let vm = makePersonalizedViewModel(speech: PreviewSpeechService(), location: StubLocationService(.resolved(MockWeatherData.istanbul)))
        await vm.onAppear()
        vm.stop()
        vm.tapCharacter()          // the invitation to the mini game
        XCTAssertFalse(vm.isReacting)
        vm.stop()
        vm.tapCharacter()
        XCTAssertTrue(vm.isReacting)
        XCTAssertEqual(vm.appearance.mood, .celebrating)
        XCTAssertNotNil(vm.appearance.tapReaction)
    }

    func testTapReactionGigglesAndMatchesTheLook() async {
        let speech = PreviewSpeechService()
        let vm = makeViewModel(speech: speech, demo: .sunny)
        await vm.onAppear()
        vm.stop()
        vm.tapCharacter()
        vm.stop()
        vm.tapCharacter()
        XCTAssertEqual(vm.appearance.tapReaction?.reaction, .tossGlasses, "Sunny Pofuduk wears glasses → tosses them")
        XCTAssertEqual(speech.effects, [TapReaction.laughs[0]])
        XCTAssertFalse(vm.track.sentences.contains(TapReaction.laughs[0]), "The giggle never enters the subtitles")
    }

    func testMutedTapReactsSilently() async {
        let speech = PreviewSpeechService()
        let vm = makeViewModel(speech: speech, demo: .rainyAfternoon)
        vm.toggleSound()
        await vm.onAppear()
        vm.tapCharacter()
        vm.tapCharacter()
        XCTAssertEqual(vm.appearance.tapReaction?.reaction, .twirlUmbrella)
        XCTAssertTrue(speech.effects.isEmpty)
    }

    // MARK: - MGM official warnings

    struct StubAlerts: WeatherAlertRepository {
        let availability: WarningAvailability
        func warnings(for place: Place, at date: Date) async -> WarningAvailability { availability }
    }

    func testVerifiedWarningShowsBannerWarningModeAndComesFirst() async throws {
        let speech = PreviewSpeechService()
        let now = Date()
        let w = OfficialWarning(id: "w", level: .orange, hazard: "Kuvvetli yağış", description: "Dikkat.",
                                provinces: ["İstanbul"], validFrom: now.addingTimeInterval(-3600),
                                validUntil: now.addingTimeInterval(3600), sourceURL: MGMOfficialPage.warnings)
        let defaults = UserDefaults(suiteName: "HomeViewModelTests")!
        defaults.removePersistentDomain(forName: "HomeViewModelTests")
        let container = DependencyContainer(speech: speech, speechRecognizer: StubRecognizer(),
                                            location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                            alertRepository: StubAlerts(availability: .available([w])),
                                            liveRepository: DemoLikeRepository())
        let vm = HomeViewModel(container: container, defaults: defaults)
        await vm.onAppear()
        XCTAssertEqual(vm.activeWarnings.map(\.id), ["w"])
        let firstFact = try XCTUnwrap(vm.briefing?.sentences.firstIndex { $0.contains("MGM tarafından turuncu") })
        XCTAssertLessThanOrEqual(firstFact, 2, "Warning is prioritized at the start of the briefing")
        vm.stop()
        XCTAssertEqual(vm.appearance.mood, .warning)
    }

    func testUnavailableMGMSourceOffersOfficialPage() async {
        let vm = makeViewModel(speech: PreviewSpeechService())
        await vm.onAppear()
        guard case .unavailable(_, let page)? = vm.warningAvailability else { return XCTFail() }
        XCTAssertEqual(page, MGMOfficialPage.warnings)
    }

    func testAPlaceAbroadIsSentToItsOwnOfficialWarnings() async {
        let augsburg = Place(name: "Augsburg", province: "Bavyera", coordinate: Coordinate(latitude: 48.37, longitude: 10.90),
                             timeZoneIdentifier: "Europe/Berlin", source: .manual)
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)))
        await vm.selectPlace(augsburg)
        XCTAssertEqual(vm.snapshot?.place.name, "Augsburg")
        XCTAssertEqual(vm.warningAvailability, .unavailable(reason: OfficialWarningSource.abroad.reason,
                                                            officialPage: OfficialWarningSource.abroad.page))
    }

    // MARK: - Travel

    func testTravelQuestionAnswersForDestination() async {
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), now: Self.afternoon)
        await vm.onAppear()
        await vm.conversation.ask("Yarın Bursa'ya gideceğim. Hava nasıl?")
        XCTAssertTrue(vm.spoken?.fullText.hasPrefix("Yarın Bursa'da hava") == true, vm.spoken?.fullText ?? "")
    }

    func testTravelQuestionWithoutDestination() async {
        let vm = makeDemoViewModel(speech: PreviewSpeechService())
        await vm.onAppear()
        await vm.conversation.ask("Yarın tatile gideceğim")
        XCTAssertEqual(vm.spoken?.sentences.first, "Nereye gideceğini anlayamadım.")
    }

    func testAPlaceThatCannotBeFoundIsSaidSo() async {
        let vm = makeDemoViewModel(speech: PreviewSpeechService())
        await vm.onAppear()
        await vm.conversation.ask("Yarın Atlantis'e gideceğim")
        XCTAssertEqual(vm.spoken?.sentences.first, "Atlantis için bir yer bulamadım.")
    }

    func testAPlaceOutsideTheListsIsLookedUpAndNamed() async {
        let kadikoy = Place(name: "İstanbul", district: "Kadıköy", province: "İstanbul",
                            coordinate: Coordinate(latitude: 40.99, longitude: 29.03),
                            timeZoneIdentifier: "Europe/Istanbul", source: .manual)
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), places: [kadikoy])
        await vm.onAppear()
        await vm.conversation.ask("Kadıköy'de hava nasıl?")
        XCTAssertEqual(vm.spoken?.sentences.first, "Kadıköy için bakıyorum.", vm.spoken?.fullText ?? "")
    }

    func testAWordThatOnlyLooksLikeAPlaceIsAnsweredNormally() async {
        let vm = makeDemoViewModel(speech: PreviewSpeechService())
        await vm.onAppear()
        await vm.conversation.ask("Dışarı çıkacağım da hava nasıl?")
        XCTAssertFalse(vm.spoken?.fullText.contains("bulamadım") == true, vm.spoken?.fullText ?? "")
    }

    func testTravelScreenMultiDayTripAndSpeak() async throws {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        await vm.onAppear()
        let travel = vm.travel
        travel.select(TurkishProvinces.search("Antalya")[0].place)
        travel.hasReturn = true
        travel.returnDate = Calendar.current.date(byAdding: .day, value: 1, to: travel.departure)!
        await travel.show()
        let summary = try XCTUnwrap(travel.summary)
        XCTAssertEqual(summary.destination.name, "Antalya")
        XCTAssertEqual(summary.days.count, 2)
        travel.speak()
        XCTAssertEqual(speech.spokenSentences, summary.briefing.sentences)
    }

    func testMicrophoneDeniedExplainsAndDoesNotListen() async {
        let recognizer = StubRecognizer()
        recognizer.authorized = false
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), recognizer: recognizer)
        await vm.conversation.toggleListening()
        XCTAssertFalse(vm.conversation.isListening)
        XCTAssertNotNil(vm.conversation.microphoneMessage)
    }

    func testVoiceQuestionShowsListeningThenAnswers() async throws {
        let recognizer = StubRecognizer()
        recognizer.isOnDeviceSupported = false
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), recognizer: recognizer)
        await vm.onAppear()
        await vm.conversation.toggleListening()
        XCTAssertTrue(vm.conversation.isListening)
        XCTAssertEqual(vm.appearance.mood, .listening)
        XCTAssertNotNil(vm.conversation.microphoneMessage, "Server-based recognition must be disclosed")
        recognizer.onResult?("Bugün şemsiye gerekir mi", true)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(vm.conversation.isListening)
        XCTAssertTrue(vm.spoken?.fullText.lowercased().contains("şemsiye") == true, vm.spoken?.fullText ?? "")
    }

    func testMicrophoneStartFailureExplainsAndReleasesRecognizer() async {
        let recognizer = StubRecognizer()
        recognizer.startError = URLError(.unknown)
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), recognizer: recognizer)
        await vm.conversation.toggleListening()
        XCTAssertFalse(vm.conversation.isListening)
        XCTAssertGreaterThan(recognizer.stopCount, 0, "A failed start must release the microphone")
        XCTAssertTrue(vm.conversation.microphoneMessage?.contains("kullanılamıyor") == true)
    }

    func testNothingHeardSaysSoAndKeepsPartialText() async {
        let recognizer = StubRecognizer()
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), recognizer: recognizer)
        await vm.conversation.toggleListening()
        recognizer.onResult?("", true)
        XCTAssertFalse(vm.conversation.isListening)
        XCTAssertTrue(vm.conversation.microphoneMessage?.contains("duyamadım") == true)

        // A recognition error after partial results ends with empty text: what was heard is kept.
        await vm.conversation.toggleListening()
        recognizer.onResult?("Yarın hava", false)
        recognizer.onResult?("", true)
        XCTAssertFalse(vm.conversation.isListening)
        XCTAssertFalse(vm.conversation.microphoneMessage?.contains("duyamadım") == true)
    }

    func testOpeningAGameClosesTheMicrophoneWithoutSending() async throws {
        let openings: [(String, @MainActor (HomeViewModel) -> Void)] = [("quiz", { $0.openQuiz() }), ("sky world", { $0.openSkyWorld() })]
        for (name, open) in openings {
            let recognizer = StubRecognizer()
            let vm = makeDemoViewModel(speech: PreviewSpeechService(), recognizer: recognizer)
            await vm.onAppear()
            await vm.conversation.toggleListening()
            recognizer.onResult?("Yarın hava", false)
            let stops = recognizer.stopCount

            open(vm)
            XCTAssertFalse(vm.conversation.isListening, name)
            XCTAssertGreaterThan(recognizer.stopCount, stops, "\(name): the microphone is released")
            XCTAssertEqual(vm.conversation.inputText, "Yarın hava", "\(name): what was heard stays in the field")

            recognizer.onResult?("Yarın hava nasıl", true)   // a result that arrives late changes nothing
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertTrue(vm.conversation.history.isEmpty, "\(name): nothing was asked")
        }
    }

    func testAGameOpenedDuringThePermissionQuestionNeverStartsTheMicrophone() async {
        let recognizer = StubRecognizer()
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), recognizer: recognizer)
        await vm.onAppear()
        recognizer.duringAuthorization = { vm.openQuiz() }
        await vm.conversation.toggleListening()
        XCTAssertFalse(vm.conversation.isListening)
        XCTAssertNil(recognizer.onResult, "the recognizer was never started")
    }

    func testAskingAnotherWayOrAskingToHearHimClosesTheMicrophone() async {
        let recognizer = StubRecognizer()
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech, recognizer: recognizer)
        await vm.onAppear()

        await vm.conversation.toggleListening()
        await vm.conversation.ask("Yarın hava nasıl?")
        XCTAssertFalse(vm.conversation.isListening)
        XCTAssertEqual(vm.conversation.history.count, 2, "the typed question only")

        await vm.conversation.toggleListening()
        vm.togglePause()
        XCTAssertFalse(vm.conversation.isListening)
    }

    func testOpeningNothingWhileNotListeningLeavesTheAudioSessionAlone() async {
        let recognizer = StubRecognizer()
        let vm = makeDemoViewModel(speech: PreviewSpeechService(), recognizer: recognizer)
        await vm.onAppear()
        vm.openQuiz()
        XCTAssertEqual(recognizer.stopCount, 0)
    }

    private func makeLiveViewModel(location: StubLocationService,
                                   repository: WeatherRepository = DemoLikeRepository(),
                                   speech: PreviewSpeechService? = nil,
                                   now: @escaping () -> Date = { Date() }) -> HomeViewModel {
        let defaults = UserDefaults(suiteName: "HomeViewModelTests")!
        defaults.removePersistentDomain(forName: "HomeViewModelTests")
        let container = DependencyContainer(speech: speech ?? PreviewSpeechService(), location: location,
                                            liveRepository: repository, widgetDefaults: defaults, now: now)
        return HomeViewModel(container: container, defaults: defaults)
    }

    func testFirstLaunchExplainsBeforeAskingPermission() async {
        let location = StubLocationService(.needsPermissionExplanation)
        let vm = makeLiveViewModel(location: location)
        await vm.onAppear()
        XCTAssertEqual(vm.loadState, .needsLocation)
        XCTAssertEqual(vm.locationPrompt, .explanation)
        XCTAssertEqual(location.permissionRequests, 0, "System prompt only after the user agrees")
        XCTAssertNil(vm.snapshot)
        XCTAssertFalse(vm.briefing?.fullText.contains("derece") == true)
    }

    func testPermissionDeniedOffersAlternatives() async {
        let vm = makeLiveViewModel(location: StubLocationService(.needsUserChoice(.permissionDenied)))
        await vm.onAppear()
        XCTAssertEqual(vm.locationPrompt, .issue(.permissionDenied))
    }

    func testComingBackToTheAppAfterALocationFailureTriesAgain() async {
        let location = StubLocationService(.needsUserChoice(.permissionDenied))
        let vm = makeLiveViewModel(location: location)
        await vm.onAppear()
        XCTAssertEqual(vm.locationPrompt, .issue(.permissionDenied))
        // The permission is fine after all (back from iOS Settings, or the failure was momentary).
        location.resolution = .resolved(MockWeatherData.istanbul)
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertNil(vm.locationPrompt, "The failure sheet goes away once the place is found")
        XCTAssertEqual(vm.snapshot?.place.name, MockWeatherData.istanbul.name)
    }

    func testComingBackWithTheSameFailureKeepsTheSheet() async {
        let location = StubLocationService(.needsUserChoice(.permissionDenied))
        let vm = makeLiveViewModel(location: location)
        await vm.onAppear()
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.loadState, .needsLocation)
        XCTAssertEqual(vm.locationPrompt, .issue(.permissionDenied))
    }

    /// Wi-Fi switched on again: the weather comes without a tap. Still offline, he does not say so at every return to the app.
    func testComingBackAfterAFailedForecastTriesAgainAndSpeaksOnlyWhenItWorks() async {
        let now = Self.afternoon()
        let repository = OfflineRepository(now: now)
        let speech = PreviewSpeechService()
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: speech, now: { now })
        await vm.onAppear()
        XCTAssertTrue(vm.isFailed)
        XCTAssertEqual(speech.spokenHistory.count, 1, "the first time he says it")
        vm.stop()

        await vm.sceneDidBecomeActive()
        XCTAssertTrue(vm.isFailed)
        XCTAssertEqual(speech.spokenHistory.count, 1)
        XCTAssertEqual(speech.spokenSentences, [], "silent")
        XCTAssertFalse(vm.isPreparingSpeech)
        XCTAssertEqual(vm.track.currentSentence, vm.briefing?.sentences.first, "the text is there")

        repository.isOffline = false
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertEqual(speech.spokenHistory.count, 2)
        XCTAssertEqual(speech.spokenSentences, vm.briefing?.sentences)
    }

    /// His voice is still being loaded: what he was about to say is out of date before anyone heard it.
    func testTheWeatherTakesThePlaceOfAnUnheardFailure() async {
        let now = Self.afternoon()
        let repository = OfflineRepository(now: now)
        let speech = PreviewSpeechService()
        speech.dropsUtterances = true
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: speech, now: { now })
        await vm.onAppear()
        XCTAssertTrue(vm.isFailed)
        XCTAssertTrue(vm.isPreparingSpeech)
        await vm.retryIfFailed()
        XCTAssertTrue(vm.isFailed)
        XCTAssertEqual(speech.spokenHistory.count, 2, "nobody heard it yet")

        repository.isOffline = false
        await vm.retryIfFailed()
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertEqual(speech.spokenHistory.count, 3)
        XCTAssertEqual(speech.spokenHistory.last, vm.track.sentences)
    }

    /// The connection comes back during a quiz, or while his invitation waits for an answer: the weather follows afterwards.
    func testTheConnectionIsRememberedWhileSomethingElseIsOpen() async {
        let now = Self.afternoon()
        let repository = OfflineRepository(now: now)
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: PreviewSpeechService(), now: { now })
        await vm.onAppear()
        vm.stop()
        vm.showQuiz = true
        repository.isOffline = false
        await vm.retryIfFailed()
        XCTAssertTrue(vm.isFailed, "nothing starts talking behind the quiz")
        vm.showQuiz = false
        vm.tapCharacter()
        XCTAssertEqual(vm.adventure.stage, .invitation)
        await vm.becameFree()
        XCTAssertEqual(vm.adventure.stage, .invitation, "its buttons stay")
        XCTAssertTrue(vm.isFailed)

        vm.stop()
        vm.adventure.decline()
        await vm.becameFree()
        XCTAssertEqual(vm.loadState, .loaded)
    }

    /// The server is down, not the connection: one more try, not one after the other.
    func testAFailedRetryWaitsForTheNextNews() async {
        let now = Self.afternoon()
        let repository = OfflineRepository(now: now)
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: PreviewSpeechService(), now: { now })
        await vm.onAppear()
        await vm.retryIfFailed()   // he is still saying that there is no forecast
        vm.stop()
        await vm.becameFree()
        XCTAssertTrue(vm.isFailed)
        repository.isOffline = false
        await vm.becameFree()
        XCTAssertTrue(vm.isFailed, "nothing new was heard")
        await vm.retryIfFailed()
        XCTAssertEqual(vm.loadState, .loaded)
    }

    /// Without sound the answer is only read, so nothing shows how long: the weather's cards come, the text stays.
    func testAnAnswerAboutAnotherPlaceStaysWhenTheWeatherComes() async throws {
        let now = Self.afternoon()
        let repository = OfflineRepository(now: now)
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: PreviewSpeechService(), now: { now })
        await vm.onAppear()
        vm.toggleSound()
        let theme = try XCTUnwrap(vm.briefing).theme
        vm.present(Briefing(sentences: ["Ankara'da yarın hava açık."], restingMood: .happy, theme: theme), aboutHome: false)
        repository.isOffline = false
        await vm.retryIfFailed()
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertEqual(vm.track.sentences, ["Ankara'da yarın hava açık."])
    }

    /// Without a home forecast he can still tell about another place: closing Control Center does not take that away.
    func testTheRetryOnReturnDoesNotCutOffAnAnswer() async throws {
        let now = Self.afternoon()
        let repository = OfflineRepository(now: now)
        let speech = PreviewSpeechService()
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: speech, now: { now })
        await vm.onAppear()
        let theme = try XCTUnwrap(vm.briefing).theme
        vm.present(Briefing(sentences: ["Ankara'da yarın hava açık."], restingMood: .happy, theme: theme))
        repository.isOffline = false

        await vm.sceneDidBecomeActive()
        XCTAssertTrue(vm.isFailed)
        XCTAssertEqual(speech.spokenSentences, ["Ankara'da yarın hava açık."])

        vm.stop()
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.loadState, .loaded, "nothing is being told any more")
    }

    // MARK: Questions without a home forecast

    /// Only the forecast is missing: he says so instead of asking for a place, and tries it again for every question.
    func testAQuestionWithoutAForecastIsAboutTheHomePlace() async {
        let now = Self.afternoon()
        let repository = OfflineRepository(now: now)
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, now: { now })
        await vm.onAppear()
        XCTAssertTrue(vm.isFailed)
        XCTAssertEqual(vm.longRange.place()?.name, MockWeatherData.istanbul.name)
        await vm.conversation.ask("Yarın hava nasıl?")
        XCTAssertEqual(vm.spoken?.sentences.first, "Üzgünüm, şu an hava durumu bilgisine ulaşamadım.")
        XCTAssertEqual(vm.track.question, "Yarın hava nasıl?")

        repository.isOffline = false
        await vm.conversation.ask("Yarın hava nasıl?")
        XCTAssertTrue(vm.spoken?.sentences.first?.hasPrefix("Yarın İstanbul'da") == true, vm.spoken?.fullText ?? "")
    }

    func testAQuestionWaitsUntilThePlaceIsFound() async {
        let now = Self.afternoon()
        let location = StubLocationService(.resolved(MockWeatherData.istanbul))
        location.isSearching = true
        let speech = PreviewSpeechService()
        let vm = makeLiveViewModel(location: location, repository: DemoLikeRepository(now: now), speech: speech, now: { now })
        let first = Task { await vm.onAppear() }
        await eventually { vm.loadState == .loading }
        await vm.conversation.ask("Merhaba")
        XCTAssertEqual(vm.spoken?.sentences.first, "Merhaba!", "needs no place")
        let before = speech.spokenHistory.count
        let question = Task { await vm.conversation.ask("Yarın hava nasıl?") }
        await eventually { vm.conversation.isThinking }
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(vm.appearance.mood, .thinking)
        XCTAssertEqual(speech.spokenHistory.count, before)

        location.isSearching = false
        await first.value
        await question.value
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertTrue(vm.spoken?.sentences.first?.hasPrefix("Yarın İstanbul'da") == true, vm.spoken?.fullText ?? "")
        XCTAssertEqual(vm.track.sentences, vm.spoken?.sentences)
        XCTAssertEqual(speech.spokenHistory.count, before + 1, "the weather is not begun and cut off")
    }

    /// The greeting comes once a day: it is not used up unheard.
    func testTheGreetingWaitsWhileAQuestionIsAnswered() async {
        let location = StubLocationService(.resolved(MockWeatherData.istanbul))
        location.isSearching = true
        let vm = makeNotificationViewModel(scheduler: StubScheduler(status: .notDetermined), enabled: false, hour: 8, location: location)
        let first = Task { await vm.onAppear() }
        await eventually { vm.loadState == .loading }
        let question = Task { await vm.conversation.ask("Yarın hava nasıl?") }
        await eventually { vm.conversation.isThinking }
        location.isSearching = false
        await first.value
        await question.value
        XCTAssertEqual(vm.track.question, "Yarın hava nasıl?")
        XCTAssertFalse(vm.isMorningBriefing)
        XCTAssertFalse(vm.isWaking)
        XCTAssertTrue(vm.notifications.shouldGreet(timeZone: MockWeatherData.istanbul.timeZone))
    }

    /// Another place was chosen, and is still being looked for.
    func testAQuestionIsNotAboutThePlaceThatWasLeft() async {
        let now = Self.afternoon()
        for isDevice in [false, true] {
            let repository = OfflineRepository(now: now)
            let location = StubLocationService(.resolved(MockWeatherData.istanbul))
            let vm = makeLiveViewModel(location: location, repository: repository, now: { now })
            await vm.onAppear()
            XCTAssertTrue(vm.isFailed)
            repository.isOffline = false
            location.resolution = .resolved(TurkishProvinces.search("Ankara")[0].place)
            location.isSearching = true
            let next = Task {
                if isDevice { await vm.allowDeviceLocation() } else { await vm.useApproximateLocation() }
            }
            await eventually { vm.loadState == .loading }
            let question = Task { await vm.conversation.ask("Yarın hava nasıl?") }
            await eventually { vm.conversation.isThinking }
            location.isSearching = false
            await next.value
            await question.value
            XCTAssertTrue(vm.spoken?.sentences.first?.hasPrefix("Yarın Ankara'da") == true, vm.spoken?.fullText ?? "")
        }
    }

    func testAQuestionIsNotAboutTheDeletedPlace() async {
        let location = StubLocationService(.resolved(MockWeatherData.istanbul))
        let vm = makePersonalizedViewModel(speech: PreviewSpeechService(), location: location)
        await vm.selectPlace(TurkishProvinces.search("Ankara")[0].place)
        XCTAssertEqual(vm.snapshot?.place.name, "Ankara")
        location.isSearching = true
        let deletion = Task { await vm.deleteAllData() }
        await eventually { vm.loadState == .loading }
        XCTAssertNil(vm.snapshot)
        XCTAssertNil(vm.conversation.currentPlace())
        let question = Task { await vm.conversation.ask("Yarın hava nasıl?") }
        await eventually { vm.conversation.isThinking }
        location.isSearching = false
        await deletion.value
        await question.value
        XCTAssertTrue(vm.spoken?.sentences.first?.hasPrefix("Yarın İstanbul'da") == true, vm.spoken?.fullText ?? "")
    }

    func testAQuestionDoesNotWaitForeverForThePlace() async {
        let location = StubLocationService(.resolved(MockWeatherData.istanbul))
        location.isSearching = true
        let vm = makeLiveViewModel(location: location)
        vm.conversation.placePatience = .milliseconds(100)
        let first = Task { await vm.onAppear() }
        await eventually { vm.loadState == .loading }
        await vm.conversation.ask("Yarın hava nasıl?")
        XCTAssertEqual(vm.loadState, .loading)
        XCTAssertEqual(vm.spoken?.sentences.first, "Önce bir konum seçmen gerekiyor.")
        location.isSearching = false
        await first.value
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertNil(vm.spoken, "a place was found after all")
    }

    func testWithoutAnyPlaceTheQuestionAsksForOne() async {
        let location = StubLocationService(.needsUserChoice(.permissionDenied))
        location.isSearching = true
        let vm = makeLiveViewModel(location: location, repository: FailingRepository())
        let first = Task { await vm.onAppear() }
        await eventually { vm.loadState == .loading }
        let question = Task { await vm.conversation.ask("Yarın hava nasıl?") }
        await eventually { vm.conversation.isThinking }
        location.isSearching = false
        await first.value
        await question.value
        XCTAssertEqual(vm.loadState, .needsLocation)
        XCTAssertEqual(vm.spoken?.sentences.first, "Önce bir konum seçmen gerekiyor.")

        // The place of before is forgotten together with its forecast.
        await vm.selectPlace(TurkishProvinces.search("Bursa")[0].place)
        XCTAssertTrue(vm.isFailed)
        XCTAssertEqual(vm.conversation.currentPlace()?.name, "Bursa")
        location.reset()
        await vm.refresh()
        XCTAssertEqual(vm.loadState, .needsLocation)
        XCTAssertNil(vm.conversation.currentPlace())
        XCTAssertNil(vm.longRange.place())
    }

    /// His own request for the answer failed, the one of the home screen did not.
    func testUlasamadimMakesRoomForTheLoadedWeather() async {
        let now = Self.afternoon()
        let repository = HeldRepository(heldPlace: MockWeatherData.istanbul.name, now: now)
        let speech = PreviewSpeechService()
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: speech, now: { now })
        let first = Task { await vm.onAppear() }
        await eventually { repository.isHolding }
        await vm.conversation.ask("Yarın hava nasıl?")
        XCTAssertEqual(vm.spoken?.sentences.first, "Üzgünüm, şu an hava durumu bilgisine ulaşamadım.")
        repository.letGo()
        await first.value
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertNil(vm.spoken)
        XCTAssertEqual(vm.track.sentences, vm.briefing?.sentences)
        XCTAssertEqual(speech.spokenSentences, vm.briefing?.sentences)
    }

    /// An answer given while the first forecast is loading: about the place being loaded it goes on, about the one that was
    /// left meanwhile it does not.
    func testAnAnswerGoesOnOnlyUnderThePlaceItIsAbout() async {
        let now = Self.afternoon()
        let bursa = TurkishProvinces.search("Bursa")[0].place
        let answer = Briefing(sentences: ["Yarın hava açık."], restingMood: .happy, theme: .cloudy)
        for home in [bursa, MockWeatherData.istanbul] {
            let repository = HeldRepository(heldPlace: bursa.name, now: now)
            let vm = makeLiveViewModel(location: StubLocationService(.resolved(bursa)), repository: repository, now: { now })
            let first = Task { await vm.onAppear() }
            await eventually { repository.isHolding }
            vm.conversation.onAnswer(answer, "Yarın hava nasıl?", true, home)
            repository.letGo()
            await first.value
            XCTAssertEqual(vm.loadState, .loaded)
            XCTAssertEqual(vm.spoken, home == bursa ? answer : nil)
        }
    }

    func testExplanationSheetIsNotReloadedWhenTheSystemPromptClosesIt() async {
        // The system permission prompt makes the scene inactive and active again: that must not start a second load.
        let location = StubLocationService(.needsPermissionExplanation)
        let vm = makeLiveViewModel(location: location)
        await vm.onAppear()
        location.resolution = .resolved(MockWeatherData.istanbul)
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.loadState, .needsLocation)
        XCTAssertEqual(vm.locationPrompt, .explanation)
    }

    func testManualCitySelectionLoadsWeatherForThatCity() async {
        let vm = makeLiveViewModel(location: StubLocationService(.needsUserChoice(.permissionDenied)))
        await vm.onAppear()
        let bursa = TurkishProvinces.search("Bursa")[0].place
        await vm.selectPlace(bursa)
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertEqual(vm.snapshot?.place.name, "Bursa")
        XCTAssertNil(vm.locationPrompt)
    }

    /// The header offers the places while the first forecast is still loading: its late answer changes nothing any more.
    func testACityChosenDuringTheFirstLoadStays() async {
        let now = Self.afternoon()
        let repository = HeldRepository(heldPlace: MockWeatherData.istanbul.name, now: now)
        let speech = PreviewSpeechService()
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: speech, now: { now })
        let first = Task { await vm.onAppear() }
        await eventually { repository.isHolding }
        XCTAssertEqual(vm.loadState, .loading)
        vm.openLocationPicker()
        XCTAssertTrue(vm.showLocationPicker)
        await vm.selectPlace(TurkishProvinces.search("Bursa")[0].place)
        XCTAssertEqual(vm.snapshot?.place.name, "Bursa")

        repository.letGo()
        await first.value
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertEqual(vm.snapshot?.place.name, "Bursa")
        XCTAssertEqual(speech.spokenHistory.count, 1, "only Bursa is told")
    }

    /// The badge "Güncel olmayabilir": nothing loads by itself while the app stays open.
    func testAForecastGetsOldOnTheScreen() async {
        let loaded = Self.afternoon()
        var now = loaded
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: DemoLikeRepository(now: loaded), now: { now })
        XCTAssertFalse(vm.isStale, "no forecast, nothing old")
        await vm.onAppear()
        XCTAssertFalse(vm.isStale)
        now = loaded.addingTimeInterval(31 * 60)
        XCTAssertTrue(vm.isStale)
    }

    /// Kept in memory for hours and opened again, for example by the widget's "Dokun, bakayım.": a new forecast, quietly.
    func testComingBackWithAStaleForecastLoadsQuietly() async {
        let loaded = Self.afternoon()
        var now = loaded
        let repository = CountingRepository(now: loaded)
        let speech = PreviewSpeechService()
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: speech, now: { now })
        await vm.onAppear()
        vm.stop()
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(repository.requests, 1, "still fresh")

        now = loaded.addingTimeInterval(31 * 60)
        repository.now = now
        vm.showSettings = true
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(repository.requests, 1, "not behind an open screen")
        await vm.becameFree()
        XCTAssertEqual(repository.requests, 1, "it is still open")

        vm.showSettings = false
        await vm.becameFree()
        XCTAssertEqual(repository.requests, 2, "made up for")
        XCTAssertFalse(vm.isStale)
        XCTAssertEqual(speech.spokenHistory.count, 1, "without a word")
        await vm.becameFree()
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(repository.requests, 2, "once")

        now = loaded.addingTimeInterval(62 * 60)
        repository.now = now
        vm.showQuiz = true
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(repository.requests, 2)
        vm.showQuiz = false
        await vm.becameFree()
        XCTAssertEqual(repository.requests, 3, "the quiz, the games and the rain map, too")
        XCTAssertEqual(speech.spokenHistory.count, 1)
    }

    /// Opened in the underground after hours: the old forecast stays, marked as old, and he says nothing, then or later.
    func testAQuietReloadThatFailsKeepsTheForecast() async {
        let loaded = Self.afternoon()
        var now = loaded
        let repository = OfflineRepository(now: loaded)
        repository.isOffline = false
        let location = StubLocationService(.resolved(MockWeatherData.istanbul))
        let speech = PreviewSpeechService()
        let vm = makeLiveViewModel(location: location, repository: repository, speech: speech, now: { now })
        await vm.onAppear()
        vm.stop()
        let sentences = vm.briefing?.sentences

        now = loaded.addingTimeInterval(7 * 3600)
        repository.isOffline = true
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertEqual(vm.snapshot?.retrievedAt, loaded)
        XCTAssertNotNil(vm.analysis)
        XCTAssertEqual(vm.briefing?.sentences, sentences)
        XCTAssertTrue(vm.isStale)

        location.resolution = .needsUserChoice(.gpsUnavailable)
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.loadState, .loaded, "no fix either")
        XCTAssertNil(vm.locationPrompt)
        XCTAssertEqual(vm.snapshot?.retrievedAt, loaded)

        location.resolution = .resolved(MockWeatherData.istanbul)
        repository.isOffline = false
        repository.now = now
        await vm.becameFree()
        XCTAssertTrue(vm.isStale, "nothing new was heard")
        await vm.retryIfFailed()   // the connection is back
        XCTAssertEqual(vm.snapshot?.retrievedAt, now)
        XCTAssertFalse(vm.isStale)
        XCTAssertEqual(speech.spokenHistory.count, 1, "without a word")
    }

    /// The real repository does not fail without a connection, it brings its saved copy: what is on screen knows more.
    func testAQuietReloadDoesNotTakeTheSavedCopy() async {
        let loaded = Self.afternoon()
        var now = loaded
        let repository = SavedCopyRepository(now: loaded)
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)), repository: repository, now: { now })
        await vm.onAppear()
        vm.stop()
        XCTAssertEqual(vm.snapshot?.crossCheckSource, .openMeteo)

        now = loaded.addingTimeInterval(20 * 60)
        repository.isOffline = true
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertEqual(vm.snapshot?.crossCheckSource, .openMeteo, "the rain of the second forecast stays")

        repository.isOffline = false
        repository.now = now
        await vm.retryIfFailed()   // the connection is back
        XCTAssertEqual(vm.snapshot?.retrievedAt, now)
    }

    /// Control Center was closed while the answer was being read, or the app was left in the middle of it.
    func testAQuietReloadKeepsTheAnswer() async {
        let loaded = Self.afternoon()
        var now = loaded
        let repository = CountingRepository(now: loaded)
        let speech = PreviewSpeechService()
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: speech, now: { now })
        await vm.onAppear()
        vm.stop()
        await vm.conversation.ask("Yarın hava nasıl?")
        let answer = vm.spoken?.sentences, sentences = vm.track.sentences
        XCTAssertNotNil(answer)
        speech.onEvent?(.started(sentence: 0))
        speech.onEvent?(.paused)
        XCTAssertEqual(vm.track.status, .paused)

        now = loaded.addingTimeInterval(11 * 60)
        repository.now = now
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.snapshot?.retrievedAt, now, "it waits for \"Devam et\", the forecast does not")
        XCTAssertEqual(vm.track.status, .paused)
        XCTAssertEqual(vm.spoken?.sentences, answer)

        finishCurrentPart(speech, vm)
        now = loaded.addingTimeInterval(22 * 60)
        repository.now = now
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.snapshot?.retrievedAt, now)
        XCTAssertEqual(vm.spoken?.sentences, answer)
        XCTAssertEqual(vm.track.sentences, sentences)
    }

    /// Location was switched off to save the battery: the question waits until the forecast is old.
    func testAQuietReloadWithoutLocationKeepsACurrentForecast() async {
        let loaded = Self.afternoon()
        var now = loaded
        let location = StubLocationService(.resolved(MockWeatherData.istanbul))
        let vm = makeLiveViewModel(location: location, repository: DemoLikeRepository(now: loaded), now: { now })
        await vm.onAppear()
        vm.stop()
        now = loaded.addingTimeInterval(12 * 60)
        for resolution in [LocationResolution.needsUserChoice(.servicesDisabled), .needsPermissionExplanation] {
            location.resolution = resolution
            await vm.sceneDidBecomeActive()
            XCTAssertEqual(vm.loadState, .loaded)
            XCTAssertNotNil(vm.snapshot)
        }
        now = loaded.addingTimeInterval(31 * 60)
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.loadState, .needsLocation)
    }

    /// The last known place is looked for again together with the forecast.
    func testComingBackWithAStaleForecastOfTheLastKnownPlace() async {
        var last = MockWeatherData.istanbul
        last.source = .lastKnown
        let location = StubLocationService(.resolved(last))
        let loaded = Self.afternoon()
        var now = loaded
        let repository = CountingRepository(now: loaded)
        let vm = makeLiveViewModel(location: location, repository: repository, now: { now })
        vm.locationRetryDelay = .seconds(60)
        await vm.onAppear()
        vm.stop()
        now = loaded.addingTimeInterval(31 * 60)
        repository.now = now
        location.resolution = .resolved(MockWeatherData.istanbul)
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(repository.requests, 2)
        XCTAssertFalse(vm.isStale)
        XCTAssertFalse(vm.isLastKnownLocation)
    }

    // MARK: Home screen widget

    private func makeWidgetDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "HomeViewModelTests.widget")!
        defaults.removePersistentDomain(forName: "HomeViewModelTests.widget")
        return defaults
    }

    func testALoadedForecastReachesTheWidgetAndIsDeleted() async {
        let defaults = makeWidgetDefaults()
        let now = Self.afternoon()
        let container = DependencyContainer(speech: PreviewSpeechService(),
                                            location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                            liveRepository: DemoLikeRepository(now: now), widgetDefaults: defaults, now: { now })
        let vm = HomeViewModel(container: container, defaults: defaults)
        await vm.onAppear()
        let stored = SharedForecast.read(from: defaults)
        XCTAssertEqual(stored?.snapshot.retrievedAt, now)
        XCTAssertEqual(WidgetContent(stored, at: now).state, .reading)

        await container.deleteAllData()
        XCTAssertNil(SharedForecast.read(from: defaults))
    }

    /// The widget shows the time of its forecast: who opens the app because of it gets a newer one there and here, long before
    /// the old one is marked as old.
    func testComingBackAfterTenMinutesRenewsTheWidget() async {
        let defaults = makeWidgetDefaults()
        let loaded = Self.afternoon()
        var now = loaded
        let repository = CountingRepository(now: loaded)
        let speech = PreviewSpeechService()
        let container = DependencyContainer(speech: speech, location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                            liveRepository: repository, widgetDefaults: defaults, now: { now })
        let vm = HomeViewModel(container: container, defaults: defaults)
        await vm.onAppear()
        vm.stop()

        now = loaded.addingTimeInterval(9 * 60)
        repository.now = now
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(repository.requests, 1, "nine minutes are new enough")

        now = loaded.addingTimeInterval(10 * 60)
        repository.now = now
        XCTAssertFalse(vm.isStale)
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(repository.requests, 2)
        XCTAssertEqual(vm.snapshot?.retrievedAt, now)
        XCTAssertEqual(SharedForecast.read(from: defaults)?.snapshot.retrievedAt, now)
        XCTAssertEqual(speech.spokenHistory.count, 1, "without a word")
    }

    /// The second fix confirms the place: the note goes from the widget, too.
    func testTheWidgetDropsTheNoteOfTheLastKnownPlace() async {
        let defaults = makeWidgetDefaults()
        let now = Self.afternoon()
        var place = MockWeatherData.istanbul
        place.source = .lastKnown
        let location = StubLocationService(.resolved(place))
        let container = DependencyContainer(speech: PreviewSpeechService(), location: location,
                                            liveRepository: DemoLikeRepository(now: now), widgetDefaults: defaults, now: { now })
        let vm = HomeViewModel(container: container, defaults: defaults)
        vm.locationRetryDelay = .seconds(60)
        await vm.onAppear()
        XCTAssertEqual(SharedForecast.read(from: defaults)?.snapshot.place.source, .lastKnown)
        place.source = .gps
        location.resolution = .resolved(place)
        await vm.sceneDidBecomeActive()
        XCTAssertFalse(vm.isLastKnownLocation)
        let stored = SharedForecast.read(from: defaults)
        XCTAssertEqual(stored?.snapshot.place.source, .gps)
        XCTAssertEqual(stored?.snapshot.retrievedAt, now)
    }

    /// The fetch of the background comes back after "Verilerimi sil": the deleted place must not return to the widget.
    func testALateBackgroundRefreshDoesNotBringDeletedDataBack() async {
        for isDeleted in [false, true] {
            let defaults = makeWidgetDefaults()
            let now = Self.afternoon()
            let store = NotificationPreferenceStore(defaults: defaults)
            var preferences = NotificationPreferences()
            preferences.isEnabled = true   // without notifications there is no background refresh
            store.save(preferences)
            let notifications = NotificationCoordinator(scheduler: StubScheduler(status: .authorized), store: store,
                                                        morningStore: MorningBriefingStore(defaults: defaults),
                                                        log: InMemoryNotificationLog(), now: { now })
            let location = StubLocationService(.resolved(MockWeatherData.istanbul))
            location.selectManual(MockWeatherData.istanbul)
            let repository = HeldRepository(heldPlace: MockWeatherData.istanbul.name, now: now)
            let container = DependencyContainer(speech: PreviewSpeechService(), location: location, notifications: notifications,
                                                liveRepository: repository, widgetDefaults: defaults, now: { now })
            let refresh = Task { await container.backgroundRefresh() }
            for _ in 0..<200 where !repository.isHolding { try? await Task.sleep(for: .milliseconds(5)) }
            XCTAssertTrue(repository.isHolding)
            if isDeleted { await container.deleteAllData() }
            repository.letGo()
            await refresh.value
            XCTAssertEqual(SharedForecast.read(from: defaults) == nil, isDeleted)
        }
    }

    func testSampleWeatherNeverReachesTheWidget() async {
        let defaults = makeWidgetDefaults()
        let now = Self.afternoon()
        let container = DependencyContainer(speech: PreviewSpeechService(),
                                            location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                            liveRepository: FailingRepository(), initialDemoScenario: .sunny,
                                            widgetDefaults: defaults, now: { now })
        let vm = HomeViewModel(container: container, defaults: defaults)
        await vm.onAppear()
        XCTAssertEqual(vm.loadState, .loaded)
        container.publishToWidget(MockWeatherData.snapshot(.sunny, now: now))
        XCTAssertNil(SharedForecast.read(from: defaults))
    }

    func testAllowLocationRequestsPermissionOnce() async {
        let location = StubLocationService(.needsPermissionExplanation)
        let vm = makeLiveViewModel(location: location)
        await vm.onAppear()
        location.resolution = .resolved(MockWeatherData.istanbul)
        await vm.allowDeviceLocation()
        XCTAssertEqual(location.permissionRequests, 1)
        XCTAssertEqual(vm.loadState, .loaded)
    }

    func testApproximateLocationIsLabelled() async {
        var ankara = TurkishProvinces.search("Ankara")[0].place
        ankara.source = .ipApproximate
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(ankara)))
        await vm.onAppear()
        XCTAssertTrue(vm.isApproximateLocation)
    }

    func testLastKnownLocationShowsWeatherAndIsLabelled() async {
        var place = MockWeatherData.istanbul
        place.source = .lastKnown
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(place)))
        await vm.onAppear()
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertTrue(vm.isLastKnownLocation)
        XCTAssertFalse(vm.isApproximateLocation)
    }

    func testLastKnownLocationIsRetriedOnItsOwn() async {
        var last = MockWeatherData.istanbul
        last.source = .lastKnown
        let location = StubLocationService(.resolved(last))
        // Always an afternoon in the place's time zone. In the morning (5-11) `load` waits 1.3 s before `onAppear`
        // returns; the retry then runs inside that wait, before the test has set the second fix, and never again.
        // That made this test fail on CI runs in the morning and pass in the evening.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = last.timeZone
        let afternoon = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: Date())!
        let vm = makeLiveViewModel(location: location, repository: DemoLikeRepository(now: afternoon), now: { afternoon })
        vm.locationRetryDelay = .milliseconds(200)
        await vm.onAppear()
        XCTAssertTrue(vm.isLastKnownLocation)
        var found = MockWeatherData.istanbul
        found.source = .gps
        location.resolution = .resolved(found)   // the second attempt works
        for _ in 0..<100 where vm.isLastKnownLocation { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(vm.isLastKnownLocation, "The badge goes away without asking the user to pull down")
        XCTAssertEqual(vm.loadState, .loaded)
    }

    func testComingBackWithLastKnownLocationTriesAgain() async {
        var last = MockWeatherData.istanbul
        last.source = .lastKnown
        let location = StubLocationService(.resolved(last))
        let vm = makeLiveViewModel(location: location)
        vm.locationRetryDelay = .seconds(60)   // only the foreground path counts here
        await vm.onAppear()
        await vm.sceneDidBecomeActive()
        XCTAssertTrue(vm.isLastKnownLocation, "Still no fix: the badge stays")
        var found = MockWeatherData.istanbul
        found.source = .gps
        location.resolution = .resolved(found)
        await vm.sceneDidBecomeActive()
        XCTAssertFalse(vm.isLastKnownLocation)
        XCTAssertEqual(vm.loadState, .loaded)
    }

    func testRetryThatFindsAnotherPlaceLoadsItsForecast() async {
        var last = MockWeatherData.istanbul
        last.source = .lastKnown
        let location = StubLocationService(.resolved(last))
        let vm = makeLiveViewModel(location: location)
        vm.locationRetryDelay = .seconds(60)
        await vm.onAppear()
        var ankara = TurkishProvinces.search("Ankara")[0].place
        ankara.source = .gps
        location.resolution = .resolved(ankara)
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.snapshot?.place.name, "Ankara")
        XCTAssertFalse(vm.isLastKnownLocation)
    }

    private func makeViewModel(speech: PreviewSpeechService, hour: Int = 15,
                               demo: MockWeatherData.Scenario? = .rainyAfternoon) -> HomeViewModel {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 14, hour: hour))!
        let defaults = UserDefaults(suiteName: "HomeViewModelTests")!
        defaults.removePersistentDomain(forName: "HomeViewModelTests")
        let container = DependencyContainer(speech: speech,
                                            location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                            liveRepository: FailingRepository(),
                                            initialDemoScenario: demo, now: { now })
        return HomeViewModel(container: container, defaults: defaults)
    }

    func testLiveFailureShowsErrorWithoutInventingData() async {
        let speech = PreviewSpeechService()
        let vm = makeViewModel(speech: speech, demo: nil)
        await vm.onAppear()
        XCTAssertTrue(vm.isFailed)
        XCTAssertNil(vm.snapshot)
        XCTAssertEqual(vm.appearance.theme, .cloudy)
        XCTAssertTrue(vm.briefing?.fullText.contains("ulaşamadım") == true)
        XCTAssertFalse(vm.briefing?.fullText.contains("derece") == true, "No temperatures without data")
        vm.openLocationPicker()   // "Şehir seç", and the header
        XCTAssertTrue(vm.showLocationPicker)
    }

    func testAppearLoadsDemoBriefingAndStartsSpeaking() async {
        let speech = PreviewSpeechService()
        let vm = makeViewModel(speech: speech)
        await vm.onAppear()
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertTrue(vm.isDemo)
        XCTAssertEqual(vm.track.status, .speaking)
        XCTAssertEqual(vm.appearance.mood, .speaking)
        XCTAssertEqual(speech.spokenSentences, vm.briefing?.sentences, "Subtitles must equal spoken text")
    }

    func testRefreshSpeaksUpdatedBriefing() async {
        let speech = PreviewSpeechService()
        let vm = makeViewModel(speech: speech)
        await vm.onAppear()
        vm.stop()
        await vm.refresh()
        XCTAssertEqual(vm.track.status, .speaking, "Pull to refresh must not leave him about to speak")
        XCTAssertEqual(speech.spokenSentences, vm.briefing?.sentences)
    }

    func testSpeechThatNeverStartsFallsBackToText() async throws {
        let speech = PreviewSpeechService()
        speech.dropsUtterances = true
        let vm = makeViewModel(speech: speech)
        vm.speechStartTimeout = .milliseconds(50)
        await vm.onAppear()
        XCTAssertEqual(vm.track.status, .idle)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(vm.track.status, .finished)
        XCTAssertNotNil(vm.track.currentSentence, "The text is shown, he is not about to speak for ever")
    }

    /// "Kar ne zaman yağacak?": the answer has a button that opens "Önümüzdeki Günlerde Hava Nasıl?", for the place asked.
    func testAnAnswerWithAButtonOpensTheLongRangeScreen() async throws {
        let speech = PreviewSpeechService()
        let vm = makeViewModel(speech: speech)
        await vm.onAppear()
        XCTAssertNil(vm.answerAction, "the briefing has no button")

        let kars = try XCTUnwrap(TurkishProvinces.search("Kars").first).place
        vm.present(Briefing(sentences: ["Önümüzdeki günlerde kar görünmüyor."], restingMood: .thinking, theme: .cloudy,
                            action: .openLongRange(kars)))
        XCTAssertEqual(vm.answerAction, .openLongRange(kars))
        vm.performAnswerAction()
        XCTAssertTrue(vm.showLongRange)
        XCTAssertEqual(vm.longRangePlaceOverride, kars)

        vm.showLongRange = false
        XCTAssertNil(vm.longRangePlaceOverride, "the next time the screen opens it is the home place again")
        vm.present(Briefing(sentences: ["Merhaba."], restingMood: .thinking, theme: .cloudy))
        XCTAssertNil(vm.answerAction, "an answer without a button takes the button away")
    }

    func testPauseResumeStop() async {
        let speech = PreviewSpeechService()
        let vm = makeViewModel(speech: speech)
        await vm.onAppear()
        vm.togglePause()
        XCTAssertEqual(vm.track.status, .paused)
        vm.togglePause()
        XCTAssertEqual(vm.track.status, .speaking)
        vm.stop()
        XCTAssertEqual(vm.track.status, .stopped)
        XCTAssertNotNil(vm.track.currentSentence, "Subtitle stays visible after stop")
    }

    /// The app was left, or "Durdur" tapped, before the first sound.
    func testStoppedBeforeTheFirstWordShowsTheText() async throws {
        let speech = PreviewSpeechService()
        speech.dropsUtterances = true
        let vm = makeViewModel(speech: speech)
        await vm.onAppear()
        XCTAssertTrue(vm.isPreparingSpeech)
        XCTAssertNil(vm.track.currentSentence)
        XCTAssertEqual(vm.track.shownSentence, vm.track.sentences.first, "it can be read already")
        vm.togglePause()   // "Tekrar dinle" while he prepares: starts again and is still watched
        XCTAssertTrue(vm.isPreparingSpeech)
        XCTAssertEqual(vm.track.status, .idle)
        vm.stop()
        XCTAssertFalse(vm.isPreparingSpeech)
        XCTAssertEqual(vm.track.status, .stopped)
        XCTAssertEqual(vm.track.currentSentence, vm.track.sentences.first)
        speech.dropsUtterances = false
        vm.togglePause()
        XCTAssertFalse(vm.isPreparingSpeech)
        XCTAssertEqual(vm.track.status, .speaking)
    }

    /// The map is looked at, not listened to.
    func testOpeningTheRainMapStopsHim() async {
        let speech = PreviewSpeechService()
        let vm = makeViewModel(speech: speech)
        await vm.onAppear()
        XCTAssertEqual(vm.track.status, .speaking)
        vm.openRainMap()
        XCTAssertTrue(vm.showRainMap)
        XCTAssertEqual(vm.track.status, .stopped)
        XCTAssertEqual(speech.spokenSentences, [])
    }

    /// Nor does he begin over it: it can be opened while the weather is still on its way.
    func testTheWeatherIsOnlyShownBehindTheRainMap() async {
        let now = Self.afternoon()
        let repository = HeldRepository(heldPlace: MockWeatherData.istanbul.name, now: now)
        let speech = PreviewSpeechService()
        let vm = makeLiveViewModel(location: StubLocationService(.resolved(MockWeatherData.istanbul)),
                                   repository: repository, speech: speech, now: { now })
        let first = Task { await vm.onAppear() }
        await eventually { repository.isHolding }
        vm.openRainMap()
        repository.letGo()
        await first.value
        XCTAssertEqual(vm.loadState, .loaded)
        XCTAssertEqual(speech.spokenHistory, [])
        XCTAssertEqual(vm.track.status, .finished, "his words can be read")

        vm.showRainMap = false
        vm.togglePause()   // "Tekrar dinle"
        XCTAssertEqual(speech.spokenHistory, [vm.track.sentences])
    }

    func testSoundDisabledShowsFullTextWithoutSpeaking() async {
        let speech = PreviewSpeechService()
        let vm = makeViewModel(speech: speech)
        vm.toggleSound()
        await vm.onAppear()
        XCTAssertTrue(speech.spokenSentences.isEmpty)
        XCTAssertEqual(vm.track.status, .finished)
        XCTAssertEqual(vm.track.spokenSentences, vm.briefing?.sentences)
    }

    func testMissingTurkishVoiceFallsBackToSubtitles() async {
        let vm = makeViewModel(speech: PreviewSpeechService(hasTurkishVoice: false))
        await vm.onAppear()
        XCTAssertTrue(vm.voiceMissing)
        XCTAssertEqual(vm.track.status, .finished)
    }

    func testMouthPaceFollowsTheGapBetweenSpokenWords() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        await vm.onAppear()
        let length = vm.track.sentences[0].split(separator: " ").first.map { $0.utf16.count } ?? 1
        let range = PofudukCore.TextRange(location: 0, length: length)
        speech.onEvent?(.willSpeak(range, sentence: 0))
        let first = vm.speechCue?.secondsPerLetter
        try? await Task.sleep(for: .milliseconds(5))   // the next word follows almost at once: a quick voice
        speech.onEvent?(.willSpeak(range, sentence: 0))
        XCTAssertNotNil(first)
        XCTAssertLessThan(vm.speechCue?.secondsPerLetter ?? .infinity, first ?? 0)
        // A stop forgets the word, so a later word never measures across the pause.
        speech.onEvent?(.cancelled)
        XCTAssertNil(vm.speechCue)
    }

    // MARK: - Long-range narration ("Detaylı hava analizini anlat.")

    private let narrationTitles = ["Genel hava görünümü.", "İlk üç gün.", "Dördüncü günden yedinci güne kadar.",
                                   "Uzun vadeli hava eğilimi.", "Rüzgâr.", "Tahminin belirsizliği.", "Sana öneriler."]

    private func title(of part: [String]) -> String? {
        part.first { $0 != LongRangeForecastService.demoNotice }
    }

    /// The part now on screen has been spoken to its end.
    private func finishCurrentPart(_ speech: PreviewSpeechService, _ vm: HomeViewModel) {
        let last = vm.track.sentences.count - 1
        speech.onEvent?(.started(sentence: last))
        speech.onEvent?(.finished(sentence: last))
    }

    /// The next part starts on a later main-actor turn, after a pause.
    private func eventually(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    func testDetailedAnalysisIsToldInPartsOneAfterTheOther() async {
        let speech = PreviewSpeechService(autoFinish: true)
        let vm = makeDemoViewModel(speech: speech)
        vm.pauseBetweenParts = .milliseconds(1)
        await vm.onAppear()
        let before = speech.spokenHistory.count

        await vm.conversation.ask("Detaylı hava analizini anlat.")
        await eventually { speech.spokenHistory.count >= before + narrationTitles.count }

        let told = Array(speech.spokenHistory.dropFirst(before))
        XCTAssertEqual(told.compactMap { title(of: $0) }, narrationTitles)
        XCTAssertEqual(told.first?.first, LongRangeForecastService.demoNotice, "Sample data is said first")
        XCTAssertEqual(vm.track.status, .finished)
        // Everything that was told can be read again.
        XCTAssertEqual(vm.conversation.history.last?.text, told.flatMap { $0 }.joined(separator: " "))
    }

    func testNextPartStartsOnlyWhenTheCurrentOneIsFinished() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        vm.pauseBetweenParts = .milliseconds(1)
        await vm.onAppear()
        let before = speech.spokenHistory.count

        await vm.conversation.ask("Detaylı hava analizini anlat.")
        try? await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(speech.spokenHistory.count, before + 1, "The first part is still being told")

        finishCurrentPart(speech, vm)
        await eventually { speech.spokenHistory.count >= before + 2 }
        XCTAssertEqual(title(of: speech.spokenHistory[before + 1]), narrationTitles[1])
        XCTAssertEqual(vm.track.sentences, speech.spokenHistory[before + 1], "Subtitles show the part being told")
        XCTAssertEqual(vm.track.question, "Detaylı hava analizini anlat.", "above every part")
    }

    func testStoppingEndsTheNarration() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        vm.pauseBetweenParts = .milliseconds(200)
        await vm.onAppear()
        let before = speech.spokenHistory.count

        await vm.conversation.ask("Detaylı hava analizini anlat.")
        finishCurrentPart(speech, vm)    // the next part is now waiting out its pause
        vm.stop()
        try? await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(speech.spokenHistory.count, before + 1, "Nothing follows after stopping")
    }

    func testANewAnswerReplacesTheNarration() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech, now: Self.afternoon)
        vm.pauseBetweenParts = .milliseconds(200)
        await vm.onAppear()
        let before = speech.spokenHistory.count

        await vm.conversation.ask("Detaylı hava analizini anlat.")
        finishCurrentPart(speech, vm)
        await vm.conversation.ask("Yarın hava nasıl?")
        try? await Task.sleep(for: .milliseconds(450))

        XCTAssertEqual(speech.spokenHistory.count, before + 2, "The first part and the new answer only")
        XCTAssertTrue(vm.spoken?.sentences.first?.hasPrefix("Yarın") == true, vm.spoken?.fullText ?? "")
    }

    func testWithoutSoundTheWholeNarrationIsShownAtOnce() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        await vm.onAppear()
        vm.toggleSound()
        let before = speech.spokenHistory.count

        await vm.conversation.ask("Detaylı hava analizini anlat.")

        XCTAssertEqual(speech.spokenHistory.count, before)
        XCTAssertEqual(vm.track.status, .finished)
        XCTAssertEqual(vm.track.sentences.joined(separator: " "), vm.conversation.history.last?.text)
        XCTAssertTrue(vm.track.sentences.contains("Sana öneriler."))
    }

    /// Asked just before the map was opened.
    func testBehindTheRainMapTheWholeNarrationIsShownAtOnce() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        await vm.onAppear()
        vm.openRainMap()
        let before = speech.spokenHistory.count

        await vm.conversation.ask("Detaylı hava analizini anlat.")

        XCTAssertEqual(speech.spokenHistory.count, before)
        XCTAssertEqual(vm.track.status, .finished)
        XCTAssertEqual(vm.track.sentences.joined(separator: " "), vm.conversation.history.last?.text)
    }

    func testWithoutATurkishVoiceTheWholeNarrationIsShownAtOnce() async {
        let vm = makeDemoViewModel(speech: PreviewSpeechService(hasTurkishVoice: false))
        await vm.onAppear()

        await vm.conversation.ask("Detaylı hava analizini anlat.")

        XCTAssertTrue(vm.voiceMissing)
        XCTAssertEqual(vm.track.status, .finished)
        XCTAssertEqual(vm.track.sentences.joined(separator: " "), vm.conversation.history.last?.text)
    }

    func testTurningTheSoundOffMidwayShowsTheRestOfTheText() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        vm.pauseBetweenParts = .milliseconds(200)
        await vm.onAppear()

        await vm.conversation.ask("Detaylı hava analizini anlat.")
        finishCurrentPart(speech, vm)
        vm.toggleSound()

        XCTAssertEqual(vm.track.status, .finished)
        XCTAssertEqual(vm.track.question, "Detaylı hava analizini anlat.")
        XCTAssertEqual(vm.track.sentences.joined(separator: " "), vm.conversation.history.last?.text)
    }

    func testLongRangeScreenButtonTellsTheLoadedReport() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        await vm.onAppear()
        let before = speech.spokenHistory.count

        vm.longRange.narrate()
        XCTAssertEqual(speech.spokenHistory.count, before, "Nothing to tell before the report is loaded")

        await vm.longRange.load()
        vm.longRange.narrate()
        XCTAssertEqual(speech.spokenHistory.count, before + 1)
        XCTAssertEqual(speech.spokenHistory.last?.first, LongRangeForecastService.demoNotice)
    }

    // MARK: - "Pofuduk anlatsın" on a screen of its own, and the speech bar

    private struct TellingScreen {
        let name: String
        let open: @MainActor () -> Void
        let isOpen: @MainActor () -> Bool
        let tell: @MainActor () -> Void
    }

    /// Every screen with that button, with something to tell.
    private func tellingScreens(of vm: HomeViewModel) async throws -> [TellingScreen] {
        vm.matchDay.show(ClubCatalog.bundled.match("Beşiktaş"))
        await vm.matchDay.load()
        XCTAssertNotNil(vm.matchDay.report)
        await vm.longRange.load()
        vm.travel.select(TurkishProvinces.search("Antalya")[0].place)
        await vm.travel.show()
        XCTAssertNotNil(vm.travel.summary)
        let clothing = try XCTUnwrap(vm.clothingToday)
        return [
            TellingScreen(name: "match day", open: { vm.showMatchDay = true }, isOpen: { vm.showMatchDay },
                          tell: { vm.matchDay.narrate() }),
            TellingScreen(name: "long range", open: { vm.showLongRange = true }, isOpen: { vm.showLongRange },
                          tell: { vm.longRange.narrate() }),
            TellingScreen(name: "travel", open: { vm.showTravel = true }, isOpen: { vm.showTravel },
                          tell: { vm.travel.speak() }),
            TellingScreen(name: "clothing", open: { vm.showClothing = true }, isOpen: { vm.showClothing },
                          tell: { vm.speakClothing(clothing) })
        ]
    }

    func testAScreenStaysOpenWhileHeIsHeard() async throws {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech, now: Self.afternoon)
        await vm.onAppear()
        for screen in try await tellingScreens(of: vm) {
            let before = speech.spokenHistory.count
            screen.open()
            screen.tell()
            XCTAssertTrue(screen.isOpen(), screen.name)
            XCTAssertTrue(vm.isTelling, screen.name)
            XCTAssertEqual(speech.spokenHistory.count, before + 1, screen.name)
            screen.tell()   // again: from the beginning
            XCTAssertEqual(speech.spokenHistory.count, before + 2, screen.name)
            XCTAssertEqual(speech.spokenHistory.last, speech.spokenHistory[before], screen.name)
            vm.stop()
            XCTAssertFalse(vm.isTelling, screen.name)
            XCTAssertTrue(screen.isOpen(), "\(screen.name): \"Durdur\" only ends the telling")
            vm.showMatchDay = false; vm.showLongRange = false; vm.showTravel = false; vm.showClothing = false
        }
    }

    /// The text is on the home screen then.
    func testAScreenClosesWhenHeIsNotHeard() async throws {
        for isMuted in [true, false] {
            let speech = PreviewSpeechService(hasTurkishVoice: isMuted)   // muted, or without a voice
            let vm = makeDemoViewModel(speech: speech, now: Self.afternoon)
            await vm.onAppear()
            if isMuted { vm.toggleSound() }
            let before = speech.spokenHistory.count
            for screen in try await tellingScreens(of: vm) {
                screen.open()
                screen.tell()
                XCTAssertFalse(screen.isOpen(), screen.name)
                XCTAssertFalse(vm.isTelling, screen.name)
                XCTAssertEqual(vm.track.status, .finished, screen.name)
            }
            XCTAssertEqual(speech.spokenHistory.count, before)
        }
    }

    func testAScreenClosesWhenTheVoiceFails() async throws {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech, now: Self.afternoon)
        vm.speechStartTimeout = .milliseconds(50)
        await vm.onAppear()
        for screen in try await tellingScreens(of: vm) {
            speech.dropsUtterances = false
            screen.open()
            screen.tell()
            speech.onEvent?(.voiceUnavailable)
            XCTAssertFalse(screen.isOpen(), "\(screen.name): no voice after all")
            XCTAssertFalse(vm.isTelling, screen.name)

            speech.dropsUtterances = true
            screen.open()
            screen.tell()
            XCTAssertTrue(screen.isOpen(), "\(screen.name): he may still begin")
            XCTAssertTrue(vm.isTelling, screen.name)
            await eventually { !screen.isOpen() }
            XCTAssertFalse(screen.isOpen(), "\(screen.name): he never began")
            XCTAssertFalse(vm.isTelling, screen.name)
            XCTAssertEqual(vm.track.status, .finished, screen.name)
        }
    }

    /// A later part of the long report that cannot be said: what is left of it is on the home screen.
    func testTheLongRangeScreenClosesWhenALaterPartFails() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        vm.pauseBetweenParts = .milliseconds(1)
        vm.speechStartTimeout = .milliseconds(50)
        await vm.onAppear()
        await vm.longRange.load()
        vm.showLongRange = true
        vm.longRange.narrate()
        speech.dropsUtterances = true
        finishCurrentPart(speech, vm)
        await eventually { !vm.showLongRange }
        XCTAssertFalse(vm.showLongRange)
        XCTAssertFalse(vm.isTelling)
        XCTAssertTrue(vm.track.sentences.contains("Sana öneriler."))
    }

    func testAnOpenScreenStaysWhenSomethingElseGoesSilent() async throws {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech, now: Self.afternoon)
        await vm.onAppear()
        let other = Briefing(sentences: ["Merhaba."], restingMood: .happy, theme: .cloudy)
        for screen in try await tellingScreens(of: vm) {
            screen.open()
            vm.present(other)
            speech.onEvent?(.voiceUnavailable)
            XCTAssertTrue(screen.isOpen(), "\(screen.name): not started there")

            screen.tell()
            vm.present(other)
            speech.onEvent?(.voiceUnavailable)
            XCTAssertTrue(screen.isOpen(), "\(screen.name): something else took its place")

            screen.tell()
            vm.toggleSound()
            XCTAssertTrue(screen.isOpen(), "\(screen.name): the user turned the sound off")
            XCTAssertFalse(vm.isTelling, screen.name)
            vm.toggleSound()
        }
    }

    func testTheSpeechBarFollowsTheTelling() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        vm.pauseBetweenParts = .seconds(60)
        XCTAssertFalse(vm.isTelling)
        await vm.onAppear()
        vm.stop()
        await vm.longRange.load()
        XCTAssertFalse(vm.isTelling, "stopped")

        speech.dropsUtterances = true
        vm.longRange.narrate()
        XCTAssertTrue(vm.isPreparingSpeech)
        XCTAssertTrue(vm.isTelling, "about to begin")
        vm.stop()
        XCTAssertFalse(vm.isTelling, "stopped before the first word")

        speech.dropsUtterances = false
        vm.longRange.narrate()
        XCTAssertEqual(vm.track.status, .speaking)
        XCTAssertTrue(vm.isTelling)
        vm.togglePause()
        XCTAssertEqual(vm.track.status, .paused)
        XCTAssertTrue(vm.isTelling, "paused")
        vm.togglePause()
        XCTAssertEqual(vm.track.status, .speaking)
        finishCurrentPart(speech, vm)
        XCTAssertEqual(vm.track.status, .finished)
        XCTAssertTrue(vm.isTelling, "a breath before the next part")
        vm.stop()
        XCTAssertFalse(vm.isTelling, "no further part")

        vm.present(Briefing(sentences: ["Merhaba.", "Ben Pofuduk."], restingMood: .happy, theme: .cloudy))
        XCTAssertTrue(vm.isTelling)
        finishCurrentPart(speech, vm)
        XCTAssertFalse(vm.isTelling, "told to the end")
    }

    /// Nothing is being said between two parts, so the voice reports nothing: the bar has to hear of the stop all the same.
    func testStoppingBetweenTwoPartsTakesTheSpeechBarAway() async {
        let speech = PreviewSpeechService(autoFinish: true)
        let vm = makeDemoViewModel(speech: speech)
        vm.pauseBetweenParts = .seconds(60)
        await vm.onAppear()
        await vm.longRange.load()
        vm.longRange.narrate()
        XCTAssertTrue(vm.isTelling)
        let change = expectation(description: "the bar is drawn again")
        withObservationTracking { _ = vm.isTelling } onChange: { change.fulfill() }
        vm.stop()
        await fulfillment(of: [change], timeout: 1)
        XCTAssertFalse(vm.isTelling)
    }

    /// The app was left between two parts: the rest is shown, and the speech bar does not wait for a voice for ever.
    func testThePartsLeftAreShownWhenTheAppIsLeft() async {
        let speech = PreviewSpeechService()
        let vm = makeDemoViewModel(speech: speech)
        vm.pauseBetweenParts = .milliseconds(1)
        await vm.onAppear()
        await vm.longRange.load()
        vm.showLongRange = true
        vm.longRange.narrate()
        let told = speech.spokenHistory.count
        vm.isOnScreen = false
        finishCurrentPart(speech, vm)
        await eventually { !vm.isTelling }
        XCTAssertFalse(vm.isTelling)
        XCTAssertEqual(speech.spokenHistory.count, told)
        XCTAssertTrue(vm.track.sentences.contains("Sana öneriler."))
        XCTAssertTrue(vm.showLongRange, "the screen does not close behind the user's back")
    }

    func testSpokenWordIsExtractedFromUTF16Range() {
        let sentences = ["Günaydın! Şemsiyeni unutma."]
        // "Şemsiyeni" starts after "Günaydın! " (10 UTF-16 units) and is 9 long.
        XCTAssertEqual(HomeViewModel.word(in: sentences, sentence: 0, range: TextRange(location: 10, length: 9)), "Şemsiyeni")
        XCTAssertNil(HomeViewModel.word(in: sentences, sentence: 1, range: TextRange(location: 0, length: 3)))
        XCTAssertNil(HomeViewModel.word(in: sentences, sentence: 0, range: TextRange(location: 25, length: 9)))
    }

    func testStormScenarioPutsCharacterInWarningMode() async {
        let vm = makeViewModel(speech: PreviewSpeechService(autoFinish: true))
        await vm.onAppear()
        await vm.selectScenario(.stormy)
        XCTAssertEqual(vm.appearance.theme, .stormy)
        XCTAssertEqual(vm.appearance.mood, .warning)
    }

    /// Found while he was about to begin: he tells the weather of the right place. Once he speaks, only the cards change.
    func testRetryThatFindsAnotherPlaceBeforeHeSpoke() async {
        for hasBegun in [false, true] {
            var last = MockWeatherData.istanbul
            last.source = .lastKnown
            let location = StubLocationService(.resolved(last))
            let now = Self.afternoon()
            let speech = PreviewSpeechService()
            speech.dropsUtterances = !hasBegun
            let vm = makeLiveViewModel(location: location, repository: DemoLikeRepository(now: now), speech: speech, now: { now })
            vm.locationRetryDelay = .seconds(60)
            await vm.onAppear()
            XCTAssertEqual(speech.spokenHistory.count, 1)
            var ankara = TurkishProvinces.search("Ankara")[0].place
            ankara.source = .gps
            location.resolution = .resolved(ankara)
            await vm.sceneDidBecomeActive()
            XCTAssertEqual(vm.snapshot?.place.name, "Ankara")
            XCTAssertEqual(speech.spokenHistory.count, hasBegun ? 1 : 2)
            XCTAssertEqual(vm.isPreparingSpeech, !hasBegun)
            XCTAssertEqual(vm.track.currentSentence == nil, !hasBegun)
        }
    }

    /// The same while he still wakes up: told once, and about the right place.
    func testAnotherPlaceFoundWhileHeWakesUp() async {
        var last = MockWeatherData.istanbul
        last.source = .lastKnown
        let location = StubLocationService(.resolved(last))
        let now = Self.afternoon().addingTimeInterval(-9 * 3600)   // six in the morning
        let speech = PreviewSpeechService()
        let vm = makeLiveViewModel(location: location, repository: DemoLikeRepository(now: now), speech: speech, now: { now })
        vm.locationRetryDelay = .seconds(60)
        let first = Task { await vm.onAppear() }
        await eventually { vm.isWaking }
        XCTAssertEqual(speech.spokenHistory.count, 0)
        var ankara = TurkishProvinces.search("Ankara")[0].place
        ankara.source = .gps
        location.resolution = .resolved(ankara)
        await vm.sceneDidBecomeActive()
        XCTAssertEqual(vm.appearance.mood, .speaking, "awake at once")
        await first.value
        XCTAssertEqual(vm.snapshot?.place.name, "Ankara")
        XCTAssertEqual(speech.spokenHistory.count, 1)
        XCTAssertEqual(vm.track.status, .speaking)
    }

    func testMGMUnavailableIsReportedNotFabricated() async {
        let vm = makeViewModel(speech: PreviewSpeechService())
        await vm.onAppear()
        guard case .unavailable? = vm.warningAvailability else { return XCTFail("Expected unavailable") }
        XCTAssertTrue(vm.activeWarnings.isEmpty)
    }
}

@MainActor
private final class StubRealisticVoice: RealisticVoiceControlling {
    var isOn = false
    var isUsable = true
    var onUsableChange: (() -> Void)?
    private(set) var turns: [Bool] = []
    private(set) var preparations = 0
    func turn(_ on: Bool) { isOn = on; turns.append(on) }
    func prepare() { preparations += 1 }
}
