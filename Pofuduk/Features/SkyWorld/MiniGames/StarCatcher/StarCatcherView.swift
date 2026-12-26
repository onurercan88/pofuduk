import SwiftUI
import PofudukCore

/// The Güneş Adası game screen: the sunny sky, Pofuduk, the top bar, the caption and the four steering buttons, with
/// the rules, countdown, pause and result cards over it. Playable with a finger drag, with the arrow buttons, or with
/// VoiceOver's actions; with the sound off, everything Pofuduk says is shown as text.
struct StarCatcherView: View {
    let viewModel: StarCatcherViewModel
    let audio: GameAudioManager
    let reducesMotion: Bool
    @Environment(\.skyOutfit) private var skyOutfit
    let onExit: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var driver = GameFrameDriver()
    /// Falls back to false when a drag ends, also when the system takes the touch away.
    @GestureState private var isDragging = false

    var body: some View {
        // Only the sky fills the whole screen; the bar, buttons and cards stay clear of the status bar and home
        // indicator.
        ZStack {
            GeometryReader { geometry in
                field(size: geometry.size)
            }
            .ignoresSafeArea()
            VStack(spacing: 8) {
                StarCatcherHUD(viewModel: viewModel, onPause: { viewModel.pause() })
                caption   // at the top: Pofuduk flies low, so words down there would cover him
                Spacer(minLength: 0)
                controls
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            overlay
        }
        .background(Color(red: 0.52, green: 0.78, blue: 0.98).ignoresSafeArea())
        .onAppear {
            driver.onFrame = { [viewModel] dt in viewModel.step(by: dt) }
            driver.start()
        }
        .onDisappear { driver.stop() }   // whoever removes the screen has already stopped the voice
        // VoiceOver reads the captions itself (Pofuduk's voice stays quiet then).
        .onChange(of: audio.captionCount) { _, _ in
            var words = AttributedString(audio.captionLines.joined(separator: " "))
            words.accessibilitySpeechAnnouncementPriority = .high   // the spoken way must not cut it off
            AccessibilityNotification.Announcement(words).post()
        }
        .onChange(of: viewModel.guidanceCount) { _, _ in
            AccessibilityNotification.Announcement(viewModel.guidance).post()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { viewModel.pause() }
        }
        // No identifier on this root: SwiftUI would hand it to the buttons inside and hide their own.
    }

    // MARK: Field

    private func field(size: CGSize) -> some View {
        let projection = StarProjection(size: size)
        let engine = viewModel.engine
        return ZStack {
            StarCatcherCanvas(engine: engine, time: viewModel.clockNow, reducesMotion: reducesMotion)
            if viewModel.isHitFlashing, !reducesMotion {
                Color(red: 1, green: 0.6, blue: 0.7).opacity(0.16).allowsHitTesting(false)
            }
            pofuduk(at: projection.point(x: engine.playerX, y: engine.playerY), engine: engine, projection: projection)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                viewModel.drag(dx: Double(value.translation.width / projection.unit),
                               dy: Double(-value.translation.height / projection.unit))
            })
        .onChange(of: isDragging) { _, dragging in
            if !dragging { viewModel.endDrag() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Oyun alanı. \(viewModel.accessibilitySummary)")
        .accessibilityHint("Sağa ya da sola uçmak için yukarı veya aşağı kaydır. Yükselmek ve alçalmak için eylemleri kullan.")
        .accessibilityAdjustableAction { direction in
            viewModel.nudge(dx: direction == .increment ? 1 : -1, dy: 0)
        }
        .accessibilityAction(named: "Yukarı çık") { viewModel.nudge(dx: 0, dy: 1) }
        .accessibilityAction(named: "Aşağı in") { viewModel.nudge(dx: 0, dy: -1) }
    }

    private func pofuduk(at spot: CGPoint, engine: StarCatcherEngine, projection: StarProjection) -> some View {
        let opacity: Double = engine.isInvulnerable ? (reducesMotion ? 0.6 : 0.55 + 0.45 * abs(sin(viewModel.clockNow * 8))) : 1
        let size = projection.length(0.56)   // as wide as fits at the side limits
        // He leans into the way he is steering and stretches a little when climbing or diving.
        let lean = reducesMotion ? 0 : max(-1, min(1, (engine.targetX - engine.playerX) * 3))
        let climb = reducesMotion ? 0 : max(-1, min(1, (engine.targetY - engine.playerY) * 3))
        return ZStack {
            if engine.isRainbowTime {
                Circle()
                    .stroke(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center),
                            lineWidth: 6)
                    .frame(width: size * 1.1, height: size * 1.1)
            }
            CharacterFigure(appearance: CharacterAppearance(mood: engine.isDazed ? .surprised : viewModel.mood, theme: .sunny),
                            time: reducesMotion ? CharacterFigure.stillTime : viewModel.clockNow, showsShadow: false,
                            accessories: skyOutfit)
                .sized(size)
                .scaleEffect(x: 1 - abs(climb) * 0.04, y: 1 + abs(climb) * 0.07)
                .rotationEffect(.degrees(lean * 16))
                .opacity(opacity)
        }
        .position(spot)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Caption and controls

    @ViewBuilder private var caption: some View {
        if !audio.captionLines.isEmpty, viewModel.stage == .playing || viewModel.stage == .countdown {
            WeatherAdventureSpokenText(sentences: audio.captionLines, track: audio.track)
                .font(PofudukFont.body)
                .foregroundStyle(PofudukColor.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityIdentifier("star-caption")
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // bigger text would cover the sky
                .allowsHitTesting(false)                       // a drag goes through to the sky
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            WeatherAdventureLaneButton(systemImage: "arrow.left", label: "Sola git") { viewModel.nudge(dx: -1, dy: 0) }
                .accessibilityIdentifier("star-left")
            WeatherAdventureLaneButton(systemImage: "arrow.up", label: "Yukarı çık") { viewModel.nudge(dx: 0, dy: 1) }
                .accessibilityIdentifier("star-up")
            WeatherAdventureLaneButton(systemImage: "arrow.down", label: "Aşağı in") { viewModel.nudge(dx: 0, dy: -1) }
                .accessibilityIdentifier("star-down")
            WeatherAdventureLaneButton(systemImage: "arrow.right", label: "Sağa git") { viewModel.nudge(dx: 1, dy: 0) }
                .accessibilityIdentifier("star-right")
        }
        .opacity(viewModel.isPlaying ? 1 : 0.5)
        .disabled(!viewModel.isPlaying)
    }

    // MARK: Cards

    @ViewBuilder private var overlay: some View {
        switch viewModel.stage {
        case .intro:
            StarCatcherIntroCard(viewModel: viewModel, onExit: onExit)
        case .countdown:
            if let label = viewModel.clock.countdownLabel {
                Text(label)
                    .font(.system(size: 88, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 6)
                    .accessibilityLabel(label == "BAŞLA!" ? "Başla" : label)
                    .accessibilityIdentifier("star-countdown")
                    .allowsHitTesting(false)
            }
        case .paused:
            SkyPauseCard(idPrefix: "star", onResume: { viewModel.resume() }, onExit: onExit)
        case .finished:
            if viewModel.result != nil {
                StarCatcherResultCard(viewModel: viewModel, audio: audio, onExit: onExit)
            }
        case .playing:
            EmptyView()
        }
    }
}

/// Above the sky: pause, time (not in Rahat Keşif), lives, the collected stars and sun sparks, the wind, the rainbow.
struct StarCatcherHUD: View {
    let viewModel: StarCatcherViewModel
    let onPause: () -> Void

    var body: some View {
        let engine = viewModel.engine
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                SkyPauseButton(id: "star-pause", isEnabled: viewModel.stage == .countdown || viewModel.isPlaying,
                               action: onPause)
                if viewModel.showsTime {
                    SkyHUDChip(label: "Kalan süre \(viewModel.secondsLeft) saniye", id: "star-time") {
                        Image(systemName: "timer")
                        Text("\(viewModel.secondsLeft)").monospacedDigit()
                    }
                }
                SkyHUDChip(label: viewModel.hasLives ? "Can: \(engine.lives ?? 0)" : "Can yok, rahat keşif", id: "star-lives") {
                    if viewModel.hasLives {
                        ForEach(0..<viewModel.maxLives, id: \.self) { index in
                            Image(systemName: index < (engine.lives ?? 0) ? "heart.fill" : "heart")
                        }
                    } else {
                        Image(systemName: "leaf.fill")
                        Text("Rahat")
                    }
                }
                SkyHUDChip(label: "\(engine.stars) yıldız, \(engine.suns) güneş parçacığı", id: "star-collected") {
                    Image(systemName: "star.fill")
                    Text("\(engine.stars)").monospacedDigit()
                    Image(systemName: "sun.max.fill")
                    Text("\(engine.suns)").monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            ProgressView(value: engine.progress)
                .tint(PofudukColor.accent)
                .accessibilityHidden(true)
            if engine.activeWind != 0 {
                SkyHUDChip(label: engine.activeWind > 0 ? "Rüzgâr sağa esiyor" : "Rüzgâr sola esiyor", id: "star-wind") {
                    Image(systemName: "wind")
                    Text(engine.activeWind > 0 ? "Rüzgâr →" : "← Rüzgâr")
                }
            }
            if engine.isRainbowTime {
                SkyHUDChip(label: "Gökkuşağı zamanı: puanlar iki kat", id: "star-rainbow") {
                    Image(systemName: "rainbow")
                    Text("Puan ×2")
                }
            }
        }
        .font(PofudukFont.caption)
        .foregroundStyle(PofudukColor.ink)
        // The same limits as the other games' bars: larger text would push the pause button off a small screen.
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
