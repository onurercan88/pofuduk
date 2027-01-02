import Foundation
import Observation
import SwiftUI
import PofudukCore

@MainActor
@Observable
final class HomeViewModel {
    enum LoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
        /// No place yet: waiting for the user's location choice.
        case needsLocation
    }

    enum LocationPrompt: Identifiable, Equatable {
        case explanation
        case issue(LocationIssue)
        var id: String {
            switch self {
            case .explanation: return "explanation"
            case .issue(let i): return "issue-\(i)"
            }
        }
    }

    /// The screens with "Pofuduk anlatsın".
    enum TellingScreen { case matchDay, longRange, travel, clothing }

    private(set) var loadState: LoadState = .idle
    private(set) var snapshot: WeatherSnapshot?
    /// The place of the home screen, known before its forecast and also when that cannot be loaded.
    private var homePlace: Place?
    /// What a question without a place name is about.
    private var currentPlace: Place? { snapshot?.place ?? homePlace }
    private(set) var analysis: WeatherAnalysis?
    private(set) var briefing: Briefing?
    private(set) var track = SubtitleTrack()
    /// If speech hasn't started by then (synthesizer dropped the utterances), show the whole text instead of
    /// leaving him about to speak forever.
    var speechStartTimeout: Duration = .seconds(4)
    /// With the last known place on screen (the device fix failed), the fix is tried once more after this pause.
    var locationRetryDelay: Duration = .seconds(3)
    @ObservationIgnored private var locationRetryTask: Task<Void, Never>?
    @ObservationIgnored private var speechStartWatchdog: Task<Void, Never>?
    /// A long answer is told in parts: the parts still to come, and the task that starts the next one after
    /// a short pause (cancelled by stopping, a new answer, reloading or turning the sound off). Observed, for `isTelling`.
    private var pendingParts: [Briefing] = []
    @ObservationIgnored private var nextPartTask: Task<Void, Never>?
    /// The screen whose "Pofuduk anlatsın" started what he tells; nil when it was started anywhere else.
    @ObservationIgnored private var toldFrom: TellingScreen?
    var pauseBetweenParts: Duration = .seconds(1)
    private(set) var warningAvailability: WarningAvailability?
    private(set) var isWaking = false
    private(set) var voiceMissing = false
    /// From asking him to speak until the first sentence starts ("Gerçekçi ses" may take a moment).
    private(set) var isPreparingSpeech = false
    /// He is about to speak, speaks, is paused, or takes a breath between two parts: the screens over the home screen have the
    /// `SpeechBar` then.
    var isTelling: Bool { isPreparingSpeech || track.isActive || (track.status == .finished && !pendingParts.isEmpty) }
    /// "Gerçekçi ses" is on but cannot be used: the phone's own voice speaks.
    private(set) var realisticVoiceFailed = false
    /// nil = live data. Non-nil only in labelled demo mode.
    private(set) var demoScenario: MockWeatherData.Scenario?
    private(set) var isSoundOn: Bool {
        didSet { defaults.set(isSoundOn, forKey: Self.soundKey) }
    }
    var showTranscript = false
    var locationPrompt: LocationPrompt?
    var showLocationPicker = false
    var showClothing = false
    var showTravel = false
    var showLongRange = false {
        didSet { if !showLongRange { longRangePlaceOverride = nil } }
    }
    let longRange: LongRangeViewModel
    /// Set while the long-range screen was opened by an answer about another place ("Kars'ta kar ne zaman yağacak?");
    /// nil = the place on the home screen.
    private(set) var longRangePlaceOverride: Place?
    /// The button under the answer on screen ("Önümüzdeki Günlerde Hava Nasıl?"); nil when the answer has none.
    var answerAction: BriefingAction? { spoken?.action }
    var showRainMap = false
    let rainMap: RainMapViewModel
    /// The "Yağış Haritası" card: only where the map reaches.
    var offersRainMap: Bool {
        guard let place = snapshot?.place else { return false }
        return RainMap.coverage.contains(place.coordinate)
    }
    var showMatchDay = false
    let matchDay: MatchDayViewModel
    /// The "Maç Günü" card, screen and setting.
    var offersMatchDay: Bool { container.offersMatchDay(demo: isDemoMode) }
    /// The forecast on the match card, when its sources are not in the home footer already.
    var matchCardSource: WeatherSnapshot? { offersMatchDay ? matchDay.report?.uncreditedSnapshot(besides: snapshot) : nil }
    var showClips = false
    var clips: ClipStudio? { container.clips }
    /// The "Pofuduk'tan Video Gönder" card. A video tells a real forecast, so not in demo mode.
    var offersClips: Bool { !isDemoMode && snapshot.map { PlaceMention.hasName($0.place) } == true && clips?.isAvailable == true }
    var showTraffic = false
    let traffic: TrafficViewModel
    /// The "Yol Durumu" card: a live, precise place, anywhere (not in demo mode).
    var offersTraffic: Bool {
        guard !isDemoMode, let place = snapshot?.place else { return false }
        return traffic.isAvailable(for: place)
    }
    let update: UpdateCardModel
    /// The card "Pofuduk'un yeni sürümü var.": not over sample weather.
    var showsUpdate: Bool { update.isSample || (update.isDue && !isDemoMode) }
    var showWarnings = false
    var showSettings = false
    /// The quiz covers the screen; the home voice stays quiet while it does.
    var showQuiz = false
    private(set) var quiz: QuizViewModel?
    /// The Sky World ("Gökyüzü Dünyası") covers the screen the same way.
    var showSkyWorld = false
    private(set) var skyWorld: SkyWorldViewModel?
    /// From "Hadi keşfedelim!" until the world is up: nothing else can be tapped meanwhile.
    private(set) var isOpeningSkyWorld = false
    /// His laugh is over and the world is being made: the loading picture is up.
    private(set) var showsSkyLoading = false
    @ObservationIgnored private var skyOpening: Task<Void, Never>?
    /// The mini game: the character area turns into it, on this screen. It holds the game's state.
    let adventure: WeatherAdventureViewModel
    /// Something is on top of the home screen (the game pauses then).
    var isCovered: Bool {
        showTranscript || showSettings || showWarnings || showTravel || showTraffic || showLongRange || showRainMap
            || showMatchDay || showClips || showClothing || showLocationPicker || showQuiz || showSkyWorld || locationPrompt != nil
    }
    private(set) var preferences: UserPreferences
    /// Fun reaction to a tap while not speaking (nil when none is playing).
    private(set) var tapReaction: TapReactionPlayback?
    var isReacting: Bool { tapReaction != nil }
    private var tapCount = 0
    /// Word being spoken (wall-clock start, matched against the character's animation clock).
    private(set) var speechCue: SpokenWordCue?
    /// Speed of the voice, learned from the word callbacks (the lip sync's time per letter).
    @ObservationIgnored private var speechPace = SpeechPace()

    /// Style/length come from the user's preferences; facts never depend on them.
    var personality: CharacterPersonalityEngine {
        CharacterPersonalityEngine(style: preferences.style, length: preferences.briefingLength)
    }
    var speechRate: Float { SpeechService.defaultRate * Float(preferences.clampedSpeechRate) }
    var availableVoices: [VoiceOption] { container.speech.turkishVoices() }
    /// Pofuduk can be heard: an installed Turkish voice, or "Gerçekçi ses".
    var hasVoice: Bool { container.speech.hasTurkishVoice }
    var offersRealisticVoice: Bool { container.realisticVoice != nil }
    /// The phone's voice is the one heard, because "Gerçekçi ses" is off, failed or is not on this phone. Otherwise it is
    /// only the spare, and choosing it, its tone or a better one in Settings would seem to do nothing.
    var usesPhoneVoice: Bool { !offersRealisticVoice || !preferences.realisticVoice || realisticVoiceFailed }
    /// True when only a basic ("Standart") Turkish voice is in use: Settings then explains how to get a
    /// more natural one ("Gelişmiş"/"Premium", a free download in iOS Settings).
    var canImproveVoice: Bool {
        guard usesPhoneVoice, let voice = container.speech.activeVoice else { return false }
        return voice.qualityName == "Standart"
    }
    let travel: TravelWeatherViewModel
    private(set) var isMorningBriefing = false
    var notifications: NotificationCoordinator { container.notifications }
    private(set) var clothingToday: ClothingRecommendation?
    /// What the bubble currently speaks/shows: the main briefing or the latest answer.
    private(set) var spoken: Briefing?
    /// What the user asked, when `spoken` is the answer to it.
    private var question: String?
    /// Whether `spoken` is about the home place, and which one that was: see `narrationGoesOn(home:)`.
    private var isAboutHome = true
    private var toldHome: Place?
    let conversation: ConversationViewModel

    private let container: DependencyContainer
    private let defaults: UserDefaults
    private let introduction: IntroductionStore
    private var hasAppeared = false
    /// False in the background, where nothing is said: iOS also opens the app there by itself, for the background refresh.
    @ObservationIgnored var isOnScreen = true
    private static let soundKey = "pofuduk.soundOn"

    init(container: DependencyContainer, defaults: UserDefaults = .standard) {
        self.container = container
        self.defaults = defaults
        let known = container.location.preference
        self.introduction = IntroductionStore(defaults: defaults, knowsUser: known.lastPlace != nil || known.manualPlace != nil)
        // bool(forKey:) also understands launch arguments like `-pofuduk.soundOn NO` (UI tests).
        self.isSoundOn = defaults.object(forKey: Self.soundKey) == nil ? true : defaults.bool(forKey: Self.soundKey)
        self.demoScenario = container.initialDemoScenario
        let prefs = container.preferencesStore.load()
        self.preferences = prefs
        container.speech.setVoice(prefs.voiceIdentifier)
        container.speech.setPitch(prefs.voiceTone.pitchMultiplier)
        container.realisticVoice?.isOn = prefs.realisticVoice
        self.conversation = ConversationViewModel(service: WeatherQueryService(container: container),
                                                  recognizer: container.speechRecognizer, now: container.now)
        self.travel = TravelWeatherViewModel(service: TravelWeatherService(container: container), now: container.now)
        self.longRange = LongRangeViewModel()
        self.rainMap = RainMapViewModel()
        self.matchDay = MatchDayViewModel()
        self.traffic = TrafficViewModel(defaults: defaults, now: container.now)
        self.adventure = container.makeWeatherAdventureViewModel(defaults: defaults)
        self.update = container.makeUpdateCardModel(defaults: defaults)
        #if DEBUG
        // CI screenshots: `-pofuduk.updateCard YES`
        if defaults.bool(forKey: "pofuduk.updateCard") { update.showSample() }
        #endif
        adventure.isSoundOn = { [weak self] in self?.isSoundOn ?? false }
        container.speech.onEvent = { [weak self] event in self?.handle(event) }
        container.clips?.keepsVoice = { [weak self] in self?.preferences.realisticVoice ?? true }
        container.realisticVoice?.onUsableChange = { [weak self] in self?.checkRealisticVoice() }
        checkRealisticVoice()
        traffic.place = { [weak self] in self?.snapshot?.place }
        travel.origin = { [weak self] in self?.snapshot?.place }
        rainMap.place = { [weak self] in self?.snapshot?.place }
        rainMap.snapshot = { [weak self] in self?.snapshot }
        rainMap.now = container.now
        rainMap.provider = { [weak self] in
            guard let self else { return nil }
            return self.container.rainMapProvider(demo: self.demoScenario != nil)
        }
        longRange.place = { [weak self] in self?.longRangePlaceOverride ?? self?.currentPlace }
        // The first days come from the home place's forecast; another place has only the report's.
        longRange.snapshot = { [weak self] in self?.longRangePlaceOverride == nil ? self?.snapshot : nil }
        longRange.now = container.now
        longRange.service = { [weak self] in
            guard let self else { return nil }
            return self.container.longRangeService(demo: self.demoScenario != nil, snowy: self.demoScenario == .snowy)
        }
        matchDay.service = { [weak self] in
            guard let self else { return nil }
            return self.container.matchDayService(demoScenario: self.demoScenario)
        }
        matchDay.onNarrate = { [weak self] briefing in self?.present(briefing, aboutHome: false, from: .matchDay) }
        if offersMatchDay {
            if let clubId = prefs.favouriteClubId { matchDay.show(ClubCatalog.bundled.club(byId: clubId)) }
            #if DEBUG
            // CI screenshots: `-pofuduk.matchDayClub fenerbahce`
            if let name = defaults.string(forKey: "pofuduk.matchDayClub") { matchDay.show(ClubCatalog.bundled.match(name)) }
            #endif
        }
        travel.demoScenario = { [weak self] in self?.demoScenario }
        travel.onSpeak = { [weak self] briefing in self?.present(briefing, from: .travel) }
        conversation.currentPlace = { [weak self] in self?.currentPlace }
        conversation.isFindingPlace = { [weak self] in
            guard let self else { return false }
            return self.loadState == .loading && self.currentPlace == nil
        }
        conversation.snapshot = { [weak self] in self?.snapshot }
        conversation.demoScenario = { [weak self] in self?.demoScenario }
        conversation.onAnswer = { [weak self] answer, question, aboutHome, home in
            self?.present(answer, aboutHome: aboutHome, question: question)
            self?.toldHome = home   // another one may have been chosen while he was thinking
        }
        conversation.willListen = { [weak self] in self?.stop() }
        longRange.onNarrate = { [weak self] briefing in self?.present(briefing, from: .longRange) }
    }

    // MARK: - Derived state

    var appearance: CharacterAppearance {
        let theme = briefing?.theme ?? .cloudy
        if isWaking { return CharacterAppearance(mood: .sleeping, theme: theme, isMorningGreeting: true) }
        if conversation.isListening { return CharacterAppearance(mood: .listening, theme: theme) }
        if let tapReaction {
            return CharacterAppearance(mood: .celebrating, theme: loadState == .needsLocation ? .cloudy : theme,
                                       tapReaction: tapReaction)
        }
        if conversation.isThinking { return CharacterAppearance(mood: .thinking, theme: theme) }
        switch loadState {
        case .loading, .idle: return CharacterAppearance(mood: .thinking, theme: theme)
        case .failed: return CharacterAppearance(mood: .error, theme: theme)
        case .needsLocation: return CharacterAppearance(mood: .listening, theme: .cloudy)
        case .loaded: break
        }
        if track.status == .speaking { return CharacterAppearance(mood: .speaking, theme: theme, speechCue: speechCue) }
        // Any verified official warning for this place puts Pofuduk in warning mode.
        if !activeWarnings.isEmpty { return CharacterAppearance(mood: .warning, theme: theme) }
        // A serious main briefing keeps warning mode even after a casual answer.
        let resting: CharacterMood = briefing?.restingMood == .warning ? .warning : (spoken ?? briefing)?.restingMood ?? .idle
        return CharacterAppearance(mood: resting, theme: theme)
    }

    /// Clothing advice for today (offset 0) or tomorrow (offset 1); nil if the forecast doesn't cover it.
    func clothing(dayOffset: Int) -> ClothingRecommendation? {
        guard let snapshot else { return nil }
        if dayOffset == 0 { return clothingToday }
        return ClothingRecommendationEngine().recommend(for: snapshot, dayOffset: dayOffset, now: container.now())
    }

    /// Which day the clothing sheet opens on (the sheet's picker switches between today and tomorrow).
    private(set) var clothingSheetDay = 0

    func openClothing(dayOffset: Int) {
        clothingSheetDay = dayOffset
        showClothing = true
    }

    func openQuiz() {
        conversation.cancelListening()
        stop()
        if isSoundOn { container.realisticVoice?.prepare() }
        quiz = container.makeQuizViewModel(defaults: defaults)
        showQuiz = true
    }

    func openClips() {
        guard let snapshot, let clips else { return }
        conversation.cancelListening()
        stop()
        clips.open(home: snapshot)
        showClips = true
    }

    /// The map is looked at, not listened to.
    func openRainMap() {
        stop()
        showRainMap = true
    }

    /// The favourite club of "Maç Günü"; nil removes it.
    func chooseClub(_ club: Club?) {
        updatePreferences { $0.favouriteClubId = club?.id }
        matchDay.show(club)
        Task { await matchDay.load() }
    }

    func speakClothing(_ rec: ClothingRecommendation) {
        present(Briefing(sentences: rec.sentences, restingMood: .happy, theme: briefing?.theme ?? .cloudy), from: .clothing)
    }

    // MARK: - Personalization

    func updatePreferences(_ change: (inout UserPreferences) -> Void) {
        let old = preferences
        change(&preferences)
        container.preferencesStore.save(preferences)
        if old.voiceIdentifier != preferences.voiceIdentifier { container.speech.setVoice(preferences.voiceIdentifier) }
        if old.voiceTone != preferences.voiceTone { container.speech.setPitch(preferences.voiceTone.pitchMultiplier) }
        if old.realisticVoice != preferences.realisticVoice {
            container.realisticVoice?.turn(preferences.realisticVoice)
            checkRealisticVoice()
        }
        // Re-word the current briefing in the new style/length (facts unchanged).
        if (old.style != preferences.style || old.briefingLength != preferences.briefingLength),
           let analysis, !isMorningBriefing, loadState == .loaded {
            briefing = personality.briefing(for: analysis, warnings: activeWarnings, clothing: clothingToday,
                                            introducing: !introduction.isDone)
            if spoken == nil, !track.isActive, !isPreparingSpeech { track.load(briefing?.sentences ?? []); track.showAllWithoutAudio() }
        }
    }

    private func checkRealisticVoice() {
        realisticVoiceFailed = preferences.realisticVoice && container.realisticVoice?.isUsable == false
        if hasVoice { voiceMissing = false }
    }

    /// Lets the user hear the selected voice and speed.
    func previewVoice() {
        present(Briefing(sentences: ["Merhaba! Ben Pofuduk.", "Sesim ve konuşma hızım şimdi böyle."],
                         restingMood: .happy, theme: briefing?.theme ?? .cloudy))
        spoken = nil   // a sample of the voice, nothing to repeat or to keep: the weather comes back
    }

    /// Tapping Pofuduk: he invites you to a game, also in the middle of what he is saying (the bubble's own buttons
    /// pause, stop and replay it). Tapped again while the invitation is up (or while he is busy), he just has fun
    /// (`reactToTap`).
    func tapCharacter() {
        let isBusy = isWaking || loadState == .loading || loadState == .idle
            || conversation.isListening || conversation.isThinking
        if adventure.stage == .normalHome, !isBusy { inviteToPlay(); return }
        reactToTap()
    }

    // MARK: - Mini game

    private func inviteToPlay() {
        tapReaction = nil
        present(Briefing(sentences: SkyWorldTexts.invitation, restingMood: .happy,
                         theme: briefing?.theme ?? .cloudy))
        adventure.invite()
    }

    /// "Hadi keşfedelim!": Pofuduk cheers, then the Sky World opens (on top of the home screen, which stays as it was).
    func acceptSkyWorld() {
        guard adventure.stage == .invitation else { return }
        conversation.cancelListening()   // now, not after the cheer: an open microphone could answer in between
        stop()
        spoken = nil
        dropIntroductionOnceSaid()
        track.load(presentable(briefing?.sentences ?? []))
        track.showBeginningWithoutAudio()
        adventure.decline()
        tapReaction = nil
        reactToTap()
        if isSoundOn { container.realisticVoice?.prepare() }   // he greets as soon as the world is open
        isOpeningSkyWorld = true
        skyOpening = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.8))   // his laugh
            guard !Task.isCancelled, let self else { return }
            guard !self.isCovered else { return self.skyWorldAppeared() }   // something else came up meanwhile
            self.showsSkyLoading = true
            // The loading picture has to be on screen before making the world holds the main thread, and long enough
            // to be seen on a fast phone too.
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            // No slide: the world comes up showing the same picture, then fades in.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { self.openSkyWorld() }
        }
    }

    /// The world is on screen (or was given up): the home screen's loading picture has done its job.
    func skyWorldAppeared() {
        isOpeningSkyWorld = false
        showsSkyLoading = false
    }

    func openSkyWorld() {
        skyOpening?.cancel()
        skyOpening = nil
        guard !showSkyWorld else { return }
        conversation.cancelListening()
        stop()
        skyWorld = SkyWorldViewModel(coordinator: container.makeSkyWorldCoordinator(defaults: defaults), onClose: { [weak self] in
            self?.closeSkyWorld()
        })
        showSkyWorld = true
    }

    func closeSkyWorld() {
        skyWorldAppeared()
        showSkyWorld = false
        skyWorld = nil
    }

    /// "Şimdi değil"
    func declineGame() {
        guard adventure.stage == .invitation else { return }
        present(Briefing(sentences: SkyWorldTexts.declined, restingMood: .happy,
                         theme: briefing?.theme ?? .cloudy))
        spoken = nil   // "Tekrar dinle" tells the weather again (he may have been in the middle of it), not this
    }

    /// "Hızlı oyun: Hava Macerası": the home voice stops and the bubble goes back to the weather briefing.
    func acceptGame() {
        guard adventure.stage == .invitation else { return }
        conversation.cancelListening()   // the game takes the ask bar away, and with it the way to stop listening
        stop()
        spoken = nil
        dropIntroductionOnceSaid()
        track.load(presentable(briefing?.sentences ?? []))
        track.showBeginningWithoutAudio()
        tapReaction = nil
        adventure.accept(voice: preferences.voiceIdentifier, pitch: preferences.voiceTone.pitchMultiplier,
                         rate: speechRate)
    }

    /// A just-for-fun reaction — glasses tossed, umbrella played with, or a dance — with a giggle (spoken when
    /// sound is on; subtitles untouched).
    func reactToTap() {
        guard tapReaction == nil else { return }
        let current = appearance
        let playback = TapReactionPlayback(reaction: .choose(for: current.theme, mood: current.mood),
                                           laugh: TapReaction.laugh(forTap: tapCount), startedAt: Date())
        tapCount += 1
        tapReaction = playback
        // Not into an open microphone: playing anything would also end the recording session.
        if isSoundOn, !conversation.isListening, container.speech.hasTurkishVoice {
            container.speech.playEffect(playback.laugh)
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(TapReaction.duration))
            self?.tapReaction = nil
        }
    }

    /// "Verilerimi sil" — clears everything stored on this device, then starts fresh.
    func deleteAllData() async {
        container.speech.stop()
        adventure.quit()
        matchDay.reset()
        await container.deleteAllData()
        adventure.reloadBestScore()
        preferences = UserPreferences()
        container.speech.setVoice(nil)
        container.speech.setPitch(VoiceTone.pofuduk.pitchMultiplier)
        container.realisticVoice?.turn(false)   // its files go
        container.realisticVoice?.turn(preferences.realisticVoice)
        checkRealisticVoice()
        isSoundOn = true
        defaults.removeObject(forKey: Self.soundKey)
        introduction.reset()
        update.erase()
        conversation.clearHistory()
        longRange.reset()
        traffic.reset()
        spoken = nil
        // Nothing of the deleted place stays, also while the new one is being looked for.
        homePlace = nil
        snapshot = nil
        analysis = nil
        briefing = nil
        track.load([])   // nor does the last question stay in the bubble
        showSettings = false
        await load(autoSpeak: false, greetSleepily: false, forceRefresh: true)
    }

    /// Speaks an answer through the same subtitle/speech pipeline as the briefing.
    /// An answer with follow-ups ("Detaylı hava analizini anlat.") is told part by part; without sound or a
    /// Turkish voice its whole text is shown at once, like any other answer.
    /// `aboutHome`: false when it does not depend on the home place (a match and a named city have a place of their own).
    /// `question`: what was asked, shown above the answer.
    /// `screen`: it asked for this. It stays open while he is heard, and closes when he is not (`showTextAtHome`).
    func present(_ answer: Briefing, aboutHome: Bool = true, question: String? = nil, from screen: TellingScreen? = nil) {
        container.speech.stop()
        cancelNarration()
        adventure.decline()   // anything else said takes the invitation's place
        var first = answer
        first.followUps = []
        if !answer.followUps.isEmpty {
            if speaksAloud {
                pendingParts = answer.followUps
            } else {
                first.sentences = ([answer.sentences] + answer.followUps.map(\.sentences)).flatMap { $0 }
            }
        }
        spoken = first
        self.question = question
        isAboutHome = aboutHome
        toldHome = currentPlace
        toldFrom = screen
        playOrReplay()
    }

    /// The button under an answer was tapped.
    func performAnswerAction() {
        guard let action = answerAction else { return }
        switch action {
        case .openLongRange(let place):
            longRangePlaceOverride = place
            showLongRange = true
        }
    }

    private func cancelNarration() {
        nextPartTask?.cancel()
        nextPartTask = nil
        pendingParts = []
        toldFrom = nil
    }

    /// The part just finished, so after a short pause the next one is told (unless the narration was cancelled
    /// or something else started meanwhile).
    private func scheduleNextPart() {
        guard !pendingParts.isEmpty else { return }
        let sentences = track.sentences
        nextPartTask?.cancel()
        nextPartTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: self.pauseBetweenParts)
            guard !Task.isCancelled, !self.pendingParts.isEmpty,
                  self.track.status == .finished, self.track.sentences == sentences else { return }
            // The app was left meanwhile: the rest is only shown, and the screen he was telling it on stays open.
            guard self.isOnScreen else { return self.showEverythingWithoutAudio() }
            self.spoken = self.pendingParts.removeFirst()
            self.playOrReplay()
        }
    }

    /// Silent fallback in the middle of a narration: what was said and what was still to come, all on screen.
    private func showEverythingWithoutAudio() {
        let rest = pendingParts.flatMap(\.sentences)
        cancelNarration()
        isPreparingSpeech = false
        if !rest.isEmpty {
            track.load(track.sentences + rest, question: track.question)
            if var current = spoken { current.sentences = track.sentences; spoken = current }
        }
        track.showAllWithoutAudio()
    }

    /// He cannot be heard, or not any more: the words are on the home screen, so the screen that asked for them closes.
    private func showTextAtHome() {
        let screen = toldFrom   // forgotten by the next line
        showEverythingWithoutAudio()
        switch screen {
        case .matchDay?: showMatchDay = false
        case .longRange?: showLongRange = false
        case .travel?: showTravel = false
        case .clothing?: showClothing = false
        case nil: break
        }
    }

    /// Heard saying who he is: not with the sound off or behind another screen, then it waits for the next time.
    private func noteIntroduction() {
        guard let briefing, briefing.introduces, track.sentences == presentable(briefing.sentences) else { return }
        introduction.markDone()
    }

    /// Told or shown again, the weather does not say it a second time.
    private func dropIntroductionOnceSaid() {
        if introduction.isDone, let known = briefing?.onceKnown { briefing = known }
    }

    var isDemo: Bool { snapshot?.source == .demo }
    var isDemoMode: Bool { demoScenario != nil }
    /// Header clock: the wall clock, unless a DEBUG screenshot run froze the container clock.
    func headerDate(_ wallClock: Date) -> Date { container.isClockFixed ? container.now() : wallClock }
    /// App Store screenshots only (DEBUG launch argument `-pofuduk.storeScreenshots YES`): hides the demo
    /// badge and scenario picker. Release builds always show them.
    /// Sentences as spoken/shown. DEBUG store/promo recordings also drop the demo-data disclaimers
    /// ("örnek veri…"), like the badge; every other build speaks them unchanged.
    func presentable(_ sentences: [String]) -> [String] {
        guard hidesDemoChrome else { return sentences }
        return sentences.filter { !$0.localizedCaseInsensitiveContains("örnek veri") }
    }

    var hidesDemoChrome: Bool {
        #if DEBUG
        return isDemoMode && defaults.bool(forKey: "pofuduk.storeScreenshots")
        #else
        return false
        #endif
    }
    var isFailed: Bool { failureReason != nil }
    var failureReason: String? { if case .failed(let reason) = loadState { return reason } else { return nil } }
    /// By now, not when it was loaded: the app may have been open, or waiting in the background, for hours.
    var isStale: Bool { snapshot?.isStale(at: container.now()) ?? false }
    /// Not marked as old yet, but coming back to the app brings a newer one (`reloadIfStale`).
    private var isWorthRenewing: Bool { snapshot?.isWorthRenewing(at: container.now()) ?? false }
    var needsLocation: Bool { loadState == .needsLocation }
    var isApproximateLocation: Bool { snapshot?.place.source == .ipApproximate }
    /// The device couldn't get a fix; the last GPS place (≤ 12 h) is shown. Pull to refresh tries again.
    var isLastKnownLocation: Bool { snapshot?.place.source == .lastKnown }
    var isIPAvailable: Bool { container.location.isIPAvailable }

    var upcomingHours: [HourlyForecast] {
        guard let snapshot else { return [] }
        let start = snapshot.current.time.addingTimeInterval(-3600)
        return Array(snapshot.hourly.filter { $0.time > start }.prefix(12))
    }

    var tomorrow: DayOutlook? {
        guard let snapshot else { return nil }
        return DayOutlookEngine().tomorrow(in: snapshot, now: container.now())
    }

    var activeWarnings: [OfficialWarning] {
        guard case .available(let list)? = warningAvailability else { return [] }
        let now = container.now()
        return list.filter { $0.isActive(at: now) }.sorted { $0.level > $1.level }
    }

    // MARK: - Intents

    func onAppear() async {
        guard !hasAppeared else { return }
        hasAppeared = true
        if isSoundOn { container.realisticVoice?.prepare() }
        await load(autoSpeak: true, greetSleepily: true)
        #if DEBUG
        // CI screenshots: `-pofuduk.openClothing YES`
        if defaults.bool(forKey: "pofuduk.openClothing"), clothingToday != nil { showClothing = true }
        if defaults.bool(forKey: "pofuduk.openSettings") { showSettings = true }
        // `-pofuduk.locationQuery Augsburg` types that into it (`LocationPickerView`).
        if defaults.bool(forKey: "pofuduk.openLocationPicker") { showLocationPicker = true }
        if defaults.bool(forKey: "pofuduk.openLongRange"), snapshot != nil { showLongRange = true }
        if defaults.bool(forKey: "pofuduk.openQuiz") { openQuiz() }
        if defaults.bool(forKey: "pofuduk.openMatchDay"), offersMatchDay {
            showMatchDay = true
            // `-pofuduk.tellMatchDay YES` presses "Pofuduk anlatsın", too: with the sound on, the speech bar shows.
            if defaults.bool(forKey: "pofuduk.tellMatchDay") {
                await matchDay.load()
                matchDay.narrate()
            }
        }
        if defaults.bool(forKey: "pofuduk.openClips"), offersClips, let clips {
            openClips()
            // `-pofuduk.makeClip YES` makes the video, too.
            if defaults.bool(forKey: "pofuduk.makeClip") {
                while clips.isFetching { try? await Task.sleep(for: .milliseconds(200)) }
                clips.choose(.mother)
                clips.makeVideo()
            }
        }
        // CI screenshots of the 3D Sky World (the UI tests use the flat one): `-pofuduk.openSkyWorld YES`, plus
        // `-pofuduk.skyIsland sun` for an island close-up, plus `-pofuduk.skyPlay YES` for a round of its game
        // (`-pofuduk.skySteps 5` plays that many steps of the water, snow or rainbow game first, `-pofuduk.skyAnswer
        // YES` answers the question or solves the puzzle then on screen, to show what comes after it).
        if defaults.bool(forKey: "pofuduk.openSkyWorld") {
            openSkyWorld()
            if let island = defaults.string(forKey: "pofuduk.skyIsland").flatMap(SkyIsland.init(rawValue:)) {
                try? await Task.sleep(for: .seconds(4))   // after the welcome's camera move
                skyWorld?.select(island)
                if defaults.bool(forKey: "pofuduk.skyPlay") {
                    try? await Task.sleep(for: .seconds(1.5))
                    skyWorld?.play()
                    switch skyWorld?.session {
                    case .star(let game)?: game.begin()
                    case .storm(let game)?:
                        // `-pofuduk.stormShowcase YES` shows one of everything, standing still.
                        if defaults.bool(forKey: "pofuduk.stormShowcase") {
                            game.freezeShowcase()
                            break
                        }
                        game.begin()
                    case .water(let game)?:
                        game.begin()
                        for _ in 0..<defaults.integer(forKey: "pofuduk.skySteps") {
                            game.choose(game.engine.question.answer)
                            while let move = game.engine.openMoves.first { game.perform(move.id) }
                            game.next()
                        }
                        if defaults.bool(forKey: "pofuduk.skyAnswer") {
                            game.choose(game.engine.question.answer)
                        }
                    case .snow(let game)?:
                        game.begin()
                        for _ in 0..<defaults.integer(forKey: "pofuduk.skySteps") {
                            game.solveForScreenshot()
                            game.next()
                        }
                        game.ready()   // shows the choices of a memory crystal; does nothing elsewhere
                        if defaults.bool(forKey: "pofuduk.skyAnswer") {
                            game.solveForScreenshot()
                        }
                    case .rainbow(let game)?:
                        game.begin()
                        for _ in 0..<defaults.integer(forKey: "pofuduk.skySteps") {
                            game.solveForScreenshot()
                            game.next()
                        }
                        if defaults.bool(forKey: "pofuduk.skyAnswer") {
                            game.solveForScreenshot()
                        }
                    case nil: break
                    }
                }
            }
        }
        // Promo recordings (reel-draft.yml): `-pofuduk.ask "Yarın hava nasıl?"` asks right after the briefing
        // starts; `-pofuduk.autoTap YES` taps the character every 2.2 s (sound off, so taps react, not pause).
        if let question = defaults.string(forKey: "pofuduk.ask"), !question.isEmpty {
            try? await Task.sleep(for: .seconds(1.5))
            await conversation.ask(question)
        }
        if defaults.bool(forKey: "pofuduk.autoTap") {
            Task { [weak self] in
                for _ in 0..<20 {
                    try? await Task.sleep(for: .seconds(2.2))
                    self?.reactToTap()
                }
            }
        }
        #endif
    }

    /// Pull to refresh is an explicit request → Pofuduk tells the updated weather (text only when muted).
    func refresh() async {
        await load(autoSpeak: true, greetSleepily: false, forceRefresh: true)
    }

    func retry() async {
        await load(autoSpeak: true, greetSleepily: false, forceRefresh: true)
    }

    // MARK: Location intents

    /// User agreed after Pofuduk's explanation → only now is the system prompt shown.
    func allowDeviceLocation() async {
        locationPrompt = nil
        await container.location.requestPermission()
        homePlace = nil   // the one of before was left
        await load(autoSpeak: true, greetSleepily: false)
    }

    func useApproximateLocation() async {
        locationPrompt = nil
        showLocationPicker = false
        container.location.setMode(.ipApproximate)
        homePlace = nil
        conversation.resetContext()
        await load(autoSpeak: true, greetSleepily: false)
    }

    func selectPlace(_ place: Place) async {
        locationPrompt = nil
        showLocationPicker = false
        container.location.selectManual(place)
        homePlace = nil
        conversation.resetContext()
        await load(autoSpeak: true, greetSleepily: false, forceRefresh: true)
    }

    func chooseCityInstead() {
        locationPrompt = nil
        // Let the explanation sheet finish dismissing before presenting the picker.
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            showLocationPicker = true
        }
    }

    func openLocationPicker() {
        guard !isDemoMode else { return }
        showLocationPicker = true
    }

    func selectScenario(_ scenario: MockWeatherData.Scenario) async {
        guard isDemoMode, scenario != demoScenario || loadState != .loaded else { return }
        container.speech.stop()
        demoScenario = scenario
        await load(autoSpeak: true, greetSleepily: false)
    }

    /// Not off screen, behind a screen with its own voice or behind the rain map, which is looked at, nor into an open
    /// microphone: then his words are only shown.
    private var speaksAloud: Bool {
        isSoundOn && isOnScreen && !showQuiz && !showSkyWorld && !showClips && !showRainMap && !adventure.isPanelOpen
            && !conversation.isListening && container.speech.hasTurkishVoice
    }

    func playOrReplay() {
        dropIntroductionOnceSaid()
        guard let briefing = spoken ?? briefing else { return }
        let sentences = presentable(briefing.sentences)
        container.speech.stop()   // what was being said ends on its own track
        track.load(sentences, question: spoken == nil ? nil : question)
        if speaksAloud {
            voiceMissing = false
            isPreparingSpeech = true
            container.speech.speak(sentences, rate: speechRate)
            startSpeechWatchdog()
        } else {
            voiceMissing = !container.speech.hasTurkishVoice
            showTextAtHome()
        }
    }

    private func startSpeechWatchdog() {
        speechStartWatchdog?.cancel()
        let sentences = track.sentences
        var timeout = speechStartTimeout
        // The phone's voice takes over from a slow one (sound that opens late, the model, the sentence), and needs its own time
        // after that.
        if let voice = container.realisticVoice, voice.isOn, voice.isUsable {
            timeout += .seconds(VoiceRun.loadPatience + 2 * VoiceRun.startPatience)
        }
        speechStartWatchdog = Task { [weak self, timeout] in
            try? await Task.sleep(for: timeout)
            guard let self, !Task.isCancelled, self.track.status == .idle, self.track.sentences == sentences else { return }
            self.container.speech.stop()
            self.showTextAtHome()
        }
    }

    func togglePause() {
        conversation.cancelListening()   // asking to hear him wins over the open microphone
        switch track.status {
        case .speaking: container.speech.pause()
        case .paused: container.speech.resume()
        default: playOrReplay()
        }
    }

    func stop() {
        cancelNarration()
        container.speech.stop()
    }

    func toggleSound() {
        isSoundOn.toggle()
        if !isSoundOn {
            container.speech.stop()
            showEverythingWithoutAudio()
        }
    }

    // MARK: - Loading

    /// Counts the loads: only the newest one may change the screen. The place can be chosen while another one is still being
    /// looked for, and an answer that comes late must not take the place of the chosen city.
    @ObservationIgnored private var loadCount = 0

    /// `isRetry`: nobody asked for it (`retryLocation`, `sceneDidBecomeActive`), so it does not cut off a match being told, and
    /// a failure is shown without a word. `keepsForecast`: not even shown, the old forecast stays, and so does the answer in the
    /// bubble (`reloadIfStale`).
    private func load(autoSpeak: Bool, greetSleepily: Bool, forceRefresh: Bool = false, isRetry: Bool = false,
                      keepsForecast: Bool = false) async {
        loadCount += 1
        let count = loadCount
        locationRetryTask?.cancel()
        retryWaits = false
        staleReloadWaits = false
        staleReloadFailed = false
        isWaking = false   // left by a load that this one overtakes
        if !isRetry || spoken == nil || (isAboutHome && (autoSpeak || !keepsForecast)) {
            container.speech.stop()
            cancelNarration()
            spoken = nil
        }
        adventure.decline()
        loadState = .loading
        // Its own answer in its own time: it needs neither the home place nor its forecast.
        Task { await matchDay.load(forceRefresh: forceRefresh) }

        let place: Place
        if demoScenario != nil {
            place = container.demoPlace
        } else {
            let resolution = await container.location.resolve()
            guard count == loadCount else { return }
            switch resolution {
            case .resolved(let resolved):
                place = resolved
                locationPrompt = nil   // a sheet left from an earlier failure (see `sceneDidBecomeActive`)
            case .needsPermissionExplanation:
                if keepsForecast, snapshot != nil, !isStale {
                    keepOldForecast()
                    return
                }
                enterNeedsLocation(.explanation)
                return
            case .needsUserChoice(let issue):
                // No fix right now. A missing permission is the user's to decide, so that is shown once the forecast is old.
                if keepsForecast, snapshot != nil, !isStale || issue == .gpsUnavailable || issue == .ipUnavailable {
                    keepOldForecast()
                    return
                }
                enterNeedsLocation(.issue(issue))
                return
            }
        }
        homePlace = place

        let repository = container.weatherRepository(demoScenario: demoScenario)
        do {
            let loaded = try await repository.renewedSnapshot(for: place, forceRefresh: forceRefresh, at: container.now(),
                                                              patience: keepsForecast ? nil : 5)
            let now = container.now()
            let warnings = await container.alertRepository.warnings(for: place, at: now)
            guard count == loadCount else { return }
            let kept = keepsForecast ? self.snapshot?.kept(insteadOf: loaded) : nil
            staleReloadFailed = kept != nil
            let snapshot = kept ?? loaded
            let analysis = container.summaryEngine.analyze(snapshot, now: now)
            self.snapshot = snapshot
            self.analysis = analysis
            self.warningAvailability = warnings
            if demoScenario == nil {
                // Notifications are planned only from real forecasts, never demo data.
                await container.notifications.refresh(snapshot: snapshot, warnings: activeWarnings)
                guard count == loadCount else { return }
                container.publishToWidget(snapshot)
                // The Apple Watch app shows this forecast; sent on the side so the screen isn't kept waiting.
                Task { await container.publishToWatch(snapshot) }
            }
            self.clothingToday = ClothingRecommendationEngine().recommend(for: snapshot, now: now)
            let notifications = container.notifications
            // Off screen nobody would hear the greeting, nor over a question that is about to be answered:
            // `sceneDidBecomeActive` says it then.
            if isOnScreen, !narrationGoesOn(home: place), !conversation.isThinking,
               notifications.shouldGreet(timeZone: snapshot.place.timeZone) {
                // "Pofuduk Günaydın": once per day, from the chosen time until noon.
                self.briefing = MorningBriefingEngine().briefing(snapshot: snapshot, analysis: analysis, warnings: activeWarnings,
                                                                 clothing: clothingToday, now: now,
                                                                 introducing: !introduction.isDone)
                notifications.markGreeted(timeZone: snapshot.place.timeZone)
                isMorningBriefing = true
            } else {
                self.briefing = personality.briefing(for: analysis, warnings: activeWarnings, clothing: clothingToday,
                                                     introducing: !introduction.isDone)
                isMorningBriefing = false
            }
            loadState = .loaded
            lookForUpdate()
            if place.source == .lastKnown { scheduleLocationRetry() }
        } catch {
            guard count == loadCount else { return }
            if keepsForecast, snapshot != nil {
                keepOldForecast()
                return
            }
            snapshot = nil
            analysis = nil
            let reason = (error as? WeatherError)?.turkishExplanation ?? WeatherError.network.turkishExplanation
            briefing = personality.unavailableBriefing(reason: reason)
            loadState = .failed(reason)
        }
        guard !narrationGoesOn(home: place) else { return }
        track.load(presentable(briefing?.sentences ?? []))

        // Not over a question that is about to be answered: he would cut himself off.
        guard autoSpeak, !(isRetry && isFailed), !conversation.isThinking else {
            track.showBeginningWithoutAudio()
            return
        }
        if (greetSleepily && isMorning) || isMorningBriefing {
            isWaking = true
            try? await Task.sleep(for: .milliseconds(1300))
            guard count == loadCount else { return }   // a newer load may be waking him up now
            isWaking = false
            guard spoken == nil else { return }
        }
        if isMorningBriefing && !container.notifications.morning.speaksAutomatically {
            track.showAllWithoutAudio()   // text-only morning greeting
            return
        }
        playOrReplay()
    }

    /// The quiet reload brought nothing: the forecast of before stays, marked as old once it is, and he says nothing.
    private func keepOldForecast() {
        homePlace = snapshot?.place
        loadState = .loaded
        staleReloadFailed = true
        guard !narrationGoesOn(home: homePlace) else { return }
        track.load(presentable(briefing?.sentences ?? []))
        track.showBeginningWithoutAudio()
    }

    /// Re-opening the app in the morning (from background) shows the daily greeting once.
    func sceneDidBecomeActive() async {
        if hasAppeared { Task { await matchDay.load() } }   // silent; "Yarın" may have become "Bugün"
        Task { await container.notifications.refreshPermission() }
        lookForUpdate()
        clips?.renewIfOld()
        if hasAppeared, isSoundOn, !showClips { container.realisticVoice?.prepare() }   // a quiz or a game goes on with it, too
        // Nothing starts talking over a quiz, the mini game or a video, and the greeting is not used up behind the rain map.
        guard !showQuiz, !showSkyWorld, !showClips, !showRainMap, !adventure.isPanelOpen else {
            await reloadIfStale()   // he is occupied: only remembered for `becameFree`
            return
        }
        // A better voice may have been downloaded in iOS Settings meanwhile: re-pick (cheap, no speech).
        if preferences.voiceIdentifier == nil, !track.isActive { container.speech.setVoice(nil) }
        // The location sheet shows a failure ("Konum izni verilmedi", "Şehir seç"): coming back to the app, e.g. from
        // iOS Settings, tries the location again instead of waiting for the app to be closed and reopened. The
        // explanation sheet is left alone: the system prompt above it also makes the scene inactive and active.
        if hasAppeared, demoScenario == nil, loadState == .needsLocation, case .issue(let issue)? = locationPrompt,
           issue == .permissionDenied || issue == .servicesDisabled || issue == .gpsUnavailable {
            await load(autoSpeak: true, greetSleepily: false)
            return
        }
        guard hasAppeared, demoScenario == nil, loadState != .loading else { return }
        if isFailed {
            await retryIfFailed()   // the connection may be back
        } else if let tz = snapshot?.place.timeZone, container.notifications.shouldGreet(timeZone: tz) {
            await load(autoSpeak: true, greetSleepily: false)
        } else if isWorthRenewing, !isTooBusyToRenew {
            await reloadIfStale()   // looks for the place again too, so it comes before the last known one
        } else {
            staleReloadWaits = isWorthRenewing
            if isLastKnownLocation {
                await retryLocation()   // the badge says the last fix failed: coming back is a good moment to try again
            }
        }
    }

    /// The old forecast could have been loaded again, but he was occupied: `becameFree` makes up for it.
    @ObservationIgnored private var staleReloadWaits = false
    /// It was tried without success: once more when the connection is back.
    @ObservationIgnored private var staleReloadFailed = false

    /// Opened again with the forecast of before: quietly a new one, as the widget's "Dokun, bakayım." promises. Only the greeting
    /// of the morning is spoken, when it is still due (the app was opened behind the rain map, for example).
    private func reloadIfStale() async {
        guard hasAppeared, isOnScreen, demoScenario == nil, loadState == .loaded, isWorthRenewing,
              let tz = snapshot?.place.timeZone else { return }
        staleReloadWaits = isTooBusyToRenew
        guard !staleReloadWaits else { return }
        await load(autoSpeak: container.notifications.shouldGreet(timeZone: tz), greetSleepily: false, isRetry: true,
                   keepsForecast: true)
    }

    /// Once the forecast is on screen, and quietly: the store is asked at most once a day (`UpdateNotice`), never with sample weather.
    private func lookForUpdate() {
        guard !isDemoMode, isOnScreen, loadState == .loaded else { return }
        Task { await update.refresh() }
    }

    /// The forecast could have been tried again, but he was occupied: the monitor says only once that the connection is back.
    @ObservationIgnored private var retryWaits = false

    /// Nothing may start by itself now: something is open or loading, he listens, speaks, thinks or waits for the answer to
    /// his invitation, or what the user asked for waits for "Devam et".
    var isOccupied: Bool { isBusy || isPreparingSpeech }

    /// The same, apart from words that are about to begin.
    private var isBusy: Bool { isBusyElsewhere || (spoken != nil && (track.isActive || !pendingParts.isEmpty)) }

    private var isBusyElsewhere: Bool {
        loadState == .loading || isCovered || isOpeningSkyWorld || adventure.stage != .normalHome
            || conversation.isListening || conversation.isThinking || track.status == .speaking
    }

    /// For the quiet reload: an answer that waits for "Devam et" does not hold it up, it stays in the bubble as it is.
    private var isTooBusyToRenew: Bool { track.status == .paused ? isBusyElsewhere || isPreparingSpeech : isOccupied }

    /// What he is about to say about the weather, or why there is none, has not begun: something newer may take its place.
    private var isWeatherUnheard: Bool { (isPreparingSpeech || isWaking) && spoken == nil }

    /// "Hava durumu alınamadı": loads again when the app is opened again (Control Center closing counts, too) and when the
    /// connection is back, which is often seconds later. While he `isOccupied` that waits.
    func retryIfFailed() async {
        if staleReloadFailed { await reloadIfStale() }
        guard hasAppeared, demoScenario == nil, isFailed else { return }
        let isUnheard = isWeatherUnheard
        retryWaits = isUnheard ? isBusy : isOccupied
        guard !retryWaits else { return }
        await load(autoSpeak: true, greetSleepily: false, isRetry: !isUnheard)   // unheard, a failure is still to be told
    }

    /// `isOccupied` is over: only for a retry that waited, so a server that is down is not asked forever.
    func becameFree() async {
        if retryWaits {
            await retryIfFailed()
        } else if staleReloadWaits {
            await reloadIfStale()
        }
    }

    /// The badge "Son bilinen konum" means the device fix failed. After a long idle the first attempt often fails and
    /// the next one works (what pulling down or reopening the app did by hand), so try once more on its own.
    private func scheduleLocationRetry() {
        locationRetryTask?.cancel()
        locationRetryTask = Task { [weak self] in
            guard let delay = self?.locationRetryDelay else { return }
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.retryLocation()
        }
    }

    /// A found place in the same district only drops the badge, here and on the widget (no reload, so a briefing being
    /// spoken is not interrupted); a different place loads its forecast. A failed attempt leaves everything as it is.
    private func retryLocation() async {
        guard demoScenario == nil, loadState == .loaded, isLastKnownLocation else { return }
        guard case .resolved(let found) = await container.location.resolve(), found.source == .gps else { return }
        // The user may have pulled to refresh or chosen a city while the fix was running.
        guard loadState == .loaded, let current = snapshot?.place, current.source == .lastKnown else { return }
        if found.name == current.name, found.district == current.district {
            snapshot?.place.source = .gps
            if let snapshot { container.publishToWidget(snapshot) }
        } else {
            locationRetryTask = nil   // this may be running inside that task: the load must not cancel itself
            await load(autoSpeak: isWeatherUnheard, greetSleepily: false, isRetry: true)
        }
    }

    /// Something told while the weather was loading goes on undisturbed ("Maç Günü" needs no home forecast), unless it was
    /// about another home place or about none: "Önce bir konum seçmen gerekiyor." must not stay under a found city, nor
    /// "Üzgünüm, … ulaşamadım" under the weather of that place once it is here after all.
    private func narrationGoesOn(home place: Place?) -> Bool {
        guard let told = spoken else { return false }
        let isSameHome = toldHome?.name == place?.name && toldHome?.district == place?.district
        let isOutdated = told.restingMood == .error && snapshot != nil
        if !isAboutHome || (isSameHome && !isOutdated) { return true }
        container.speech.stop()
        cancelNarration()
        spoken = nil
        return false
    }

    /// No weather is shown or spoken until the user decides how to share their location.
    private func enterNeedsLocation(_ prompt: LocationPrompt) {
        snapshot = nil
        homePlace = nil
        analysis = nil
        warningAvailability = nil
        briefing = personality.locationNeededBriefing(introducing: !introduction.isDone)
        if !narrationGoesOn(home: nil) {
            track.load(briefing?.sentences ?? [])
            track.showAllWithoutAudio()
        }
        loadState = .needsLocation
        locationPrompt = prompt
    }

    private var isMorning: Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = snapshot?.place.timeZone ?? .current
        return (5..<11).contains(calendar.component(.hour, from: container.now()))
    }

    // MARK: - Speech events

    private func handle(_ event: SpeechEvent) {
        switch event {
        case .started(let i):
            isPreparingSpeech = false
            track.didStart(sentenceAt: i)
            if i == 0 { noteIntroduction() }
        case .willSpeak(let range, let i):
            track.willSpeak(range, sentenceAt: i)
            let now = Date()
            // The mouth keeps pace with the real voice: the gap between two words of one sentence tells its speed
            // (a cue left over from another sentence, a pause or a stop is cleared, so it never counts).
            speechPace.setRate(preferences.clampedSpeechRate)
            if let spoken = speechCue {
                speechPace.observe(word: spoken.word, startedAt: spoken.startedAt, nextStartedAt: now)
            }
            speechCue = Self.word(in: track.sentences, sentence: i, range: range).map {
                SpokenWordCue(word: $0, startedAt: now, secondsPerLetter: speechPace.secondsPerLetter)
            }
        case .finished(let i):
            track.didFinish(sentenceAt: i)
            speechCue = nil
            if track.status == .finished { scheduleNextPart() }
        case .paused:
            track.didPause()
            speechCue = nil
        case .resumed: track.didResume()
        case .cancelled:
            isPreparingSpeech = false
            track.didStop()
            if track.currentIndex == nil { track.showBeginningWithoutAudio() }   // before the first word
            speechCue = nil
        case .voiceUnavailable:
            voiceMissing = true
            showTextAtHome()
        }
    }

    /// The word the synthesizer reported (UTF-16 range, as AVSpeechSynthesizer gives it).
    static func word(in sentences: [String], sentence index: Int, range: TextRange) -> String? {
        guard sentences.indices.contains(index) else { return nil }
        let utf16 = sentences[index].utf16
        guard range.location >= 0, range.length > 0, range.location + range.length <= utf16.count else { return nil }
        let start = utf16.index(utf16.startIndex, offsetBy: range.location)
        let end = utf16.index(start, offsetBy: range.length)
        return String(sentences[index][start..<end])
    }
}
