import SwiftUI
import PofudukCore

/// The whole Sky World: the 3D (or flat) world behind, the top bar, Pofuduk's caption, and below it either the island
/// list or the chosen island's card. A mini game takes the whole screen while it is played.
struct SkyWorldView: View {
    let viewModel: SkyWorldViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var cloudFade = 1.0

    var body: some View {
        ZStack {
            if let session = viewModel.session {
                gameScreen(session)
                    .environment(\.skyOutfit, viewModel.outfit)
                    .environment(\.gameCardIsModal, true)
                    .transition(.skyClouds(still: viewModel.reducesMotion))
            } else {
                square
                    .transition(.skyClouds(still: viewModel.reducesMotion))
            }
        }
        // Into a game and back out: through the clouds.
        .animation(.easeOut(duration: viewModel.reducesMotion ? 0.3 : 0.8), value: viewModel.session == nil)
        .onAppear {
            viewModel.systemReducesMotion = reduceMotion
            viewModel.begin()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 1.1)) { cloudFade = 0 }
        }
        .onChange(of: reduceMotion) { _, value in viewModel.systemReducesMotion = value }
        .onChange(of: viewModel.audio.track.status) { _, status in viewModel.voiceChanged(speaking: status == .speaking) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { viewModel.pauseForBackground() }
        }
        .onDisappear { viewModel.coordinator.shutDown() }
        .sheet(item: Binding(get: { viewModel.sheet }, set: { viewModel.sheet = $0 })) { sheet in
            SkyWorldSheetView(viewModel: viewModel, sheet: sheet)
        }
        // No identifier on this root: SwiftUI hands it down to the buttons and cards inside and hides their own.
    }

    // MARK: Square

    private var square: some View {
        ZStack {
            world.ignoresSafeArea()
            VStack(spacing: 8) {
                SkyWorldTopBar(viewModel: viewModel)
                // Scrolls only when it has to (small phone, large text); the top bar stays where it is.
                ViewThatFits(in: .vertical) {
                    lowerPanel
                    ScrollView { lowerPanel }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            // The cloud the world comes out of when it opens.
            LinearGradient(colors: [PofudukColor.cloudTop, PofudukColor.cloudBottom], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .opacity(cloudFade)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        // `initial`: coming back from a game, the words are already there when the square appears.
        .onChange(of: viewModel.audio.captionCount, initial: true) { _, _ in
            if let words = viewModel.captionAnnouncement { AccessibilityNotification.Announcement(words).post() }
        }
    }

    private var lowerPanel: some View {
        VStack(spacing: 8) {
            caption
            bottomPanel
        }
    }

    @ViewBuilder private var world: some View {
        if let scene = viewModel.scene {
            ZStack {
                LinearGradient(colors: [Color(SkyWorldPalette.skyTop), Color(SkyWorldPalette.skyHorizon)],
                               startPoint: .top, endPoint: .bottom)
                SkyWorldARViewContainer(scene: scene)
            }
            .accessibilityHidden(true)
        } else {
            SkyWorldFlatView(viewModel: viewModel)
        }
    }

    @ViewBuilder private var caption: some View {
        let audio = viewModel.audio
        if !audio.captionLines.isEmpty {
            WeatherAdventureSpokenText(sentences: audio.captionLines, track: audio.track)
                .font(PofudukFont.body)
                .foregroundStyle(PofudukColor.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                // Opaque underneath: in the flat view the island names would show through the words.
                .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityIdentifier("sky-caption")
        }
    }

    @ViewBuilder private var bottomPanel: some View {
        if let info = viewModel.selectedInfo {
            IslandCardView(info: info, viewModel: viewModel)
        } else {
            IslandListView(viewModel: viewModel)
        }
    }

    // MARK: Game

    @ViewBuilder private func gameScreen(_ session: MiniGameSession) -> some View {
        switch session {
        case .star(let game):
            StarCatcherView(viewModel: game, audio: viewModel.audio, reducesMotion: viewModel.reducesMotion) {
                viewModel.leaveGame()
            }
        case .water(let game):
            WaterCycleView(viewModel: game, audio: viewModel.audio, reducesMotion: viewModel.reducesMotion) {
                viewModel.leaveGame()
            }
        case .snow(let game):
            SnowflakeView(viewModel: game, audio: viewModel.audio, reducesMotion: viewModel.reducesMotion) {
                viewModel.leaveGame()
            }
        case .rainbow(let game):
            RainbowView(viewModel: game, audio: viewModel.audio, reducesMotion: viewModel.reducesMotion) {
                viewModel.leaveGame()
            }
        case .storm(let game):
            StormEscapeView(viewModel: game, audio: viewModel.audio, reducesMotion: viewModel.reducesMotion,
                            scene3D: viewModel.stormScene) {
                viewModel.leaveGame()
            }
        }
    }
}
