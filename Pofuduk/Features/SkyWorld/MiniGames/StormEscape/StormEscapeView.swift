import SwiftUI
import PofudukCore

/// The Fırtına Vadisi game screen: valley, Pofuduk, the top bar, the caption and the steering buttons, with the
/// rules, countdown, pause and result cards over it. Playable with a finger drag, with the two arrow buttons, or
/// with VoiceOver's adjustable action; with the sound off, everything Pofuduk says is shown as text.
struct StormEscapeView: View {
    let viewModel: StormEscapeViewModel
    let audio: GameAudioManager
    let reducesMotion: Bool
    /// The valley in 3D; nil draws it flat.
    var scene3D: StormEscapeScene?
    @Environment(\.skyOutfit) private var skyOutfit
    let onExit: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var driver = GameFrameDriver()

    var body: some View {
        // Only the valley fills the whole screen; the bar, buttons and cards stay clear of the status bar and home
        // indicator (a bar drawn under the status bar cannot be tapped).
        ZStack {
            GeometryReader { geometry in
                field(size: geometry.size)
            }
            .ignoresSafeArea()
            VStack(spacing: 8) {
                StormEscapeHUD(viewModel: viewModel, onPause: { viewModel.pause() })
                Spacer(minLength: 0)
                caption
                controls
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            overlay
        }
        .background(Color(red: 0.27, green: 0.24, blue: 0.50).ignoresSafeArea())
        .onAppear {
            scene3D?.stage.dress(skyOutfit.filter { $0 != .stormShield })
            driver.onFrame = { [viewModel, scene3D, reducesMotion] dt in
                viewModel.step(by: dt)
                scene3D?.draw(viewModel.engine, mood: viewModel.mood, time: viewModel.clockNow, reducesMotion: reducesMotion)
            }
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
        let projection = StormProjection(size: size)
        let engine = viewModel.engine
        let spot = projection.point(x: engine.playerX, depth: 0)
        let blinking = engine.isInvulnerable && !engine.isProtected
        return ZStack {
            if let scene3D {
                StormEscapeBackdrop()
                StormEscapeSceneContainer(scene: scene3D)
                    .allowsHitTesting(false)
            } else {
                StormEscapeCanvas(engine: engine, time: viewModel.clockNow, reducesMotion: reducesMotion)
            }
            if viewModel.isLightningFlashing, !reducesMotion {
                Color.white.opacity(0.14).allowsHitTesting(false)
            }
            if viewModel.isHitFlashing, !reducesMotion {
                Color(red: 1, green: 0.6, blue: 0.7).opacity(0.16).allowsHitTesting(false)
            }
            if scene3D == nil {
                pofuduk(at: spot, blinking: blinking, engine: engine, size: size)
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
            guard viewModel.isPlaying else { return }
            viewModel.steer(to: projection.lane(forScreenX: value.location.x))
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Oyun alanı. \(viewModel.accessibilitySummary)")
        .accessibilityHint("Sağa ya da sola kaydırmak için yukarı veya aşağı kaydır.")
        .accessibilityAdjustableAction { direction in
            guard viewModel.isPlaying else { return }
            viewModel.nudge(direction == .increment ? 1 : -1)
        }
    }

    private func pofuduk(at spot: CGPoint, blinking: Bool, engine: StormEscapeEngine, size: CGSize) -> some View {
        let opacity: Double = blinking ? (reducesMotion ? 0.6 : 0.55 + 0.45 * abs(sin(viewModel.clockNow * 8))) : 1
        // Sized by the field, to match the hit area (see `StormEscapeTuning.playerHalfWidth`).
        let side = StormProjection(size: size).halfWidth * 0.55
        return ZStack {
            CharacterFigure(appearance: CharacterAppearance(mood: engine.isDazed ? .surprised : viewModel.mood, theme: .stormy),
                            time: reducesMotion ? CharacterFigure.stillTime : viewModel.clockNow, showsShadow: false,
                            accessories: skyOutfit.filter { $0 != .stormShield })
                .sized(side)
                .opacity(opacity)
            if engine.hasShield {
                Circle()
                    .strokeBorder(Color(red: 1, green: 0.55, blue: 0.75), style: StrokeStyle(lineWidth: 4, dash: [8, 5]))
                    .frame(width: side * 1.15, height: side * 1.15)
                Image(systemName: "umbrella.fill")
                    .font(.system(size: side * 0.22))
                    .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.75))
                    .offset(x: side * 0.42, y: -side * 0.4)
            }
            if engine.isProtected {
                Circle()
                    .stroke(Color(red: 0.55, green: 0.95, blue: 0.85), lineWidth: 5)
                    .frame(width: side * 1.22, height: side * 1.22)
            }
        }
        .position(x: spot.x, y: spot.y - side * 0.37)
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
                .accessibilityIdentifier("storm-caption")
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // bigger text would cover Pofuduk
                .allowsHitTesting(false)                       // a drag goes through to the field
        }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            WeatherAdventureLaneButton(systemImage: "arrow.left", label: "Sola git") { viewModel.nudge(-1) }
                .accessibilityIdentifier("storm-left")
            WeatherAdventureLaneButton(systemImage: "arrow.right", label: "Sağa git") { viewModel.nudge(1) }
                .accessibilityIdentifier("storm-right")
        }
        .opacity(viewModel.isPlaying ? 1 : 0.5)
        .disabled(!viewModel.isPlaying)
    }

    // MARK: Cards

    @ViewBuilder private var overlay: some View {
        switch viewModel.stage {
        case .intro:
            StormEscapeIntroCard(viewModel: viewModel, onExit: onExit)
        case .countdown:
            if let label = viewModel.clock.countdownLabel {
                Text(label)
                    .font(.system(size: 88, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 6)
                    .accessibilityLabel(label == "BAŞLA!" ? "Başla" : label)
                    .accessibilityIdentifier("storm-countdown")
                    .allowsHitTesting(false)
            }
        case .paused:
            SkyPauseCard(idPrefix: "storm", onResume: { viewModel.resume() }, onExit: onExit)
        case .finished:
            if viewModel.result != nil {
                StormEscapeResultCard(viewModel: viewModel, audio: audio, onExit: onExit)
            }
        case .playing:
            EmptyView()
        }
    }
}

/// Above the field: pause, time, lives (none in Rahat Keşif), the collected stars and suns, the wind.
struct StormEscapeHUD: View {
    let viewModel: StormEscapeViewModel
    let onPause: () -> Void

    var body: some View {
        let engine = viewModel.engine
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                SkyPauseButton(id: "storm-pause", isEnabled: viewModel.stage == .countdown || viewModel.isPlaying,
                               action: onPause)
                if viewModel.showsTime {
                    SkyHUDChip(label: "Kalan süre \(viewModel.secondsLeft) saniye", id: "storm-time") {
                        Image(systemName: "timer")
                        Text("\(viewModel.secondsLeft)").monospacedDigit()
                    }
                }
                SkyHUDChip(label: viewModel.hasLives ? "Can: \(engine.lives ?? 0)" : "Can yok, rahat keşif", id: "storm-lives") {
                    if viewModel.hasLives {
                        ForEach(0..<viewModel.maxLives, id: \.self) { index in
                            Image(systemName: index < (engine.lives ?? 0) ? "heart.fill" : "heart")
                        }
                    } else {
                        Image(systemName: "leaf.fill")
                        Text("Rahat")
                    }
                }
                SkyHUDChip(label: "\(engine.stars) yıldız, \(engine.suns) güneş", id: "storm-collected") {
                    Image(systemName: "star.fill")
                    Text("\(engine.stars)").monospacedDigit()
                    Image(systemName: "sun.max.fill")
                    Text("\(engine.suns)").monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .font(PofudukFont.caption)
            .foregroundStyle(PofudukColor.ink)
            ProgressView(value: engine.progress)
                .tint(PofudukColor.accent)
                .background(PofudukColor.surfaceStrong, in: Capsule())   // the empty track vanishes into the sky
                .accessibilityHidden(true)
            if engine.activeWind != 0 {
                SkyHUDChip(label: engine.activeWind > 0 ? "Rüzgâr sağa esiyor" : "Rüzgâr sola esiyor", id: "storm-wind") {
                    Image(systemName: "wind")
                    Text(engine.activeWind > 0 ? "Rüzgâr →" : "← Rüzgâr")
                }
                .font(PofudukFont.caption)
                .foregroundStyle(PofudukColor.ink)
            }
        }
        // The same limits as the arcade game's bar: larger text would push the pause button off a small screen.
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
