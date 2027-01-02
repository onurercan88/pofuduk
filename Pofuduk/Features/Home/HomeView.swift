import SwiftUI
import Network
import PofudukCore

struct HomeView: View {
    @Bindable var viewModel: HomeViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// Hero temperature scales with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 72
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            PofudukGradient.background(for: viewModel.appearance.theme, scheme: colorScheme)
                .ignoresSafeArea()
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: viewModel.appearance.theme)

            if viewModel.adventure.isPanelOpen {
                // The mini game takes the character's place (and the room of the cards below) on this screen.
                WeatherAdventureView(viewModel: viewModel.adventure)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.85, anchor: .top).combined(with: .opacity))
            } else {
                home
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85), value: viewModel.adventure.isPanelOpen)
        .overlay {
            if viewModel.isOpeningSkyWorld {
                // Takes the taps from "Hadi keşfedelim!" on, so nothing else is started meanwhile.
                ZStack {
                    Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture {}
                    if viewModel.showsSkyLoading {
                        // The system's scheme, as in the world it hands over to (the night theme forces dark here).
                        SkyWorldLoadingView().environment(\.colorScheme, colorScheme).transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.25), value: viewModel.showsSkyLoading)
            }
        }
        // The night sky is always dark, so text must use the dark-mode palette there (found by the a11y audit).
        .environment(\.colorScheme, viewModel.appearance.theme == .night ? .dark : colorScheme)
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Opened by iOS in the background (`BackgroundRefresh`), he waits until somebody looks.
            viewModel.isOnScreen = phase != .background
            if viewModel.isOnScreen { Task { await viewModel.onAppear() } }   // only the first time counts
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            for await path in NWPathMonitor() where path.status == .satisfied {
                Task { await viewModel.retryIfFailed() }   // its own task: Control Center must not cancel a load halfway
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await viewModel.sceneDidBecomeActive() }
            } else {
                viewModel.adventure.appBecameInactive()
                // Only in the background: the permission question itself makes the app inactive.
                if phase == .background {
                    viewModel.conversation.cancelListening()
                    viewModel.clips?.appLeftScreen()
                }
            }
        }
        .onChange(of: viewModel.isOccupied) { _, isOccupied in
            if !isOccupied { Task { await viewModel.becameFree() } }
        }
        .onChange(of: viewModel.isCovered) { _, isCovered in
            if isCovered {
                viewModel.adventure.appBecameInactive()
                viewModel.conversation.cancelListening()   // the microphone button is out of sight
            }
        }
        .sheet(isPresented: $viewModel.showTranscript) {
            TranscriptSheet(sentences: viewModel.track.sentences, size: viewModel.preferences.subtitleSize)
                .speechBar(viewModel)
                .presentationDetents([.medium, .large])
        }
        .fullScreenCover(isPresented: $viewModel.showQuiz) {
            if let quiz = viewModel.quiz { QuizView(viewModel: quiz) }
        }

        .background {
            // Separate anchors so the location sheets never compete with the transcript sheet.
            Color.clear
                .fullScreenCover(isPresented: $viewModel.showSkyWorld) {
                    if let world = viewModel.skyWorld {
                        SkyWorldView(viewModel: world).onAppear { viewModel.skyWorldAppeared() }
                    }
                }
            Color.clear
                .sheet(item: $viewModel.locationPrompt) { prompt in
                    LocationPermissionSheet(
                        prompt: prompt, isIPAvailable: viewModel.isIPAvailable,
                        onAllow: { Task { await viewModel.allowDeviceLocation() } },
                        onChooseCity: { viewModel.chooseCityInstead() },
                        onApproximate: { Task { await viewModel.useApproximateLocation() } })
                }
            Color.clear
                .sheet(isPresented: $viewModel.showSettings) {
                    SettingsView(viewModel: viewModel)
                }
            Color.clear
                .sheet(isPresented: $viewModel.showWarnings) {
                    WarningDetailView(warnings: viewModel.activeWarnings)
                        .speechBar(viewModel)
                }
            Color.clear
                .sheet(isPresented: $viewModel.showTravel) {
                    TravelWeatherView(viewModel: viewModel.travel)
                        .speechBar(viewModel)
                }
            Color.clear
                .sheet(isPresented: $viewModel.showTraffic) {
                    TrafficView(viewModel: viewModel.traffic)
                        .speechBar(viewModel)
                }
            Color.clear
                .sheet(isPresented: $viewModel.showLongRange) {
                    LongRangeForecastView(viewModel: viewModel.longRange)
                        .speechBar(viewModel)
                }
            Color.clear
                .fullScreenCover(isPresented: $viewModel.showRainMap) {
                    RainMapView(viewModel: viewModel.rainMap)
                }
            Color.clear
                .sheet(isPresented: $viewModel.showMatchDay) {
                    MatchDayView(viewModel: viewModel.matchDay) { viewModel.chooseClub($0) }
                        .speechBar(viewModel)
                }
            Color.clear
                .sheet(isPresented: $viewModel.showClips, onDismiss: { viewModel.clips?.close() }) {
                    if let clips = viewModel.clips { ClipView(studio: clips, playsAtOnce: viewModel.isSoundOn) }
                }
            Color.clear
                .sheet(isPresented: $viewModel.showClothing) {
                    ClothingDetailView(theme: viewModel.appearance.theme, initialDayOffset: viewModel.clothingSheetDay,
                                       recommendationFor: { viewModel.clothing(dayOffset: $0) },
                                       onSpeak: { viewModel.speakClothing($0) })
                        .speechBar(viewModel)
                }
            Color.clear
                .sheet(isPresented: $viewModel.showLocationPicker) {
                    LocationPickerView(
                        isIPAvailable: viewModel.isIPAvailable,
                        onSelect: { place in Task { await viewModel.selectPlace(place) } },
                        onUseDevice: {
                            viewModel.showLocationPicker = false
                            Task { await viewModel.allowDeviceLocation() }
                        },
                        onApproximate: { Task { await viewModel.useApproximateLocation() } })
                }
        }
    }

    private var home: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: 20) {
                    HomeHeader(viewModel: viewModel)
                        .id(Self.topID)

                    if let warning = viewModel.activeWarnings.first {
                        OfficialWarningBanner(warning: warning, extraCount: viewModel.activeWarnings.count - 1) {
                            viewModel.showWarnings = true
                        }
                    }

                    if viewModel.showsUpdate {
                        UpdateCard { viewModel.update.putOff() }
                    }

                    hero

                    // It stays through his laugh after "Hadi keşfedelim!", so the weather card does not flash back.
                    if viewModel.adventure.stage == .invitation || viewModel.isOpeningSkyWorld {
                        WeatherAdventureInvitationBubble(track: viewModel.track, size: viewModel.preferences.subtitleSize,
                                                         onAccept: { viewModel.acceptSkyWorld() },
                                                         onDecline: { viewModel.declineGame() },
                                                         sentences: SkyWorldTexts.invitation,
                                                         acceptTitle: SkyWorldTexts.acceptButton,
                                                         declineTitle: SkyWorldTexts.declineButton,
                                                         quickGameTitle: SkyWorldTexts.quickGameButton,
                                                         onQuickGame: { viewModel.acceptGame() })
                            .padding(.top, 4)
                            .id(Self.invitationID)
                    } else {
                        VStack(spacing: 12) {
                            SubtitleBubble(track: viewModel.track, isPreparing: viewModel.isPreparingSpeech,
                                           size: viewModel.preferences.subtitleSize,
                                           canReplay: viewModel.briefing != nil, voiceMissing: viewModel.voiceMissing,
                                           onStop: { viewModel.stop() }, onTogglePause: { viewModel.togglePause() },
                                           onShowTranscript: { viewModel.showTranscript = true })
                            // "Kar ne zaman yağacak?" and the like: the answer's summary, and the screen with the detail.
                            if let action = viewModel.answerAction {
                                Button { viewModel.performAnswerAction() } label: {
                                    Label(action.title, systemImage: "binoculars.fill")
                                        .font(PofudukFont.headline).foregroundStyle(PofudukColor.inkInverse)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(PofudukColor.accent)
                                .accessibilityIdentifier("answerActionButton")
                            }
                        }
                        .padding(.top, 4)
                    }

                    if !viewModel.upcomingHours.isEmpty, let snapshot = viewModel.snapshot {
                        HourlyTimeline(hours: viewModel.upcomingHours, daily: snapshot.daily,
                                       timeZone: snapshot.place.timeZone,
                                       details: HourlyCardDetails(current: snapshot.current,
                                                                  low: viewModel.analysis?.minTemperature,
                                                                  high: viewModel.analysis?.maxTemperature))
                    }
                    // Right under the hours: where the rain goes next.
                    if viewModel.offersRainMap {
                        RainMapCard { viewModel.openRainMap() }
                    }
                    if let tomorrow = viewModel.tomorrow {
                        TomorrowCard(day: tomorrow)
                    }
                    // Tomorrow's advice right under tomorrow's weather; today's is one tap away in the sheet ("Bugün").
                    if let clothing = viewModel.clothing(dayOffset: 1) {
                        ClothingCard(title: "Yarın Ne Giysem?", recommendation: clothing) { viewModel.openClothing(dayOffset: 1) }
                    }
                    if viewModel.offersClips {
                        ClipCard { viewModel.openClips() }
                    }
                    // The match has a place of its own, so the card does not wait for the home forecast.
                    if viewModel.offersMatchDay {
                        MatchDayCard(viewModel: viewModel.matchDay) { viewModel.showMatchDay = true }
                    }
                    if viewModel.snapshot != nil {
                        LongRangeCard { viewModel.showLongRange = true }
                    }
                    if viewModel.snapshot != nil {
                        TravelCard { viewModel.showTravel = true }
                    }
                    if viewModel.offersTraffic {
                        TrafficCard { viewModel.showTraffic = true }
                    }
                    // Needs no weather, place or network, so it is always there.
                    QuizCard { viewModel.openQuiz() }
                    if let advice = viewModel.briefing?.advice, !advice.isEmpty {
                        AdviceSection(items: advice)
                    }
                    if let place = viewModel.snapshot?.place {
                        MGMStatusCard(availability: viewModel.warningAvailability, source: OfficialWarningSource(for: place))
                    }

                    if viewModel.needsLocation {
                        SoftCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Label("Konum gerekli", systemImage: "location.slash")
                                    .font(PofudukFont.headline).foregroundStyle(PofudukColor.ink)
                                Button { viewModel.openLocationPicker() } label: { Text("Konum seç").foregroundStyle(PofudukColor.inkInverse) }
                                    .buttonStyle(.borderedProminent).tint(PofudukColor.accent)
                            }
                        }
                    }

                    if let reason = viewModel.failureReason {
                        RetryCard(reason: reason, onChooseCity: { viewModel.openLocationPicker() }) {
                            Task { await viewModel.retry() }
                        }
                    }

                    if let scenario = viewModel.demoScenario, !viewModel.hidesDemoChrome {
                        DemoScenarioPicker(selected: scenario) { scenario in
                            Task { await viewModel.selectScenario(scenario) }
                        }
                    }
                    if let snapshot = viewModel.snapshot {
                        // Every minute, as in the header: a forecast also gets old while it is on screen.
                        TimelineView(.everyMinute) { _ in
                            SourceFooter(snapshot: snapshot, isStale: viewModel.isStale)
                        }
                    }
                    if let snapshot = viewModel.matchCardSource {
                        VStack(spacing: 4) {
                            Text(MatchDayTexts.cardSource).font(PofudukFont.caption).foregroundStyle(PofudukColor.ink)
                            SourceFooter(snapshot: snapshot, isStale: false, clockZone: .current)
                        }
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: viewModel.showsUpdate)
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await viewModel.refresh() }
            .safeAreaInset(edge: .bottom) {
                if !viewModel.isDemoMode || viewModel.snapshot != nil {
                    AskBar(conversation: viewModel.conversation)
                }
            }
            // The answers must not stay hidden below the screen or behind the ask bar. Once answered, the page goes
            // back to the top: it used to stay scrolled up, the city and date under the status bar.
            .onChange(of: viewModel.adventure.stage) { old, stage in
                guard stage == .invitation || old == .invitation else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                        if stage == .invitation {
                            scroller.scrollTo(Self.invitationID)
                        } else {
                            scroller.scrollTo(Self.topID, anchor: .top)
                        }
                    }
                }
            }
            // Whatever is scrolled up passes behind the status bar, not through the clock.
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: 0)
                    .background(PofudukGradient.colors(for: viewModel.appearance.theme, scheme: colorScheme)[0],
                                ignoresSafeAreaEdges: .top)
                    // The same fade as the sky behind it when the weather changes.
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: viewModel.appearance.theme)
            }
        }
    }

    private static let invitationID = "adventure-invitation"
    private static let topID = "home-top"

    private var hero: some View {
        VStack(spacing: 0) {
            if let current = viewModel.snapshot?.current {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                layout {
                    Text(TurkishFormatting.shortTemperature(current.temperature))
                        .font(.system(size: heroSize, weight: .semibold, design: .rounded))
                        .foregroundStyle(PofudukColor.ink)
                        .contentTransition(.numericText())
                    VStack(alignment: .leading, spacing: 2) {
                        Label {
                            Text(TurkishFormatting.conditionName(current.condition, isDay: current.isDay).sentenceCased)
                        } icon: {
                            WeatherIcon(condition: current.condition, isDay: current.isDay)
                                .accessibilityHidden(true)
                        }
                        .font(PofudukFont.headline)
                        Text("Hissedilen \(TurkishFormatting.shortTemperature(current.feelsLike))")
                            .font(PofudukFont.caption)
                    }
                    .foregroundStyle(PofudukColor.ink)
                }
                .accessibilityElement(children: .combine)
            }
            CharacterView(appearance: viewModel.appearance, size: 230,
                          // Not redrawn behind a full screen; where he is told to speak, he talks in the speech bar.
                          isPaused: viewModel.showSkyWorld || viewModel.showQuiz || viewModel.showMatchDay
                              || viewModel.showLongRange || viewModel.showTravel || viewModel.showClothing)
                .padding(.top, 8)
                .onTapGesture { viewModel.tapCharacter() }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Mini oyun için dokun.")
                .accessibilityIdentifier("pofuduk-character")
                .accessibilityAction(named: "Konuşmayı başlat veya duraklat") { viewModel.togglePause() }
        }
    }
}

#Preview("Demo") {
    HomeView(viewModel: DependencyContainer(speech: PreviewSpeechService(), initialDemoScenario: .rainyAfternoon).makeHomeViewModel())
}

#Preview("Dark") {
    HomeView(viewModel: DependencyContainer(speech: PreviewSpeechService(), initialDemoScenario: .sunny).makeHomeViewModel())
        .preferredColorScheme(.dark)
}
