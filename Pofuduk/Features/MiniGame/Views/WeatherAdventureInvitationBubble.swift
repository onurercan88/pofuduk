import SwiftUI
import PofudukCore

/// Pofuduk's invitation, in the place and look of the speech bubble, with the two answers inside it.
struct WeatherAdventureInvitationBubble: View {
    let track: SubtitleTrack
    var size: SubtitleSize = .standard
    let onAccept: () -> Void
    let onDecline: () -> Void
    /// What he says and what the buttons say; by default the arcade game's own invitation. The home screen gives the
    /// Sky World's invitation and keeps the arcade game as a quick third choice.
    var sentences: [String] = WeatherAdventureTexts.invitation
    var acceptTitle = WeatherAdventureTexts.acceptButton
    var declineTitle = WeatherAdventureTexts.declineButton
    var quickGameTitle: String?
    var onQuickGame: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WeatherAdventureSpokenText(sentences: sentences, track: track)
                .font(SubtitleBubble.font(for: size))
                .foregroundStyle(PofudukColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            let layout = typeSize.isAccessibilitySize || quickGameTitle != nil
                ? AnyLayout(VStackLayout(spacing: 10))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                WeatherAdventureButton(title: acceptTitle, action: onAccept)
                WeatherAdventureButton(title: declineTitle, prominent: false, action: onDecline)
                if let quickGameTitle, let onQuickGame {
                    WeatherAdventureButton(title: quickGameTitle, prominent: false, action: onQuickGame)
                }
            }
        }
        .padding(18)
        .background(alignment: .top) {
            BubbleShape()
                .fill(PofudukColor.surfaceStrong)
                .overlay(BubbleShape().stroke(PofudukColor.surfaceStroke, lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 12, y: 6)
        }
    }
}
