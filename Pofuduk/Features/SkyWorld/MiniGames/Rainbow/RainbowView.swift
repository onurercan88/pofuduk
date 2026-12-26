import SwiftUI
import PofudukCore

/// The Gökkuşağı Adası game screen: the great rainbow with Pofuduk under it, the bar above, and below it the puzzle or
/// what the repaired part teaches. Everything is done by tapping.
struct RainbowView: View {
    let viewModel: RainbowViewModel
    let audio: GameAudioManager
    let reducesMotion: Bool
    @Environment(\.skyOutfit) private var skyOutfit
    let onExit: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var driver = GameFrameDriver()
    /// The panel's own height: it scrolls when it is taller than its share of the screen (small phone, large text).
    @State private var panelHeight = CGFloat.infinity

    var body: some View {
        ZStack {
            RainbowBackdrop(time: viewModel.clockNow, reducesMotion: reducesMotion).ignoresSafeArea()
            GeometryReader { screen in
                VStack(spacing: 8) {
                    RainbowHUD(viewModel: viewModel, onPause: { viewModel.pause() })
                    GeometryReader { geometry in
                        picture(size: geometry.size)
                    }
                    if viewModel.stage == .playing {
                        // The clues need more room, so "Kontrol et" shows on a small phone.
                        panel(maxHeight: screen.size.height * (viewModel.engine.stage == .clues ? 0.7 : 0.62))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            overlay
        }
        .onAppear {
            driver.onFrame = { [viewModel] dt in viewModel.step(by: dt) }
            driver.start()
        }
        .onDisappear { driver.stop() }   // whoever removes the screen has already stopped the voice
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { viewModel.pause() }
        }
        // The voice keeps quiet while VoiceOver reads the screen, so new words are announced instead.
        .onChange(of: audio.captionCount) { _, _ in
            AccessibilityNotification.Announcement(audio.captionLines.joined(separator: " ")).post()
        }
        // No identifier on this root: SwiftUI would hand it to the buttons inside and hide their own.
    }

    // MARK: Picture

    private func picture(size: CGSize) -> some View {
        let engine = viewModel.engine
        // The same numbers as `RainbowArch`, so Pofuduk stands inside the arch.
        let radius = max(0, min(size.width / 2 * 0.94, size.height * 0.9))
        let figure = min(80, radius * 0.5)
        return ZStack {
            RainbowArch(repaired: engine.solved, veiled: engine.stage == .missing && engine.phase == .puzzle,
                        time: reducesMotion ? 0 : viewModel.clockNow)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Gökkuşağı: \(RainbowStage.allCases.count) parçadan \(engine.solved) tanesi onarıldı.")
                .accessibilityIdentifier("rainbow-arch")
            CharacterFigure(appearance: CharacterAppearance(mood: viewModel.mood, theme: .sunny),
                            time: reducesMotion ? CharacterFigure.stillTime : viewModel.clockNow, showsShadow: false,
                            accessories: skyOutfit)
                .sized(figure)
                .position(x: size.width / 2, y: size.height / 2 + radius / 2 - figure / 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    // MARK: Panel and cards

    private func panel(maxHeight: CGFloat) -> some View {
        ScrollView {
            RainbowPanel(viewModel: viewModel, audio: audio)
                .background(GeometryReader { geometry in
                    Color.clear
                        .onAppear { panelHeight = geometry.size.height }
                        .onChange(of: geometry.size.height) { _, height in panelHeight = height }
                })
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(panelHeight, maxHeight))
        // Each new puzzle or card starts at its top, and takes no tap in its first moment.
        .id("\(viewModel.engine.stage.rawValue)-\(viewModel.engine.phase)")
    }

    @ViewBuilder private var overlay: some View {
        switch viewModel.stage {
        case .intro:
            RainbowIntroCard(viewModel: viewModel, audio: audio, onExit: onExit)
        case .paused:
            SkyPauseCard(idPrefix: "rainbow", onResume: { viewModel.resume() }, onExit: onExit)
        case .finished:
            if viewModel.result != nil {
                RainbowResultCard(viewModel: viewModel, audio: audio, reducesMotion: reducesMotion, onExit: onExit)
            }
        case .countdown, .playing:
            EmptyView()
        }
    }
}

/// Above the rainbow: pause, which puzzle, lives, the puzzle's time (Usta) and how many parts are repaired.
struct RainbowHUD: View {
    let viewModel: RainbowViewModel
    let onPause: () -> Void

    var body: some View {
        let engine = viewModel.engine
        let count = RainbowStage.allCases.count
        let number = engine.stage.rawValue + 1
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                SkyPauseButton(id: "rainbow-pause", isEnabled: viewModel.isPlaying, action: onPause)
                SkyHUDChip(label: "Bulmaca \(number) / \(count): \(engine.stage.title)", id: "rainbow-step") {
                    Image(systemName: "rainbow")
                    Text("\(number)/\(count) · \(engine.stage.title)")
                }
                SkyHUDChip(label: viewModel.hasLives ? "Can: \(engine.lives ?? 0)" : "Can yok, rahat keşif", id: "rainbow-lives") {
                    if viewModel.hasLives {
                        ForEach(0..<viewModel.maxLives, id: \.self) { index in
                            Image(systemName: index < (engine.lives ?? 0) ? "heart.fill" : "heart")
                        }
                    } else {
                        Image(systemName: "leaf.fill")
                        Text("Rahat")
                    }
                }
                if let seconds = viewModel.secondsLeft {
                    SkyHUDChip(label: "Kalan süre \(seconds) saniye", id: "rainbow-time") {
                        Image(systemName: "timer")
                        Text("\(seconds)").monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
            }
            ProgressView(value: Double(engine.solved), total: Double(count))
                .tint(PofudukColor.accent)
                .accessibilityHidden(true)
        }
        .font(PofudukFont.caption)
        .foregroundStyle(PofudukColor.ink)
        // The same limits as the other games' bars: larger text would push the pause button off a small screen.
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
