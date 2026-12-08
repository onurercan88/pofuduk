import SwiftUI
import PofudukCore

/// Pofuduk's invitation, in the place and look of the speech bubble, with the two answers inside it.
struct WeatherAdventureInvitationBubble: View {
    let track: SubtitleTrack
    var size: SubtitleSize = .standard
    let onAccept: () -> Void
    let onDecline: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WeatherAdventureSpokenText(sentences: WeatherAdventureTexts.invitation, track: track)
                .font(SubtitleBubble.font(for: size))
                .foregroundStyle(PofudukColor.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                WeatherAdventureButton(title: WeatherAdventureTexts.acceptButton, action: onAccept)
                WeatherAdventureButton(title: WeatherAdventureTexts.declineButton, prominent: false, action: onDecline)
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
