import SwiftUI
import PofudukCore

/// Colours of right, wrong and "hurry up", readable on the light and the dark cards.
/// Always paired with an icon and words: colour alone never carries the meaning.
enum QuizColor {
    static let success = Color(light: .init(red: 0.05, green: 0.42, blue: 0.19), dark: .init(red: 0.48, green: 0.88, blue: 0.58))
    static let warning = Color(light: .init(red: 0.60, green: 0.32, blue: 0.0), dark: .init(red: 1.0, green: 0.72, blue: 0.30))
    static let danger = Color(light: .init(red: 0.70, green: 0.07, blue: 0.09), dark: .init(red: 1.0, green: 0.55, blue: 0.52))
}

/// The main action of a screen. Text in `inkInverse`: white on the accent in light mode, dark on it in dark mode.
struct QuizPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PofudukFont.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(PofudukColor.inkInverse)
            .padding(.vertical, 14)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(PofudukColor.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct QuizSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PofudukFont.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(PofudukColor.ink)
            .padding(.vertical, 12)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(PofudukColor.accent, lineWidth: 1.5))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

/// `text` with the word Pofuduk is saying marked (the home screen's marking). `word` is a UTF-16 range, as the
/// synthesizer reports it.
func quizMarked(_ text: String, _ word: TextRange?) -> AttributedString {
    var marked = AttributedString(text)
    guard let word, word.location + word.length <= text.utf16.count else { return marked }
    let lower = String.Index(utf16Offset: word.location, in: text)
    let upper = String.Index(utf16Offset: word.location + word.length, in: text)
    guard let a = AttributedString.Index(lower, within: marked),
          let b = AttributedString.Index(upper, within: marked), a < b else { return marked }
    marked[a..<b].backgroundColor = PofudukColor.highlight.opacity(0.55)
    return marked
}

/// One option: its letter and text, and after the answer whether it was right.
struct QuizOptionRow: View {
    enum Mark { case plain, correct, wrong }

    let letter: String
    let text: String
    var mark: Mark = .plain
    /// Pofuduk is reading this option: an outline, and the word being said.
    var isBeingRead = false
    var spokenWord: TextRange?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(letter)
                .font(PofudukFont.headline)
                .foregroundStyle(PofudukColor.inkInverse)
                .padding(8)
                .frame(minWidth: 34, minHeight: 34)
                .background(PofudukColor.ink, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(quizMarked(text, spokenWord))
                    .font(PofudukFont.body.weight(.semibold))
                    .foregroundStyle(PofudukColor.ink)
                if mark != .plain {
                    Label(mark == .correct ? "Doğru cevap" : "Senin cevabın (yanlış)",
                          systemImage: mark == .correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(PofudukFont.caption)
                        .foregroundStyle(color)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        // Drawn inside the row: reading must not move anything under the player's finger.
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(outline, lineWidth: mark != .plain ? 3 : isBeingRead ? 2.5 : 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var color: Color { mark == .correct ? QuizColor.success : QuizColor.danger }

    private var outline: Color {
        mark != .plain ? color : isBeingRead ? PofudukColor.accent : PofudukColor.surfaceStroke
    }

    private var spoken: String {
        let answer = "\(letter) şıkkı: \(text)"
        switch mark {
        case .plain: return answer
        case .correct: return "\(answer). Doğru cevap"
        case .wrong: return "\(answer). Senin cevabın, yanlış"
        }
    }
}

/// The short scientific explanation and where it comes from.
struct QuizExplanationCard: View {
    let question: QuizQuestion
    var spokenWord: TextRange?

    var body: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("Neden?", systemImage: "lightbulb.fill")
                    .font(PofudukFont.headline)
                    .foregroundStyle(PofudukColor.ink)
                Text(quizMarked(question.explanation, spokenWord))
                    .font(PofudukFont.body)
                    .foregroundStyle(PofudukColor.ink)
                if let link = question.sourceLink {
                    Link(destination: link) {
                        Label("Kaynak: \(question.sourceName)", systemImage: "safari")
                            .font(PofudukFont.body.weight(.semibold))
                            .foregroundStyle(PofudukColor.accent)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
    }
}

/// Words of Pofuduk's that are nowhere else on the screen (the joker, the champion).
struct QuizMessageCard: View {
    let text: String
    var spokenWord: TextRange?

    var body: some View {
        SoftCard(padding: 12) {
            Text(quizMarked(text, spokenWord))
                .font(PofudukFont.body)
                .foregroundStyle(PofudukColor.ink)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }
}
