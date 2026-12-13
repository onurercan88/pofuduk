import SwiftUI

/// The clouds between the square and a game: a new screen comes out of them as they drift apart. With Reduce Motion
/// they only fade.
struct SkyCloudCurtain: View {
    /// 1 covers the screen, 0 is gone.
    let cover: Double
    let still: Bool

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, height = geometry.size.height
            let apart = still ? 0 : CGFloat(1 - cover)
            ZStack {
                LinearGradient(colors: [PofudukColor.cloudTop, PofudukColor.cloudBottom], startPoint: .top, endPoint: .bottom)
                    .opacity(still ? 1 : cover)
                if !still {
                    ForEach(0..<7, id: \.self) { index in
                        let side: CGFloat = index.isMultiple(of: 2) ? -1 : 1
                        CloudBody()
                            .fill(PofudukColor.cloudTop)
                            .overlay(CloudBody().stroke(PofudukColor.cloudShade.opacity(0.6), lineWidth: 2))
                            .frame(width: width * 0.95, height: width * 0.8)
                            .position(x: width / 2 + side * width * 0.3, y: height * CGFloat(index) / 6)
                            .offset(x: side * apart * width * 1.3)
                    }
                }
            }
            .opacity(min(1, cover * 1.5))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SkyCloudCover: ViewModifier, Animatable {
    var cover: Double
    let still: Bool

    var animatableData: Double {
        get { cover }
        set { cover = newValue }
    }

    func body(content: Content) -> some View {
        content.overlay {
            if cover > 0 { SkyCloudCurtain(cover: cover, still: still) }
        }
    }
}

extension AnyTransition {
    /// The screen that comes in starts covered in cloud; the one that leaves just goes.
    static func skyClouds(still: Bool) -> AnyTransition {
        .asymmetric(insertion: .modifier(active: SkyCloudCover(cover: 1, still: still),
                                         identity: SkyCloudCover(cover: 0, still: still)),
                    removal: .identity)
    }
}
