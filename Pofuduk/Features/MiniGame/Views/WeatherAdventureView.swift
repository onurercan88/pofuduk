import SpriteKit
import SwiftUI
import PofudukCore

/// The mini game where Pofuduk was: the bar, the field (SpriteKit) with its cards, and the two arrow buttons.
/// The bar and the buttons keep their space in every state, so the field never changes size mid-game.
struct WeatherAdventureView: View {
    let viewModel: WeatherAdventureViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The drag in progress: where it began and how far across Pofuduk has already followed it.
    @State private var followed: (start: CGPoint, across: CGFloat)?

    private var showsArrows: Bool {
        viewModel.stage == .countdown || viewModel.stage == .playing || viewModel.stage == .paused
    }

    var body: some View {
        VStack(spacing: 10) {
            WeatherAdventureHUD(viewModel: viewModel)
            field
            HStack(spacing: 16) {
                WeatherAdventureLaneButton(systemImage: "arrow.left", label: "Sola git") { viewModel.move(-1) }
                WeatherAdventureLaneButton(systemImage: "arrow.right", label: "Sağa git") { viewModel.move(1) }
            }
            .opacity(showsArrows ? 1 : 0)
            .allowsHitTesting(showsArrows)
            .accessibilityHidden(!showsArrows)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        // The game's sky is always light.
        .environment(\.colorScheme, .light)
    }

    private var field: some View {
        ZStack {
            if let scene = viewModel.scene {
                SpriteView(scene: scene, preferredFramesPerSecond: 60,
                           options: [.ignoresSiblingOrder, .shouldCullNonVisibleNodes])
                    .accessibilityHidden(true)
            }
            // Touches stop here, not on anything the scene draws.
            Color.clear
                .contentShape(Rectangle())
                .gesture(follow)
                .accessibilityElement()
                .accessibilityLabel("Oyun alanı. Pofuduk'u parmağınla sürükle veya ok düğmelerini kullan.")
                .accessibilityIdentifier("game-field")
            stageOverlay
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { viewModel.fieldChanged(width: proxy.size.width, height: proxy.size.height) }
                    .onChange(of: proxy.size) { _, size in
                        viewModel.fieldChanged(width: size.width, height: size.height)
                    }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.85), lineWidth: 2))
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8), value: viewModel.stage)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: viewModel.countdownLabel)
    }

    /// Pofuduk goes as the finger goes, from wherever it is put down, so the finger never has to cover him.
    private var follow: some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { drag in
                // Only the part not followed yet; a drag the system cancelled leaves a stale entry behind.
                let before = followed?.start == drag.startLocation ? followed?.across ?? 0 : 0
                followed = (drag.startLocation, drag.translation.width)
                viewModel.drag(by: drag.translation.width - before)
            }
            .onEnded { _ in followed = nil }
    }

    @ViewBuilder
    private var stageOverlay: some View {
        switch viewModel.stage {
        case .gameReady:
            // Pofuduk stays in view below the card.
            WeatherAdventureReadyCard(viewModel: viewModel)
                .padding(.bottom, 70)
                .frame(maxHeight: .infinity, alignment: .top)
        case .countdown:
            if let label = viewModel.countdownLabel {
                Text(label)
                    .font(.system(size: label.count > 2 ? 54 : 96, weight: .heavy, design: .rounded))
                    .foregroundStyle(PofudukColor.accent)
                    .shadow(color: .white, radius: 8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .id(label)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
                    .accessibilityIdentifier("game-countdown")
                    .allowsHitTesting(false)
            }
        case .paused:
            WeatherAdventurePauseCard(viewModel: viewModel)
        case .gameOver, .victory:
            if let result = viewModel.result {
                WeatherAdventureResultCard(viewModel: viewModel, result: result)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        case .playing, .normalHome, .invitation:
            EmptyView()
        }
    }
}
