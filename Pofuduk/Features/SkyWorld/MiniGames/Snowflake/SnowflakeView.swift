import SwiftUI
import PofudukCore

/// The Karlı Dağlar game screen: the crystal on a deep blue plate with Pofuduk beside it, the bar above, and below it
/// the puzzle's buttons or what the finished crystal teaches. Everything can be done by tapping; arms can also be
/// dragged up to the crystal, rings turned with a finger and the finished crystal tipped and turned.
struct SnowflakeView: View {
    let viewModel: SnowflakeViewModel
    let audio: GameAudioManager
    let reducesMotion: Bool
    @Environment(\.skyOutfit) private var skyOutfit
    let onExit: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var driver = GameFrameDriver()
    /// The panel's own height, for large text (it scrolls only when it is taller than its share of the screen).
    @State private var panelHeight = CGFloat.infinity
    @State private var ringDrag: RingDrag?
    @State private var tiltDrag: TiltDrag?
    /// True while a finger holds the finished crystal; falls back by itself also when the touch is taken away.
    @GestureState private var isTilting = false

    var body: some View {
        // Only the backdrop fills the whole screen; the bar, plate and panel stay clear of the status bar and home
        // indicator.
        ZStack {
            SnowBackdrop(time: viewModel.clockNow, reducesMotion: reducesMotion).ignoresSafeArea()
            GeometryReader { screen in
                VStack(spacing: 8) {
                    SnowflakeHUD(viewModel: viewModel, onPause: { viewModel.pause() })
                    GeometryReader { geometry in
                        picture(size: geometry.size)
                    }
                    // Under the rules card only its edges would show: half a face and a corner of the plate.
                    .opacity(viewModel.stage == .intro ? 0 : 1)
                    if viewModel.stage == .playing {
                        panel(maxHeight: screen.size.height * 0.55)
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
        let side = max(0, min(size.width, size.height))
        let figure = min(72, side * 0.24)
        return ZStack {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(SnowPalette.plate.opacity(0.96))
                crystal(side: side)
            }
            .frame(width: side, height: side)
            .position(x: size.width / 2, y: size.height / 2)
            CharacterFigure(appearance: CharacterAppearance(mood: viewModel.mood, theme: .snowy),
                            time: reducesMotion ? CharacterFigure.stillTime : viewModel.clockNow, showsShadow: false,
                            accessories: skyOutfit)
                .sized(figure)
                .position(x: (size.width - side) / 2 + figure / 2, y: (size.height + side) / 2 - figure / 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// A pause must not give extra time to look or to think, so the crystal is put away.
    private var isCovered: Bool {
        viewModel.stage == .paused && (viewModel.engine.phase == .looking || viewModel.engine.phase == .puzzle)
    }

    private var currentPicture: SnowPicture {
        let engine = viewModel.engine
        if isCovered { return .hidden }
        switch engine.phase {
        case .looking, .finished:
            return .whole(engine.arm)
        case .explanation:
            var pose = viewModel.pose
            // A slow sway shows that the plate has a thickness.
            if !reducesMotion, !isTilting { pose = pose.turned(yawBy: sin(viewModel.clockNow * 0.8) * 8, pitchBy: 0) }
            return .solid(engine.arm, pose)
        case .puzzle:
            switch engine.puzzle {
            case .missingArm: return .missing(engine.arm, at: engine.missingArm)
            case .rings: return .rings(engine.arm, turns: engine.turns)
            case .symmetry: return .broken(engine.arm, survives: engine.survives, draft: engine.draft)
            case .memory: return .hidden
            }
        }
    }

    private var pictureDescription: String {
        let engine = viewModel.engine
        let whole = "Altı kollu kar kristali. Her kolda \(engine.arm.summary)."
        if isCovered { return "Kristal saklandı." }
        switch engine.phase {
        case .looking, .finished: return whole
        case .explanation: return "Biten kristal. \(whole)"
        case .puzzle:
            switch engine.puzzle {
            case .missingArm: return "Bir kolu eksik kristal. Diğer kollarda \(engine.arm.summary)."
            case .rings: return "Halkaları kaymış kristal."
            case .symmetry: return "Kırık kristal. \(engine.brokenSummary)"
            case .memory: return "Kristal saklandı."
            }
        }
    }

    @ViewBuilder private func crystal(side: CGFloat) -> some View {
        let engine = viewModel.engine
        let canvas = SnowCrystalCanvas(picture: currentPicture)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pictureDescription)
            .accessibilityIdentifier("snow-crystal")
        if engine.phase == .explanation {
            canvas
                .gesture(tiltGesture)
                .accessibilityAdjustableAction { direction in
                    viewModel.turnCrystal(yaw: direction == .increment ? 15 : -15, pitch: 0)
                }
        } else if engine.phase == .puzzle, engine.puzzle == .rings {
            canvas.gesture(ringGesture(side: side))
        } else {
            canvas
        }
    }

    private var tiltGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .updating($isTilting) { _, state, _ in state = true }
            .onChanged { value in
                // A new finger starts from how the crystal is held now.
                let drag = tiltDrag.flatMap { $0.start == value.startLocation ? $0 : nil }
                    ?? TiltDrag(start: value.startLocation, pose: viewModel.pose)
                tiltDrag = drag
                viewModel.hold(drag.pose.turned(yawBy: value.translation.width * 0.5,
                                                pitchBy: value.translation.height * 0.5))
            }
            .onEnded { _ in tiltDrag = nil }
    }

    /// A finger going round the centre turns the ring it started on.
    private func ringGesture(side: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let frame = SnowFrame(size: CGSize(width: side, height: side))
                func angle(_ point: CGPoint) -> Double {
                    atan2(Double(frame.centre.y - point.y), Double(point.x - frame.centre.x)) * 180 / .pi
                }
                var drag = ringDrag.flatMap { $0.start == value.startLocation ? $0 : nil }
                    ?? RingDrag(start: value.startLocation, ring: ring(at: value.startLocation, in: frame),
                                angle: angle(value.startLocation))
                var delta = angle(value.location) - drag.angle
                if delta > 180 { delta -= 360 } else if delta < -180 { delta += 360 }
                drag.angle = angle(value.location)
                drag.carried += delta
                while drag.carried >= SnowGeometry.turnDegrees {
                    viewModel.turnRing(drag.ring)
                    drag.carried -= SnowGeometry.turnDegrees
                }
                while drag.carried <= -SnowGeometry.turnDegrees {
                    viewModel.turnRing(drag.ring, by: -1)
                    drag.carried += SnowGeometry.turnDegrees
                }
                ringDrag = drag
            }
            .onEnded { _ in ringDrag = nil }
    }

    private func ring(at point: CGPoint, in frame: SnowFrame) -> Int {
        let radius = Double(hypot(point.x - frame.centre.x, point.y - frame.centre.y) / max(frame.scale, 1))
        let edges = SnowGeometry.ringEdges(viewModel.engine.turns.count)
        return edges.dropFirst().firstIndex { radius < $0 }.map { $0 - 1 } ?? max(0, viewModel.engine.turns.count - 1)
    }

    // MARK: Panel and cards

    @ViewBuilder private func panel(maxHeight: CGFloat) -> some View {
        if typeSize > .xLarge {
            // Large text scrolls, so the picture above keeps its room.
            ScrollView {
                SnowflakePanel(viewModel: viewModel, audio: audio)
                    .background(GeometryReader { geometry in
                        Color.clear
                            .onAppear { panelHeight = geometry.size.height }
                            .onChange(of: geometry.size.height) { _, height in panelHeight = height }
                    })
            }
            .frame(height: min(panelHeight, maxHeight))
            // Each new puzzle or card starts at its top.
            .id("\(viewModel.engine.puzzle.rawValue)-\(viewModel.engine.phase)")
        } else {
            SnowflakePanel(viewModel: viewModel, audio: audio)
        }
    }

    @ViewBuilder private var overlay: some View {
        switch viewModel.stage {
        case .intro:
            SnowflakeIntroCard(viewModel: viewModel, onExit: onExit)
        case .paused:
            SkyPauseCard(idPrefix: "snow", onResume: { viewModel.resume() }, onExit: onExit)
        case .finished:
            if viewModel.result != nil {
                SnowflakeResultCard(viewModel: viewModel, audio: audio, onExit: onExit)
            }
        case .countdown, .playing:
            EmptyView()
        }
    }
}

private struct RingDrag {
    let start: CGPoint
    let ring: Int
    var angle: Double
    var carried = 0.0
}

private struct TiltDrag {
    let start: CGPoint
    let pose: SnowPose
}

/// Above the plate: pause, which crystal, lives, the puzzle's time (Usta) and how many are finished.
struct SnowflakeHUD: View {
    let viewModel: SnowflakeViewModel
    let onPause: () -> Void

    var body: some View {
        let engine = viewModel.engine
        let count = SnowPuzzle.allCases.count
        let number = engine.puzzle.rawValue + 1
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                SkyPauseButton(id: "snow-pause", isEnabled: viewModel.isPlaying, action: onPause)
                SkyHUDChip(label: "Kristal \(number) / \(count): \(engine.puzzle.title)", id: "snow-step") {
                    Image(systemName: "snowflake")
                    Text("\(number)/\(count) · \(engine.puzzle.title)")
                }
                SkyHUDChip(label: viewModel.hasLives ? "Can: \(engine.lives ?? 0)" : "Can yok, rahat keşif", id: "snow-lives") {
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
                    SkyHUDChip(label: "Kalan süre \(seconds) saniye", id: "snow-time") {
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

/// Below the plate: the puzzle and its buttons, or the finished crystal's lesson.
struct SnowflakePanel: View {
    let viewModel: SnowflakeViewModel
    let audio: GameAudioManager

    @Environment(\.dynamicTypeSize) private var typeSize
    /// The arm being dragged towards the crystal; falls back to nil when the drag ends.
    @GestureState private var drag: ArmDrag? = nil
    /// When this step appeared: the second tap of a double tap must not act on the button that took its place.
    @State private var shownAt = Date()

    private func settled(_ action: () -> Void) {
        if Date().timeIntervalSince(shownAt) > 0.4 { action() }
    }

    private struct ArmDrag: Equatable {
        let index: Int
        let offset: CGSize
    }

    /// Buttons side by side; one under another at the largest text sizes.
    private var row: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
    }

    var body: some View {
        let engine = viewModel.engine
        VStack(spacing: 8) {
            switch engine.phase {
            case .looking:
                spoken(SkyWorldTexts.snowLookPrompt)
                    .font(PofudukFont.headline)
                    .accessibilityIdentifier("snow-prompt")
                if let seconds = viewModel.lookSecondsLeft {
                    Text("\(seconds) saniye").font(PofudukFont.caption).monospacedDigit()
                }
                hint
                WeatherAdventureButton(title: "Hazırım") { settled { viewModel.ready() } }
                    .accessibilityIdentifier("snow-ready")
            case .puzzle:
                spoken(viewModel.prompt)
                    .font(PofudukFont.headline)
                    .accessibilityIdentifier("snow-prompt")
                if engine.puzzle == .rings, viewModel.linksRings,
                   !audio.captionLines.contains(SkyWorldTexts.snowLinkedRings) {
                    Text(SkyWorldTexts.snowLinkedRings).font(PofudukFont.caption)
                }
                hint
                switch engine.puzzle {
                case .missingArm, .memory: armChoices
                case .rings: ringButtons
                case .symmetry: placeButtons
                }
            case .explanation:
                spoken(SkyWorldTexts.snowFactLine(engine.puzzle))
                    .font(PofudukFont.body)
                    .accessibilityIdentifier("snow-fact")
                Text("Kristali çevir").font(PofudukFont.caption)
                HStack(spacing: 8) {
                    turnButton("arrow.left", "Kristali sola çevir", id: "snow-turn-left", yaw: -15, pitch: 0)
                    turnButton("arrow.right", "Kristali sağa çevir", id: "snow-turn-right", yaw: 15, pitch: 0)
                    turnButton("arrow.up", "Kristali yukarı eğ", id: "snow-turn-up", yaw: 0, pitch: -15)
                    turnButton("arrow.down", "Kristali aşağı eğ", id: "snow-turn-down", yaw: 0, pitch: 15)
                }
                WeatherAdventureButton(title: "Devam") { settled { viewModel.next() } }
                    .accessibilityIdentifier("snow-next")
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
        // Solid underneath: the scenery behind would show through as smudges.
        .background(.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
        if !viewModel.hintLines.isEmpty {
            Label(viewModel.hintLines.joined(separator: " "), systemImage: "lightbulb.fill")
                .font(PofudukFont.body)
                .labelStyle(SkyBulletStyle())
                .accessibilityIdentifier("snow-hint")
        }
    }

    // MARK: Arms to choose from

    /// The arms take the place "Hazırım" had, so they wait out a double tap too.
    private func choose(_ index: Int) {
        settled { viewModel.pick(index) }
    }

    private var armChoices: some View {
        HStack(spacing: 8) {
            ForEach(viewModel.engine.options.indices, id: \.self) { index in
                armChoice(index)
            }
        }
    }

    @ViewBuilder private func armChoice(_ index: Int) -> some View {
        let engine = viewModel.engine
        if engine.options.indices.contains(index) {
            let arm = engine.options[index]
            let ruledOut = engine.ruledOut.contains(index)
            // A tried wrong arm stays, faded and crossed: not told by colour alone.
            let card = VStack(spacing: 2) {
                SnowArmIcon(arm: arm).frame(height: 104).opacity(ruledOut ? 0.35 : 1)
                Image(systemName: ruledOut ? "xmark.circle.fill" : "circle")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .background(SnowPalette.plate, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
            let words = "\(index + 1). kol\(ruledOut ? ", yanlış" : ""): \(arm.summary)"
            if typeSize > .xLarge {
                // The panel scrolls here, so the arm is only tapped.
                Button { choose(index) } label: { card }
                    .buttonStyle(.plain)
                    .accessibilityLabel(words)
                    .accessibilityIdentifier("snow-option-\(index)")
            } else {
                card
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .updating($drag) { value, state, _ in state = ArmDrag(index: index, offset: value.translation) }
                        .onEnded { value in
                            let moved = value.translation
                            // A tap, or the arm carried up to the crystal.
                            if hypot(moved.width, moved.height) < 12 || moved.height < -60 { choose(index) }
                        })
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(words)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { choose(index) }
                    .accessibilityIdentifier("snow-option-\(index)")
                    .offset(drag?.index == index ? drag?.offset ?? .zero : .zero)
                    .zIndex(drag?.index == index ? 1 : 0)
            }
        }
    }

    // MARK: Rings

    private func ringName(_ ring: Int) -> String {
        let names = viewModel.engine.turns.count <= 2 ? ["İç", "Dış"] : ["İç", "Orta", "Dış"]
        return names.indices.contains(ring) ? names[ring] : ""
    }

    private func ringState(_ ring: Int) -> String {
        let turns = viewModel.engine.turns
        guard turns.indices.contains(ring) else { return "" }
        // No degrees: the arms repeat every 60°, so "45° one way" looks like "15° the other".
        return turns[ring] == 0 ? "yerinde" : "kaymış"
    }

    private var ringButtons: some View {
        row {
            ForEach(viewModel.engine.turns.indices, id: \.self) { ring in
                Button {
                    viewModel.turnRing(ring)
                    // A linked ring moves too, so all of them are told.
                    let states = viewModel.engine.turns.indices.map { "\(ringName($0)) halka \(ringState($0))" }
                    AccessibilityNotification.Announcement(states.joined(separator: ", ")).post()
                } label: {
                    VStack(spacing: 2) {
                        // The sign above the name, so the name has the button's whole width.
                        Image(systemName: "arrow.counterclockwise")
                        Text("\(ringName(ring)) halka").font(PofudukFont.body)
                        Text(ringState(ring)).font(PofudukFont.caption)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(PofudukColor.accent)
                .accessibilityLabel("\(ringName(ring)) halkayı çevir")
                .accessibilityValue(ringState(ring))
                .accessibilityIdentifier("snow-ring-\(ring)")
            }
        }
    }

    // MARK: Places of the broken arm

    private var placeButtons: some View {
        let engine = viewModel.engine
        let names = SnowArm.placeNames(engine.draft.count).map { name in
            name.prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + name.dropFirst()
        }
        return VStack(spacing: 8) {
            row {
                ForEach(engine.draft.indices, id: \.self) { place in
                    let chosen = engine.draft[place]?.name ?? "?"
                    Button {
                        viewModel.cycle(place)
                        AccessibilityNotification.Announcement(viewModel.engine.draft[place]?.name ?? "").post()
                    } label: {
                        VStack(spacing: 2) {
                            Text(names[place]).font(PofudukFont.caption)
                            Text(chosen).font(PofudukFont.body)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(PofudukColor.accent)
                    .accessibilityLabel("\(names[place]): \(engine.draft[place]?.name ?? "seçilmedi"). Değiştir")
                    .accessibilityIdentifier("snow-place-\(place)")
                }
            }
            WeatherAdventureButton(title: "Kontrol et") { viewModel.check() }
                .disabled(!engine.isDraftFilled || engine.checked)
                .accessibilityIdentifier("snow-check")
        }
    }

    // MARK: Looking at the finished crystal

    private func turnButton(_ symbol: String, _ label: String, id: String, yaw: Double, pitch: Double) -> some View {
        Button { viewModel.turnCrystal(yaw: yaw, pitch: pitch) } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.bordered)
        .tint(PofudukColor.accent)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}
