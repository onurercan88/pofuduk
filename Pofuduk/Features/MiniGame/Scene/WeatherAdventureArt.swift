import SpriteKit
import SwiftUI
import PofudukCore

/// Every picture of the mini game, drawn with SwiftUI once and kept as textures while the scene lives. Pofuduk is
/// the app's own character (`CharacterFigure`), plain, so no accessory of today's weather gets into the game.
@MainActor
struct WeatherAdventureArt {
    let sky: SKTexture
    let cloudDecor: SKTexture
    let star: SKTexture
    let sun: SKTexture
    let hail: SKTexture
    let ice: SKTexture
    let stormCloud: SKTexture
    let bolt: SKTexture
    let warning: SKTexture
    let umbrellaPickup: SKTexture
    let umbrella: SKTexture
    let shield: SKTexture
    let spark: SKTexture
    let streak: SKTexture
    let arrow: SKTexture
    private let idle: SKTexture
    private let blink: SKTexture
    private let happy: SKTexture
    private let surprised: SKTexture
    private let sad: SKTexture
    private let celebrating: SKTexture
    private let talking: [SKTexture]

    /// Width of Pofuduk's picture in lane widths (the cloud itself fills about three quarters of it).
    static let pofudukSize = 1.2
    /// How far hail's falling lines reach above the lumps, as a share of their height.
    static let hailTail: CGFloat = 0.5

    init() {
        sky = Self.texture(8, 256, scale: 1) {
            LinearGradient(colors: [Color(red: 0.66, green: 0.82, blue: 1.0), Color(red: 0.85, green: 0.89, blue: 1.0),
                                    Color(red: 0.99, green: 0.89, blue: 0.93)], startPoint: .top, endPoint: .bottom)
        }
        cloudDecor = Self.texture(130, 74) {
            ZStack {
                Circle().frame(width: 48).offset(x: -26, y: 8)
                Circle().frame(width: 62).offset(x: 4, y: -2)
                Circle().frame(width: 40).offset(x: 36, y: 12)
                Capsule().frame(width: 112, height: 32).offset(y: 18)
            }
            .foregroundStyle(.white)
        }
        star = Self.texture(80, 80) {
            ZStack {
                Circle().fill(RadialGradient(colors: [.yellow.opacity(0.6), .clear], center: .center,
                                             startRadius: 6, endRadius: 40))
                Image(systemName: "star.fill").resizable().scaledToFit().padding(7)
                    .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.9, blue: 0.35),
                                                             Color(red: 1, green: 0.68, blue: 0.08)],
                                                    startPoint: .top, endPoint: .bottom))
                Image(systemName: "star").resizable().scaledToFit().padding(7)
                    .foregroundStyle(Color(red: 0.78, green: 0.45, blue: 0.0))
            }
        }
        sun = Self.texture(80, 80) {
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    Capsule().fill(Color(red: 1, green: 0.55, blue: 0.1))
                        .frame(width: 8, height: 17)
                        .offset(y: -31)
                        .rotationEffect(.degrees(Double(i) * 45))
                }
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 1, green: 0.94, blue: 0.55), Color(red: 1, green: 0.64, blue: 0.12)],
                                         center: .center, startRadius: 2, endRadius: 24))
                    .overlay(Circle().stroke(Color(red: 0.86, green: 0.42, blue: 0.0), lineWidth: 2))
                    .frame(width: 44, height: 44)
            }
        }
        // Dark, hard lumps with the lines of their fall above them (pale round ones read as soap bubbles). The
        // lumps fill the square at the bottom, which is what can hit; the lines stick out above it (`hailTail`).
        hail = Self.texture(80, 80 * (1 + Self.hailTail)) {
            VStack(spacing: 0) {
                ZStack(alignment: .bottom) {
                    Self.fallLine(26).offset(x: -22, y: 6)
                    Self.fallLine(38).offset(x: 1, y: -2)
                    Self.fallLine(24).offset(x: 24, y: 14)
                }
                .frame(width: 80, height: 80 * Self.hailTail)
                ZStack {
                    Self.pellet(48).offset(x: -11, y: 12)
                    Self.pellet(36).offset(x: 19, y: -2)
                    Self.pellet(28).offset(x: -5, y: -23)
                }
                .frame(width: 80, height: 80)
            }
        }
        // Sharp splinters, dark and outlined like the hail (a smooth pale lump read as a gem to collect, and a
        // many-pointed one would read as a star).
        ice = Self.texture(80, 80) {
            ZStack {
                IceShape()
                    .fill(LinearGradient(colors: [Color(red: 0.7, green: 0.9, blue: 1), Color(red: 0.16, green: 0.38, blue: 0.68)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                IceShape().stroke(Color(red: 0.09, green: 0.15, blue: 0.4), style: StrokeStyle(lineWidth: 4, lineJoin: .miter))
                Path { p in   // the long splinter's ridge, in the 70×70 inside the padding
                    p.move(to: CGPoint(x: 12, y: 10)); p.addLine(to: CGPoint(x: 32, y: 30)); p.addLine(to: CGPoint(x: 58, y: 60))
                }
                .stroke(.white, lineWidth: 2.5)
            }
            .padding(5)   // room for the outline's sharp corners
        }
        stormCloud = Self.texture(120, 82) {
            ZStack {
                CloudBody()
                    .fill(LinearGradient(colors: [Color(red: 0.46, green: 0.48, blue: 0.66), Color(red: 0.23, green: 0.25, blue: 0.42)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(CloudBody().stroke(Color(red: 0.16, green: 0.18, blue: 0.32), lineWidth: 2))
                Image(systemName: "bolt.fill").font(.system(size: 26, weight: .black))
                    .foregroundStyle(Color(red: 1, green: 0.86, blue: 0.3))
                    .offset(y: 14)
            }
        }
        bolt = Self.texture(60, 360, scale: 2) {
            ZStack {
                BoltShape().fill(LinearGradient(colors: [.white, Color(red: 1, green: 0.86, blue: 0.2)],
                                                startPoint: .top, endPoint: .bottom))
                BoltShape().stroke(Color(red: 0.9, green: 0.55, blue: 0.0), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            }
            .padding(3)
        }
        warning = Self.texture(60, 56) {
            ZStack {
                Image(systemName: "triangle.fill").resizable().scaledToFit()
                    .foregroundStyle(Color(red: 1, green: 0.82, blue: 0.15))
                Image(systemName: "triangle").resizable().scaledToFit()
                    .foregroundStyle(Color(red: 0.45, green: 0.25, blue: 0.0))
                Image(systemName: "bolt.fill").font(.system(size: 22, weight: .black))
                    .foregroundStyle(Color(red: 0.3, green: 0.16, blue: 0.0))
                    .offset(y: 7)
            }
        }
        umbrellaPickup = Self.texture(100, 100) {
            ZStack {
                Circle().fill(.white.opacity(0.85))
                Circle().stroke(Color(red: 0.36, green: 0.32, blue: 0.82), lineWidth: 5).padding(2.5)
                UmbrellaView(time: 1).scaleEffect(0.72)
            }
        }
        umbrella = Self.texture(120, 120) { UmbrellaView(time: 1) }
        shield = Self.texture(120, 120) {
            ZStack {
                Circle().fill(Color(red: 0.55, green: 0.75, blue: 1).opacity(0.22))
                Circle().stroke(.white.opacity(0.95), lineWidth: 4).padding(2)
                Circle().stroke(Color(red: 0.36, green: 0.32, blue: 0.82).opacity(0.7), lineWidth: 2).padding(6)
            }
        }
        spark = Self.texture(24, 24) {
            Image(systemName: "sparkle").resizable().scaledToFit().foregroundStyle(.white)
        }
        streak = Self.texture(90, 10) {
            Capsule().fill(LinearGradient(colors: [.white.opacity(0), .white], startPoint: .leading, endPoint: .trailing))
        }
        arrow = Self.texture(60, 44) {
            Image(systemName: "arrow.right").resizable().scaledToFit().fontWeight(.heavy).padding(4)
                .foregroundStyle(Color(red: 0.36, green: 0.32, blue: 0.82))
        }
        idle = Self.pofuduk(.idle, time: 1)
        blink = Self.pofuduk(.idle, time: 4.2)
        happy = Self.pofuduk(.happy, time: 1)
        surprised = Self.pofuduk(.surprised, time: 1)
        sad = Self.pofuduk(.sad, time: 1)
        celebrating = Self.pofuduk(.celebrating, time: 1)
        talking = [Self.pofuduk(.speaking, time: 1), Self.pofuduk(.speaking, time: 1.14)]
    }

    /// Pofuduk's picture for what he is doing; `time` drives blinking and the mouth.
    func pofuduk(_ state: WeatherAdventureCharacterState, speaking: Bool, time: TimeInterval) -> SKTexture {
        if speaking { return talking[Int(time * 7) % 2] }
        switch state.mood {
        case .happy: return happy
        case .surprised: return surprised
        case .sad: return sad
        case .celebrating: return celebrating
        default: return time.truncatingRemainder(dividingBy: 4.2) < 0.14 ? blink : idle
        }
    }

    func texture(for kind: WeatherAdventureKind) -> SKTexture {
        switch kind {
        case .lightning: return bolt
        case .hail: return hail
        case .stormCloud: return stormCloud
        case .ice: return ice
        case .star: return star
        case .sun: return sun
        case .umbrella: return umbrellaPickup
        }
    }

    private static func pofuduk(_ mood: CharacterMood, time: TimeInterval) -> SKTexture {
        texture(260, 260, scale: 2) {
            CharacterFigure(appearance: CharacterAppearance(mood: mood, theme: .cloudy), time: time, showsShadow: false)
                .frame(width: 200, height: 200)
        }
    }

    private static func pellet(_ diameter: CGFloat) -> some View {
        Circle()
            .fill(LinearGradient(colors: [Color(red: 0.72, green: 0.84, blue: 1), Color(red: 0.22, green: 0.35, blue: 0.68)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Circle().stroke(Color(red: 0.09, green: 0.15, blue: 0.4), lineWidth: 4))
            .overlay(Circle().fill(.white).frame(width: diameter * 0.18, height: diameter * 0.18)
                .offset(x: -diameter * 0.18, y: -diameter * 0.18))
            .frame(width: diameter, height: diameter)
    }

    private static func fallLine(_ height: CGFloat) -> some View {
        let ink = Color(red: 0.16, green: 0.25, blue: 0.56)
        return Capsule()
            .fill(LinearGradient(colors: [ink.opacity(0), ink.opacity(0.85)], startPoint: .top, endPoint: .bottom))
            .frame(width: 6, height: height)
    }

    private static func texture<Content: View>(_ width: CGFloat, _ height: CGFloat, scale: CGFloat = 3,
                                               @ViewBuilder content: () -> Content) -> SKTexture {
        let renderer = ImageRenderer(content: content().frame(width: width, height: height))
        renderer.scale = scale
        guard let image = renderer.uiImage else { return SKTexture() }
        return SKTexture(image: image)
    }
}

/// A long splinter of ice with two small ones broken off it, drawn in 80×80.
private struct IceShape: Shape {
    func path(in rect: CGRect) -> Path {
        let splinters: [[(CGFloat, CGFloat)]] = [
            [(6, 0), (52, 20), (66, 44), (80, 80), (34, 62), (16, 36)],
            [(52, 0), (80, 4), (68, 32)],
            [(0, 50), (26, 64), (4, 80)]
        ]
        var path = Path()
        for points in splinters {
            for (index, point) in points.enumerated() {
                let next = CGPoint(x: rect.minX + point.0 / 80 * rect.width, y: rect.minY + point.1 / 80 * rect.height)
                if index == 0 { path.move(to: next) } else { path.addLine(to: next) }
            }
            path.closeSubpath()
        }
        return path
    }
}

/// A forked lightning bolt filling its rectangle.
private struct BoltShape: Shape {
    func path(in rect: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [(0.5, 0), (0.95, 0), (0.62, 0.3), (0.9, 0.3), (0.52, 0.63), (0.76, 0.63),
                                            (0.24, 1), (0.4, 0.7), (0.14, 0.7), (0.36, 0.38), (0.1, 0.38)]
        var path = Path()
        for (index, point) in points.enumerated() {
            let next = CGPoint(x: rect.minX + point.0 * rect.width, y: rect.minY + point.1 * rect.height)
            if index == 0 { path.move(to: next) } else { path.addLine(to: next) }
        }
        path.closeSubpath()
        return path
    }
}
