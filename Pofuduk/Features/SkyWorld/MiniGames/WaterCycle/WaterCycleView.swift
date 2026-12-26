import SwiftUI
import PofudukCore

/// The Yağmur Ormanı game screen: the step's picture with Pofuduk and the pieces, the bar above, and below it the
/// question, the task or the explanation. Every piece can be dragged or just tapped (or its destination tapped), and
/// with the sound off everything Pofuduk says is on screen.
struct WaterCycleView: View {
    let viewModel: WaterCycleViewModel
    let audio: GameAudioManager
    let reducesMotion: Bool
    @Environment(\.skyOutfit) private var skyOutfit
    let onExit: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var driver = GameFrameDriver()
    /// The panel's own height, for large text (it scrolls only when it is taller than its share of the screen).
    @State private var panelHeight = CGFloat.infinity
    /// The piece under the finger; falls back to nil when the drag ends, also when the system takes the touch away.
    @GestureState private var drag: WaterDrag? = nil

    var body: some View {
        // Only the sky fills the whole screen; the bar, picture and panel stay clear of the status bar and home
        // indicator.
        ZStack {
            WaterSkyBackground(stage: viewModel.engine.stage).ignoresSafeArea()
            GeometryReader { screen in
                VStack(spacing: 8) {
                    WaterCycleHUD(viewModel: viewModel, onPause: { viewModel.pause() })
                        .padding(.horizontal, 12)
                    // The picture is as wide as the screen, so its ground has no edges.
                    GeometryReader { geometry in
                        picture(size: geometry.size)
                    }
                    .zIndex(1)   // a dragged piece stays above the panel
                    VStack(spacing: 0) {
                        if viewModel.stage == .playing {
                            panel(maxHeight: screen.size.height * 0.55)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    // The picture's ground goes on under the panel to the bottom of the screen.
                    .background(alignment: .top) {
                        WaterSceneCanvas.groundColor(for: viewModel.engine.stage, phase: viewModel.engine.phase)
                            .frame(height: 1000)
                            .offset(y: -9)
                            .allowsHitTesting(false)
                    }
                }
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

    private func point(_ spot: WaterSpot, in size: CGSize) -> CGPoint {
        CGPoint(x: spot.x * size.width, y: spot.y * size.height)
    }

    private func picture(size: CGSize) -> some View {
        let engine = viewModel.engine
        let side = min(96, size.height * 0.34)
        return ZStack {
            WaterSceneCanvas(stage: engine.stage, phase: engine.phase, done: engine.doneMoves.count,
                             time: viewModel.clockNow, reducesMotion: reducesMotion)
                .accessibilityHidden(true)
            CharacterFigure(appearance: CharacterAppearance(mood: viewModel.mood, theme: .rainy),
                            time: reducesMotion ? CharacterFigure.stillTime : viewModel.clockNow, showsShadow: false,
                            accessories: skyOutfit)
                .sized(side)
                .position(x: side / 2 + 8, y: size.height - side / 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if engine.phase == .action, viewModel.stage == .playing {
                places(size: size)
                pieces(size: size)
            }
        }
    }

    /// Where the pieces go. At the last step each place is a button of its own.
    @ViewBuilder private func places(size: CGSize) -> some View {
        let engine = viewModel.engine
        if engine.stage == .ground {
            ForEach(engine.openMoves) { move in
                Button { viewModel.perform(move.id) } label: { WaterPlaceLabel(index: move.id) }
                    .accessibilityLabel(move.label)
                    .accessibilityIdentifier("water-target-\(move.id)")
                    .position(point(move.to, in: size))
            }
        } else if let move = engine.openMoves.first {
            Button { viewModel.perform(move.id) } label: { WaterRing() }
                .accessibilityHidden(true)   // the pieces are the buttons
                .position(point(move.to, in: size))
        }
    }

    private func pieces(size: CGSize) -> some View {
        let engine = viewModel.engine
        let isLast = engine.stage == .ground
        // The last step has one drop with several places to go.
        let moves = isLast ? Array(engine.openMoves.prefix(1)) : engine.openMoves
        return ForEach(moves) { move in
            WaterPieceIcon(stage: engine.stage)
                .contentShape(Circle())
                // Global space: the piece moves under the finger, so its own space would move with it.
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($drag) { value, state, _ in state = WaterDrag(id: move.id, offset: value.translation) }
                    .onEnded { value in
                        let moved = value.translation
                        if hypot(moved.width, moved.height) < 12 {
                            if !isLast { viewModel.perform(move.id) }   // a tap
                        } else {
                            let spot = WaterSpot(move.from.x + moved.width / size.width,
                                                 move.from.y + moved.height / size.height)
                            viewModel.release(move.id, at: spot, in: size)
                        }
                    })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(isLast ? "Su damlamız" : move.label)
                .accessibilityAddTraits(isLast ? [] : .isButton)
                .accessibilityAction { if !isLast { viewModel.perform(move.id) } }
                .accessibilityIdentifier("water-item-\(move.id)")
                .offset(drag?.id == move.id ? drag?.offset ?? .zero : .zero)
                .position(point(move.from, in: size))
        }
    }

    // MARK: Panel and cards

    @ViewBuilder private func panel(maxHeight: CGFloat) -> some View {
        if typeSize > .xLarge {
            // Large text scrolls, so the picture above keeps its room.
            ScrollView {
                WaterCyclePanel(viewModel: viewModel, audio: audio)
                    .background(GeometryReader { geometry in
                        Color.clear
                            .onAppear { panelHeight = geometry.size.height }
                            .onChange(of: geometry.size.height) { _, height in panelHeight = height }
                    })
            }
            .frame(height: min(panelHeight, maxHeight))
            // Each new question or task starts at its top.
            .id("\(viewModel.engine.stageIndex)-\(viewModel.engine.phase)")
        } else {
            WaterCyclePanel(viewModel: viewModel, audio: audio)
        }
    }

    @ViewBuilder private var overlay: some View {
        switch viewModel.stage {
        case .intro:
            WaterCycleIntroCard(viewModel: viewModel, onExit: onExit)
        case .paused:
            SkyPauseCard(idPrefix: "water", onResume: { viewModel.resume() }, onExit: onExit)
        case .finished:
            if viewModel.result != nil {
                WaterCycleResultCard(viewModel: viewModel, audio: audio, onExit: onExit)
            }
        case .countdown, .playing:
            EmptyView()
        }
    }
}

private struct WaterDrag: Equatable {
    let id: Int
    let offset: CGSize
}

/// Above the picture: pause, which step, lives, the question's time (Usta) and the way travelled.
struct WaterCycleHUD: View {
    let viewModel: WaterCycleViewModel
    let onPause: () -> Void

    var body: some View {
        let engine = viewModel.engine
        let count = WaterCycleEngine.stepCount
        // On an explanation the step just done still shows: stepsDone already counts it.
        let number = engine.phase == .explanation ? engine.stepsDone : min(engine.stepsDone + 1, count)
        let title = engine.phase == .ordering ? "Döngüyü sırala" : engine.stage.title
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                SkyPauseButton(id: "water-pause", isEnabled: viewModel.isPlaying, action: onPause)
                SkyHUDChip(label: "Adım \(number) / \(count): \(title)", id: "water-step") {
                    Image(systemName: "drop.fill")
                    Text("\(number)/\(count) · \(title)")
                }
                SkyHUDChip(label: viewModel.hasLives ? "Can: \(engine.lives ?? 0)" : "Can yok, rahat keşif", id: "water-lives") {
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
                    SkyHUDChip(label: "Kalan süre \(seconds) saniye", id: "water-time") {
                        Image(systemName: "timer")
                        Text("\(seconds)").monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
            }
            ProgressView(value: Double(engine.stepsDone), total: Double(count))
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

/// Below the picture: the question and its options, the task, the explanation, or the four names to put in order.
struct WaterCyclePanel: View {
    let viewModel: WaterCycleViewModel
    let audio: GameAudioManager

    @Environment(\.dynamicTypeSize) private var typeSize

    /// When this step appeared: the second tap of a double tap on "Devam" must not answer the next question.
    @State private var shownAt = Date()

    private func settled(_ action: () -> Void) {
        if Date().timeIntervalSince(shownAt) > 0.4 { action() }
    }

    var body: some View {
        let engine = viewModel.engine
        VStack(spacing: 8) {
            switch engine.phase {
            case .question:
                spoken(engine.question.prompt)
                    .font(PofudukFont.headline)
                    .accessibilityIdentifier("water-prompt")
                hint
                ForEach(engine.options) { option in
                    optionButton(option, ruledOut: engine.ruledOut.contains(option.id))
                }
            case .action:
                spoken(engine.stage.instruction)
                    .font(PofudukFont.headline)
                    .accessibilityIdentifier("water-instruction")
                if engine.action.required > 1 {
                    Text("\(engine.doneMoves.count) / \(engine.action.required)")
                        .font(PofudukFont.caption)
                        .monospacedDigit()
                }
            case .explanation:
                spoken(engine.stage.explanation)
                    .font(PofudukFont.body)
                    .accessibilityIdentifier("water-explanation")
                WeatherAdventureButton(title: "Devam") { viewModel.next() }
                    .accessibilityIdentifier("water-next")
            case .ordering:
                spoken(SkyWorldTexts.waterOrderPrompt)
                    .font(PofudukFont.headline)
                    .accessibilityIdentifier("water-prompt")
                hint
                // Two beside each other; one to a row at the largest sizes, so no name is cut off.
                let perRow = typeSize.isAccessibilitySize ? 1 : 2
                ForEach(Array(stride(from: 0, to: engine.orderCards.count, by: perRow)), id: \.self) { row in
                    HStack(spacing: 8) {
                        ForEach(Array(engine.orderCards.dropFirst(row).prefix(perRow))) { step in
                            orderButton(step, place: engine.placedSteps.firstIndex(of: step),
                                        wrong: engine.wrongCards.contains(step))
                        }
                    }
                }
            case .finished:
                EmptyView()
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(PofudukColor.ink)
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onChange(of: viewModel.engine.phase) { _, _ in shownAt = Date() }
    }

    /// The words on the panel, with the spoken one marked while Pofuduk reads them.
    @ViewBuilder private func spoken(_ text: String) -> some View {
        if audio.captionLines.contains(text) {
            WeatherAdventureSpokenText(sentences: audio.captionLines, track: audio.track)
        } else {
            Text(text)
        }
    }

    @ViewBuilder private var hint: some View {
        if let text = viewModel.engine.hint {
            Label(text, systemImage: "lightbulb.fill")
                .font(PofudukFont.body)
                .labelStyle(SkyBulletStyle())
                .accessibilityIdentifier("water-hint")
        }
    }

    /// A tried wrong option stays, struck through with a cross: not told by colour alone.
    private func optionButton(_ option: WaterOption, ruledOut: Bool) -> some View {
        Button { settled { viewModel.choose(option) } } label: {
            HStack(spacing: 8) {
                Image(systemName: ruledOut ? "xmark.circle.fill" : "drop")
                Text(option.text).strikethrough(ruledOut)
            }
            .font(PofudukFont.body)
            .frame(maxWidth: .infinity, minHeight: 30)
        }
        .buttonStyle(.bordered)
        .tint(PofudukColor.accent)
        .disabled(ruledOut)
        .accessibilityLabel(ruledOut ? "\(option.text), yanlış cevap" : option.text)
        .accessibilityIdentifier("water-option-\(option.id)")
    }

    private func orderButton(_ step: WaterStep, place: Int?, wrong: Bool) -> some View {
        Button {
            settled {
                viewModel.place(step)
                // A right card says nothing aloud, so VoiceOver is told where it went.
                if viewModel.engine.phase == .ordering, let at = viewModel.engine.placedSteps.firstIndex(of: step) {
                    AccessibilityNotification.Announcement("\(step.title), \(at + 1). sırada").post()
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let place { Image(systemName: "\(place + 1).circle.fill") }
                if wrong { Image(systemName: "xmark.circle.fill") }
                Text(step.title).strikethrough(wrong)
            }
            .font(PofudukFont.body)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.bordered)
        .tint(PofudukColor.accent)
        .disabled(place != nil || wrong)
        .accessibilityLabel(place.map { "\(step.title), \($0 + 1). sırada" } ?? (wrong ? "\(step.title), yanlış" : step.title))
        .accessibilityIdentifier("water-order-\(step.rawValue)")
    }
}
