import SwiftUI
import PofudukCore

/// Shown while the world is made: over the home screen first, then over the new world until it has drawn. Making the
/// 3D scene holds the main thread, so the picture is still; only the system's spinner keeps turning.
struct SkyWorldLoadingView: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(SkyWorldPalette.skyTop), Color(SkyWorldPalette.skyHorizon)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 20) {
                // The face he has just laughed with on the home screen.
                CharacterFigure(appearance: CharacterAppearance(mood: .celebrating, theme: .cloudy),
                                time: CharacterFigure.stillTime)
                    .sized(230)
                HStack(spacing: 10) {
                    ProgressView()
                    Text(SkyWorldTexts.loading)
                        .font(PofudukFont.headline)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(PofudukColor.ink)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .background(.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(24)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SkyWorldTexts.loading)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("sky-loading")
    }
}
