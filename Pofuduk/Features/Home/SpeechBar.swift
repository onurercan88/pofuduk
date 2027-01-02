import SwiftUI
import PofudukCore

/// At the bottom of the screens over the home screen, for as long as the home voice is telling something: the sentence being
/// spoken, "Duraklat" and "Durdur". The buttons have a row of their own at every text size: beside them there was room for only
/// half of a usual sentence.
struct SpeechBar: View {
    /// For the buttons that start him ("Pofuduk anlatsın").
    static let hint = "Altyazı ve Durdur düğmesi ekranın altında görünür. Ses kapalıysa metin ana ekranda açılır."

    let viewModel: HomeViewModel
    @Environment(\.dynamicTypeSize) private var typeSize

    private var track: SubtitleTrack { viewModel.track }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let sentence = track.shownSentence {
                Text(SubtitleBubble.highlighted(sentence, in: track))
                    .font(.system(.subheadline, design: .rounded).weight(.medium))
                    .foregroundStyle(PofudukColor.ink)
                    // The screen above needs its room: a very long sentence is written smaller, then cut.
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 3)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                CharacterView(appearance: viewModel.appearance, size: 44, effectsBleed: false, showsEffects: false)
                    .accessibilityHidden(true)   // the sentence and the buttons say it all
                Spacer(minLength: 0)
                // Before the first sound and between two parts there is nothing to pause.
                RoundIconButton(systemImage: track.status == .paused ? "play.fill" : "pause.fill",
                                label: track.status == .paused ? "Devam et" : "Duraklat",
                                isEnabled: track.isActive, compact: true) { viewModel.togglePause() }
                stopButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(PofudukColor.surfaceStrong, ignoresSafeAreaEdges: .bottom)
        // A line where the page ends, as over the ask bar.
        .overlay(alignment: .top) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("speechBar")
    }

    private var stopButton: some View {
        Button { viewModel.stop() } label: {
            Label("Durdur", systemImage: "stop.fill")
                .font(PofudukFont.headline)
                .foregroundStyle(PofudukColor.inkInverse)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .background(PofudukColor.accent, in: Capsule())
        }
        .buttonStyle(SquishButtonStyle())
    }
}

/// The bar under a screen, not over it, so that it hides nothing.
private struct SpeechBarModifier: ViewModifier {
    let viewModel: HomeViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            content
            if viewModel.isTelling {
                SpeechBar(viewModel: viewModel)
                    .layoutPriority(1)   // the screen above is the one that gives way
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: viewModel.isTelling)
    }
}

extension View {
    /// For the whole content of a sheet over the home screen. Not for the screens with a voice of their own, or where he is silent.
    func speechBar(_ viewModel: HomeViewModel) -> some View {
        modifier(SpeechBarModifier(viewModel: viewModel))
    }
}
