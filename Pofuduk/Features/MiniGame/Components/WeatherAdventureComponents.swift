import SwiftUI
import PofudukCore

/// All sentences at once with the spoken word marked, so nothing moves or changes size while Pofuduk reads.
struct WeatherAdventureSpokenText: View {
    let sentences: [String]
    let track: SubtitleTrack

    var body: some View {
        Text(attributed)
    }

    private var attributed: AttributedString {
        let text = sentences.joined(separator: " ")
        var attributed = AttributedString(text)
        // The shown text may be the start of what is being said (a result card leaves the news to its list).
        guard track.sentences.starts(with: sentences), track.status == .speaking, let index = track.currentIndex,
              index < sentences.count,
              let word = track.wordRange else { return attributed }
        let start = sentences.prefix(index).reduce(0) { $0 + $1.utf16.count + 1 } + word.location
        guard start >= 0, word.length > 0, start + word.length <= text.utf16.count else { return attributed }
        let lower = String.Index(utf16Offset: start, in: text)
        let upper = String.Index(utf16Offset: start + word.length, in: text)
        guard let from = AttributedString.Index(lower, within: attributed),
              let to = AttributedString.Index(upper, within: attributed), from < to else { return attributed }
        attributed[from..<to].backgroundColor = PofudukColor.highlight.opacity(0.55)
        return attributed
    }
}

/// Above the field: time, lives, points, shield and the pause button.
struct WeatherAdventureHUD: View {
    let viewModel: WeatherAdventureViewModel

    var body: some View {
        HStack(spacing: 6) {
            chip(label: "Kalan süre: \(viewModel.secondsLeft) saniye", identifier: "game-time") {
                Image(systemName: "timer")
                Text("\(viewModel.secondsLeft)").monospacedDigit().frame(minWidth: 22, alignment: .leading)
            }
            chip(label: "Can: \(viewModel.lives)", identifier: "game-lives") {
                ForEach(0..<viewModel.maxLives, id: \.self) { index in
                    Image(systemName: index < viewModel.lives ? "heart.fill" : "heart")
                        .foregroundStyle(Color(red: 0.82, green: 0.16, blue: 0.34))
                }
            }
            chip(label: "Puan: \(viewModel.score)", identifier: "game-score") {
                Image(systemName: "star.fill").foregroundStyle(Color(red: 0.8, green: 0.52, blue: 0))
                Text("\(viewModel.score)").monospacedDigit().frame(minWidth: 28, alignment: .leading)
            }
            chip(label: viewModel.hasShield ? "Kalkan: var" : "Kalkan: yok", identifier: "game-shield") {
                Image(systemName: viewModel.hasShield ? "umbrella.fill" : "umbrella")
                    .foregroundStyle(viewModel.hasShield ? PofudukColor.accent : PofudukColor.inkSecondary)
            }
            Spacer(minLength: 0)
            RoundIconButton(systemImage: "pause.fill", label: "Duraklat",
                            isEnabled: viewModel.stage == .countdown || viewModel.stage == .playing,
                            compact: true) { viewModel.pause() }
                // The button's own tint cannot be seen on the dark night screen: the same light disc as the figures.
                .background(PofudukColor.surfaceStrong, in: Circle())
        }
        .font(PofudukFont.headline)
        .foregroundStyle(PofudukColor.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        // The bar has to fit on one line above the field; the cards below grow with the text size.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func chip<Content: View>(label: String, identifier: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 3) { content() }
            .padding(.horizontal, 8)
            .frame(minHeight: 36)
            .background(PofudukColor.surfaceStrong, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
    }
}

/// A wide arrow button that acts as soon as the finger touches it.
struct WeatherAdventureLaneButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void
    @GestureState private var isDown = false
    /// This touch has already moved Pofuduk.
    @State private var hasActed = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 26, weight: .heavy))
            .foregroundStyle(PofudukColor.inkInverse)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(PofudukColor.accent.gradient, in: Capsule())
            .scaleEffect(isDown ? 0.95 : 1)
            .contentShape(Capsule())
            // Acting in the gesture itself, so a tap shorter than one frame is not lost.
            .gesture(DragGesture(minimumDistance: 0)
                .updating($isDown) { _, down, _ in down = true }
                .onChanged { _ in
                    guard !hasActed else { return }
                    hasActed = true
                    action()
                }
                .onEnded { _ in hasActed = false })
            // A cancelled touch has no end; this clears it too.
            .onChange(of: isDown) { _, down in
                if !down { hasActed = false }
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}

/// The card the start, pause and result screens sit on.
private struct GameCardIsModalKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// VoiceOver stays on the card while one covers the game (the Sky World's games).
    var gameCardIsModal: Bool {
        get { self[GameCardIsModalKey.self] }
        set { self[GameCardIsModalKey.self] = newValue }
    }
}

struct WeatherAdventureCard<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.gameCardIsModal) private var isModal

    var body: some View {
        // Scrolls only when it has to (small phone, large text).
        ViewThatFits(in: .vertical) {
            card
            ScrollView { card }
        }
    }

    @ViewBuilder private var card: some View {
        if isModal {
            face.accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        } else {
            face
        }
    }

    private var face: some View {
        VStack(spacing: 12) { content }
            .multilineTextAlignment(.center)
            .foregroundStyle(PofudukColor.ink)
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .background(.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))   // nothing shows through
            .padding(12)
    }
}

struct WeatherAdventureButton: View {
    let title: String
    var prominent = true
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        if prominent {
            button.buttonStyle(.borderedProminent).tint(PofudukColor.accent)
        } else {
            button.buttonStyle(.bordered).tint(PofudukColor.accent)
        }
    }

    private var button: some View {
        Button(action: action) {
            Text(title)
                .font(PofudukFont.headline)
                // Set here: the card colours its text ink, which would be unreadable on the filled button. A button
                // that is off turns pale, where that would vanish.
                .foregroundStyle(prominent ? (isEnabled ? PofudukColor.inkInverse : PofudukColor.inkSecondary) : PofudukColor.accent)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 32)
        }
    }
}
