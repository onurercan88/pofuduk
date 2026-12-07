import SwiftUI
import PofudukCore

/// Pofuduk in the quiz: restless in the last ten seconds, more so in the last five.
struct QuizMascotView: View {
    let appearance: CharacterAppearance
    var urgency: QuizTimerUrgency = .calm
    var size: CGFloat = 110
    let accessibilityText: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var alert: String? {
        switch urgency {
        case .critical: return "‼️"
        case .attention: return "❗️"
        case .calm, .halfway: return nil
        }
    }

    /// Tilt angles Pofuduk swings through; one value = still.
    private var swings: [Double] {
        guard !reduceMotion else { return [0] }
        switch urgency {
        case .critical: return [-11, 11]
        case .attention: return [-4, 4]
        case .calm, .halfway: return [0]
        }
    }

    var body: some View {
        CharacterView(appearance: appearance, size: size, effectsBleed: false, showsEffects: false)
            .phaseAnimator(swings) { figure, angle in
                figure
                    .rotationEffect(.degrees(angle), anchor: .bottom)
                    .scaleEffect(urgency == .critical && angle > 0 ? 1.08 : 1)
            } animation: { _ in
                .easeInOut(duration: urgency == .critical ? 0.14 : 0.4)
            }
            // A new set of angles starts its own animation.
            .id(swings)
            .overlay(alignment: .topTrailing) {
                if let alert {
                    Text(alert).font(.system(size: size * 0.24))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityAddTraits(.isImage)
    }
}

/// Falling confetti for a won game and a right final answer. With Reduce Motion there is none: standing still,
/// the pieces would stay on top of the text.
struct QuizConfettiView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let colors: [Color] = [.yellow, .pink, .mint, .orange, .cyan, .purple]

    var body: some View {
        if !reduceMotion { confetti }
    }

    private var confetti: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                for i in 0..<70 {
                    let seed = Double(i)
                    let speed = 40 + (seed * 37).truncatingRemainder(dividingBy: 70)
                    let x = (seed * 61).truncatingRemainder(dividingBy: max(1, size.width))
                        + sin(time * 1.5 + seed) * 12
                    let y = (seed * 97 + time * speed).truncatingRemainder(dividingBy: max(1, size.height))
                    var piece = canvas
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .radians(time * 2 + seed))
                    piece.fill(Path(CGRect(x: -4, y: -2.5, width: 8, height: 5)),
                               with: .color(colors[i % colors.count].opacity(0.9)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
