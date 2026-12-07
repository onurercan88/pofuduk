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

/// One option: its letter and text, and after the answer whether it was right.
struct QuizOptionRow: View {
    enum Mark { case plain, correct, wrong }

    let letter: String
    let text: String
    var mark: Mark = .plain

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(letter)
                .font(PofudukFont.headline)
                .foregroundStyle(PofudukColor.inkInverse)
                .padding(8)
                .frame(minWidth: 34, minHeight: 34)
                .background(PofudukColor.ink, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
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
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(mark == .plain ? PofudukColor.surfaceStroke : color, lineWidth: mark == .plain ? 1 : 3))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var color: Color { mark == .correct ? QuizColor.success : QuizColor.danger }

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

    var body: some View {
        SoftCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("Neden?", systemImage: "lightbulb.fill")
                    .font(PofudukFont.headline)
                    .foregroundStyle(PofudukColor.ink)
                Text(question.explanation)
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

/// What Pofuduk says: the sentence being spoken (captions, with the current word marked), or a fixed message.
struct QuizBubble: View {
    let track: SubtitleTrack
    var message: String?

    var body: some View {
        if let text = shown {
            SoftCard(padding: 12) {
                Text(text)
                    .font(PofudukFont.body)
                    .foregroundStyle(PofudukColor.ink)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var shown: AttributedString? {
        guard track.isActive, let sentence = track.currentSentence else {
            return message.map { AttributedString($0) }
        }
        var text = AttributedString(sentence)
        // Word ranges are UTF-16 offsets, as the synthesizer reports them (same marking as the home screen).
        guard track.status == .speaking, let range = track.wordRange,
              range.location + range.length <= sentence.utf16.count else { return text }
        let lower = String.Index(utf16Offset: range.location, in: sentence)
        let upper = String.Index(utf16Offset: range.location + range.length, in: sentence)
        guard let a = AttributedString.Index(lower, within: text),
              let b = AttributedString.Index(upper, within: text), a < b else { return text }
        text[a..<b].backgroundColor = PofudukColor.highlight.opacity(0.55)
        return text
    }
}
