import SwiftUI
import PofudukCore

/// The seconds left, large, with a bar and a warning in words and an icon as they run out.
struct QuizCountdownView: View {
    let viewModel: QuizViewModel
    @ScaledMetric(relativeTo: .largeTitle) private var digitSize: CGFloat = 52
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The warnings grow, the card does not: the options must not move while the player aims at one. The hidden
        // texts hold the room of the largest digits and the longest, largest warning.
        VStack(spacing: 6) {
            ZStack {
                Text("00").font(.system(size: digitSize * 1.2, weight: .heavy, design: .rounded)).hidden()
                Text("\(viewModel.secondsLeft)")
                    .font(.system(size: viewModel.urgency == .critical ? digitSize * 1.2 : digitSize,
                                  weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .contentTransition(.numericText(countsDown: true))
            }
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(PofudukColor.ink.opacity(0.15))
                    Capsule().fill(color)
                        .frame(width: space.size.width * viewModel.fractionLeft)
                        .animation(reduceMotion ? nil : .linear(duration: 0.2), value: viewModel.fractionLeft)
                }
            }
            .frame(height: 12)
            ZStack {
                Label("Sürenin yarısı geçti", systemImage: "hourglass").font(PofudukFont.headline).hidden()
                Label(warning.text, systemImage: warning.icon)
                    .font(viewModel.urgency >= .attention ? PofudukFont.headline : PofudukFont.caption)
                    .foregroundStyle(viewModel.urgency >= .halfway ? color : PofudukColor.inkSecondary)
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kalan süre \(viewModel.secondsLeft) saniye")
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("quiz-countdown")
    }

    private var color: Color {
        switch viewModel.urgency {
        case .calm: return PofudukColor.accent
        case .halfway, .attention: return QuizColor.warning
        case .critical: return QuizColor.danger
        }
    }

    private var warning: (text: String, icon: String) {
        if viewModel.isCountdownWaiting { return ("Okuma bitince başlar", "speaker.wave.2.fill") }
        switch viewModel.urgency {
        case .calm: return ("saniye", "timer")
        case .halfway: return ("Sürenin yarısı geçti", "hourglass")
        case .attention: return ("Son 10 saniye!", "exclamationmark.circle.fill")
        case .critical: return ("Son 5 saniye!", "exclamationmark.triangle.fill")
        }
    }
}
