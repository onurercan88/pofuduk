import SwiftUI
import PofudukCore

/// How the seven colours look: the colour itself, what is written on it, and its shape.
enum RainbowPalette {
    static func color(_ color: RainbowColor) -> Color {
        switch color {
        case .red: return Color(red: 0.84, green: 0.14, blue: 0.18)
        case .orange: return Color(red: 0.98, green: 0.56, blue: 0.1)
        case .yellow: return Color(red: 1, green: 0.85, blue: 0.16)
        case .green: return Color(red: 0.3, green: 0.76, blue: 0.36)
        case .blue: return Color(red: 0.1, green: 0.44, blue: 0.84)
        case .indigo: return Color(red: 0.24, green: 0.22, blue: 0.66)
        case .violet: return Color(red: 0.56, green: 0.25, blue: 0.7)
        }
    }

    /// Dark on the light colours, white on the deep ones.
    static func ink(_ color: RainbowColor) -> Color {
        switch color {
        case .orange, .yellow, .green: return Color(red: 0.1, green: 0.12, blue: 0.22)
        case .red, .blue, .indigo, .violet: return .white
        }
    }

    static func symbol(_ color: RainbowColor, filled: Bool = true) -> String {
        let name: String
        switch color {
        case .red: name = "heart"
        case .orange: name = "triangle"
        case .yellow: name = "star"
        case .green: name = "leaf"
        case .blue: name = "drop"
        case .indigo: name = "moon"
        case .violet: name = "diamond"
        }
        return filled ? "\(name).fill" : name
    }
}

/// One colour crystal: its colour, its shape and its name.
struct RainbowCrystal: View {
    let color: RainbowColor

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: RainbowPalette.symbol(color)).font(.system(size: 18, weight: .bold))
            Text(color.name).font(PofudukFont.caption).lineLimit(1).minimumScaleFactor(0.6)
        }
        .foregroundStyle(RainbowPalette.ink(color))
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(RainbowPalette.color(color), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(contrast == .increased ? Color.black : Color.white.opacity(0.9), lineWidth: 2))
    }
}

/// Items in equal columns: seven stand four and three, so their names can be read and a finger finds them.
struct RainbowGrid<Item: View>: View {
    let count: Int
    @ViewBuilder let item: (Int) -> Item

    @Environment(\.dynamicTypeSize) private var typeSize

    private var perRow: Int {
        if typeSize.isAccessibilitySize { return 2 }
        return count <= 5 ? max(count, 1) : (count == 6 ? 3 : 4)
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(stride(from: 0, to: count, by: perRow)), id: \.self) { start in
                HStack(spacing: 6) {
                    ForEach(start..<(start + perRow), id: \.self) { index in
                        if index < count {
                            item(index).frame(maxWidth: .infinity)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                        }
                    }
                }
            }
        }
    }
}

/// The great rainbow in four parts, repaired from left to right.
struct RainbowArch: View {
    let repaired: Int
    /// The colours of the repaired parts are being asked for, so they shine as one white light.
    var veiled = false
    var time: TimeInterval = 0

    var body: some View {
        Canvas { context, size in
            let radius = max(0, min(size.width / 2 * 0.94, size.height * 0.9))
            guard radius > 0 else { return }
            let centre = CGPoint(x: size.width / 2, y: size.height / 2 + radius / 2)
            let band = radius * 0.07
            for quarter in 0..<4 {
                let start = 180 + 45 * Double(quarter)
                // Painted parts reach a hair into each other, or a seam shows between them.
                func arc(_ r: CGFloat, overlap: Double = 0) -> Path {
                    var path = Path()
                    path.addArc(center: centre, radius: r, startAngle: .degrees(start - overlap),
                                endAngle: .degrees(start + 45 + overlap), clockwise: false)
                    return path
                }
                let middle = radius - band * 3.5
                if quarter >= repaired {
                    // Not repaired yet: pale, with a dashed edge.
                    context.stroke(arc(middle), with: .color(.white.opacity(0.45)), lineWidth: band * 7)
                    for edge in [radius, radius - band * 7] {
                        context.stroke(arc(edge), with: .color(Color(red: 0.35, green: 0.45, blue: 0.7)),
                                       style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    }
                } else if veiled {
                    context.stroke(arc(middle, overlap: 0.4), with: .color(.white.opacity(0.95)), lineWidth: band * 7)
                } else {
                    for color in RainbowColor.allCases {
                        context.stroke(arc(radius - band * (CGFloat(color.rawValue) + 0.5), overlap: 0.4),
                                       with: .color(RainbowPalette.color(color)), lineWidth: band + 0.5)
                    }
                }
                if quarter < repaired {
                    // A sparkle on each repaired part: it is not told by colour alone.
                    let angle = (start + 22.5) * .pi / 180
                    let spot = CGPoint(x: centre.x + CGFloat(cos(angle)) * radius, y: centre.y + CGFloat(sin(angle)) * radius)
                    sparkle(at: spot, size: band * (1.4 + 0.3 * CGFloat(sin(time * 3 + Double(quarter) * 1.7))), in: &context)
                }
            }
        }
    }

    private func sparkle(at point: CGPoint, size: CGFloat, in context: inout GraphicsContext) {
        var star = Path()
        for index in 0..<8 {
            let angle = Double(index) * .pi / 4
            let reach = index % 2 == 0 ? size : size * 0.28
            let corner = CGPoint(x: point.x + CGFloat(cos(angle)) * reach, y: point.y + CGFloat(sin(angle)) * reach)
            if index == 0 { star.move(to: corner) } else { star.addLine(to: corner) }
        }
        star.closeSubpath()
        context.stroke(star, with: .color(Color(red: 0.95, green: 0.7, blue: 0.1)), lineWidth: 1.5)
        context.fill(star, with: .color(.white))
    }
}

/// A bright sky with drifting clouds and small floating platforms with crystals.
struct RainbowBackdrop: View {
    let time: TimeInterval
    let reducesMotion: Bool

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.55, green: 0.75, blue: 0.98), Color(red: 0.93, green: 0.9, blue: 0.99)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let moment = reducesMotion ? 0 : time
            for (index, height) in [0.13, 0.27, 0.56].enumerated() {
                let x = (Double(index) * 0.37 + 0.1 + moment * (0.008 + 0.003 * Double(index))).truncatingRemainder(dividingBy: 1.3) - 0.15
                cloud(at: CGPoint(x: size.width * x, y: size.height * height), width: size.width * 0.26, in: &context)
            }
            let bob = CGFloat(reducesMotion ? 0 : sin(moment * 0.9)) * 4
            platform(at: CGPoint(x: size.width * 0.1, y: size.height * 0.2 + bob), width: size.width * 0.17,
                     crystal: .blue, in: &context)
            platform(at: CGPoint(x: size.width * 0.91, y: size.height * 0.18 - bob), width: size.width * 0.14,
                     crystal: .violet, in: &context)
        }
        .accessibilityHidden(true)
    }

    private func cloud(at point: CGPoint, width: CGFloat, in context: inout GraphicsContext) {
        // One shape, filled once: see-through circles filled one by one show their seams.
        var puffs = Path()
        for (x, y, size) in [(-0.28, 0.04, 0.4), (0.0, -0.1, 0.52), (0.28, 0.04, 0.4)] {
            let side = width * size
            puffs.addEllipse(in: CGRect(x: point.x + width * x - side / 2, y: point.y + width * y - side / 2,
                                        width: side, height: side))
        }
        context.fill(puffs, with: .color(.white.opacity(0.8)))
    }

    private func platform(at point: CGPoint, width: CGFloat, crystal: RainbowColor, in context: inout GraphicsContext) {
        var rock = Path()
        rock.move(to: CGPoint(x: point.x - width / 2, y: point.y))
        rock.addLine(to: CGPoint(x: point.x, y: point.y + width * 0.45))
        rock.addLine(to: CGPoint(x: point.x + width / 2, y: point.y))
        rock.closeSubpath()
        context.fill(rock, with: .color(Color(red: 0.6, green: 0.52, blue: 0.72)))
        context.fill(Path(ellipseIn: CGRect(x: point.x - width / 2, y: point.y - width * 0.12,
                                            width: width, height: width * 0.24)), with: .color(.white))
        var gem = Path()
        gem.move(to: CGPoint(x: point.x, y: point.y - width * 0.45))
        gem.addLine(to: CGPoint(x: point.x + width * 0.13, y: point.y - width * 0.2))
        gem.addLine(to: CGPoint(x: point.x, y: point.y - width * 0.01))
        gem.addLine(to: CGPoint(x: point.x - width * 0.13, y: point.y - width * 0.2))
        gem.closeSubpath()
        context.fill(gem, with: .color(RainbowPalette.color(crystal)))
        context.stroke(gem, with: .color(.white), lineWidth: 1.5)
    }
}
