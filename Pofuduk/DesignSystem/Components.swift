import SwiftUI

/// Soft frosted card used across the app.
struct SoftCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(PofudukColor.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(PofudukColor.surfaceStroke, lineWidth: 1))
    }
}

/// Round icon button with a mandatory accessibility label.
struct RoundIconButton: View {
    let systemImage: String
    let label: String
    var prominent = false
    var isEnabled = true
    /// Smaller, for use inside a card: the plain one is tinted so it shows on the card.
    var compact = false
    let action: () -> Void

    private var diameter: CGFloat { compact ? 44 : (prominent ? 60 : 48) }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: prominent && !compact ? 22 : 18, weight: .semibold))
                .foregroundStyle(prominent ? PofudukColor.inkInverse : PofudukColor.ink)
                .frame(width: diameter, height: diameter)
                .background {
                    if prominent {
                        Circle().fill(PofudukColor.accent.gradient)
                            .shadow(color: PofudukColor.accent.opacity(0.4), radius: compact ? 5 : 10, y: compact ? 2 : 4)
                    } else if compact {
                        Circle().fill(PofudukColor.accent.opacity(0.14))
                    } else {
                        Circle().fill(PofudukColor.surface)
                            .overlay(Circle().strokeBorder(PofudukColor.surfaceStroke, lineWidth: 1))
                    }
                }
        }
        .buttonStyle(SquishButtonStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(label)
    }
}

struct SquishButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Small text badge; carries text so meaning never depends on colour alone.
/// Solid ink pill → high contrast on every weather background (accessibility audit). A rounded rectangle,
/// not a capsule: on several lines (large text) a capsule's round ends leave letters outside the ink.
struct Badge: View {
    let text: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(PofudukFont.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        // On one line the radius is more than half the height, so it still looks like a capsule.
        .background(PofudukColor.ink.opacity(0.88), in: RoundedRectangle(cornerRadius: 14))
        .foregroundStyle(PofudukColor.inkInverse)
    }
}
