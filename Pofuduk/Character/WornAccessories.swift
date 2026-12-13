import SwiftUI
import PofudukCore

// The Sky World's items on the flat Pofuduk, drawn in the 200×200 character space. `SkyOutfit.drawn` has already
// left out what his weather look shows.

/// What goes under the body: wings, the cloud trail, the protecting ring and the hand-held umbrella.
struct WornBehind: View {
    let items: [SkyAccessory]
    let time: TimeInterval

    var body: some View {
        ZStack {
            if items.contains(.stormShield) {
                Circle()
                    .stroke(Color(red: 1.0, green: 0.82, blue: 0.36).opacity(0.75), lineWidth: 5)
                    .frame(width: 206, height: 206)
                    .position(x: 100, y: 104)
            }
            if items.contains(.wings) {
                wing.rotationEffect(.degrees(-24 - sin(time * 3) * 8), anchor: .trailing).position(x: 14, y: 100)
                wing.rotationEffect(.degrees(24 + sin(time * 3) * 8), anchor: .leading).position(x: 186, y: 100)
            }
            if items.contains(.cloudTrail) {
                puff(30).position(x: 12, y: 164)
                puff(21).position(x: -10, y: 176)
                puff(13).position(x: -26, y: 184)
            }
            if items.contains(.umbrella) {
                UmbrellaView(time: time).position(x: 156, y: 18)
            }
        }
        .frame(width: 200, height: 200)
    }

    private var wing: some View {
        Ellipse()
            .fill(Color(red: 1.0, green: 0.82, blue: 0.90))
            .overlay(Ellipse().stroke(Color(red: 0.86, green: 0.55, blue: 0.72), lineWidth: 1.5))
            .frame(width: 52, height: 30)
    }

    private func puff(_ side: CGFloat) -> some View {
        Circle()
            .fill(.white)
            .overlay(Circle().stroke(PofudukColor.cloudShade.opacity(0.7), lineWidth: 1.5))
            .frame(width: side, height: side)
    }
}

/// The yellow raincoat over the lower body.
struct WornCoat: View {
    private let coat = Color(red: 1.0, green: 0.84, blue: 0.25)
    private let coatShade = Color(red: 0.86, green: 0.62, blue: 0.10)

    var body: some View {
        ZStack {
            CloudBody()
                .fill(coat)
                .mask(Rectangle().frame(width: 220, height: 28).position(x: 100, y: 170))   // below the open mouth
            Capsule().fill(coatShade).frame(width: 150, height: 3).position(x: 100, y: 157)
            Circle().fill(coatShade).frame(width: 7, height: 7).position(x: 100, y: 164)
            Circle().fill(coatShade).frame(width: 7, height: 7).position(x: 100, y: 173)
        }
        .frame(width: 200, height: 200)
    }
}

/// What goes over the body and face: scarf, glasses and hats.
struct WornInFront: View {
    let items: [SkyAccessory]
    let time: TimeInterval

    private let wool = Color(red: 0.33, green: 0.55, blue: 0.92)

    var body: some View {
        ZStack {
            if items.contains(.scarf) {
                ScarfView(time: time, windy: false).position(x: 100, y: 167)
            }
            if items.contains(.sunglasses) {
                SunglassesView().position(x: 100, y: 117)
            }
            if items.contains(.beanie) {
                beanie
            }
            if items.contains(.rainbowHat) {
                rainbowHat
            }
        }
        .frame(width: 200, height: 200)
    }

    private var beanie: some View {
        ZStack {
            UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34)
                .fill(wool)
                .frame(width: 70, height: 30)
                .position(x: 108, y: 20)
            Capsule().fill(Color(red: 0.24, green: 0.40, blue: 0.74)).frame(width: 78, height: 11).position(x: 108, y: 36)
            Circle().fill(.white).overlay(Circle().stroke(wool.opacity(0.5), lineWidth: 1.5))
                .frame(width: 17, height: 17).position(x: 108, y: 3)
        }
    }

    private var rainbowHat: some View {
        ZStack {
            PartyHatShape()
                .fill(LinearGradient(colors: [.red, .orange, .yellow, .green, .blue, .indigo, .purple],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(PartyHatShape().stroke(.white.opacity(0.8), lineWidth: 1.5))
                .frame(width: 46, height: 52)
                .rotationEffect(.degrees(-10), anchor: .bottom)
                .position(x: 106, y: 10)
            Image(systemName: "star.fill")
                .font(.system(size: 17))
                .foregroundStyle(Color(red: 1.0, green: 0.80, blue: 0.25))
                .position(x: 101, y: -17)
        }
    }
}

struct PartyHatShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.14))
        p.closeSubpath()
        return p
    }
}
