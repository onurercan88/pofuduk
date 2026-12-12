import SwiftUI
import PofudukCore

/// Where things are on screen: one unit of the sky is half its width (less on a wide screen), and height 0 lies low
/// enough that Pofuduk at his lowest stays above the buttons.
struct StarProjection {
    let size: CGSize

    var unit: CGFloat { min(size.width * 0.48, size.height * 0.27) }
    var centerX: CGFloat { size.width / 2 }
    var baseY: CGFloat { size.height * 0.82 }

    func point(x: Double, y: Double) -> CGPoint {
        CGPoint(x: centerX + CGFloat(x) * unit, y: baseY - CGFloat(y) * unit)
    }

    func length(_ units: Double) -> CGFloat { CGFloat(units) * unit }
}

/// Draws the sunny sky from the engine's state. Nothing here decides anything about the game. Pickups are bright
/// symbols; everything to stay away from has a dark outline and its own shape.
struct StarCatcherCanvas: View {
    let engine: StarCatcherEngine
    let time: TimeInterval
    let reducesMotion: Bool

    private static let ink = Color(red: 0.20, green: 0.16, blue: 0.38)

    var body: some View {
        Canvas { context, size in
            let projection = StarProjection(size: size)
            drawSky(&context, size: size)
            drawScenery(&context, size: size)
            drawWind(&context, size: size)
            for pickup in engine.visiblePickups { drawPickup(&context, pickup, projection) }
            for hazard in engine.visibleHazards { drawHazard(&context, hazard, projection) }
        }
        .accessibilityHidden(true)
    }

    // MARK: Sky and scenery

    private func drawSky(_ context: inout GraphicsContext, size: CGSize) {
        let sky = Gradient(colors: [Color(red: 0.52, green: 0.78, blue: 0.98), Color(red: 1.0, green: 0.90, blue: 0.66),
                                    Color(red: 1.0, green: 0.76, blue: 0.48)])
        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))

        let center = CGPoint(x: size.width * 0.82, y: size.height * 0.20)
        let radius = size.width * 0.11
        let turn = reducesMotion ? 0 : time * 0.15
        for ray in 0..<12 {
            let angle = turn + Double(ray) * .pi / 6
            let across = CGFloat(cos(angle)) * radius
            let down = CGFloat(sin(angle)) * radius
            var line = Path()
            line.move(to: CGPoint(x: center.x + across * 1.25, y: center.y + down * 1.25))
            line.addLine(to: CGPoint(x: center.x + across * 1.65, y: center.y + down * 1.65))
            context.stroke(line, with: .color(Color(red: 1.0, green: 0.82, blue: 0.30).opacity(0.8)),
                           style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
        let disc = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        let glow = Gradient(colors: [Color(red: 1.0, green: 0.97, blue: 0.70), Color(red: 1.0, green: 0.78, blue: 0.22)])
        context.fill(Path(ellipseIn: disc), with: .radialGradient(glow, center: center, startRadius: 0, endRadius: radius))
    }

    /// Soft clouds and little flower islands drifting down behind everything, so the flight reads as forward.
    private func drawScenery(_ context: inout GraphicsContext, size: CGSize) {
        let flown = reducesMotion ? 0 : CGFloat(engine.elapsed)
        let span = size.height + 200
        func drop(_ start: CGFloat, speed: CGFloat) -> CGFloat {
            (start * span + flown * speed).truncatingRemainder(dividingBy: span) - 100
        }
        for (x, start, width) in [(0.18, 0.10, 0.30), (0.74, 0.42, 0.24), (0.34, 0.68, 0.20), (0.88, 0.86, 0.28)]
            as [(CGFloat, CGFloat, CGFloat)] {
            puffs(&context, at: CGPoint(x: size.width * x, y: drop(start, speed: 22)), half: size.width * width / 2,
                  color: .white.opacity(0.45))
        }
        for (x, start) in [(0.07, 0.30), (0.94, 0.74)] as [(CGFloat, CGFloat)] {
            island(&context, at: CGPoint(x: size.width * x, y: drop(start, speed: 34)), half: size.width * 0.10)
        }
    }

    private func puffs(_ context: inout GraphicsContext, at center: CGPoint, half: CGFloat, color: Color) {
        var cloud = Path()
        for (dx, dy, r) in [(-0.55, 0.14, 0.44), (0.0, -0.12, 0.60), (0.55, 0.12, 0.46)] as [(CGFloat, CGFloat, CGFloat)] {
            let radius = half * r
            cloud.addEllipse(in: CGRect(x: center.x + half * dx - radius, y: center.y + half * dy - radius,
                                        width: radius * 2, height: radius * 2))
        }
        context.fill(cloud, with: .color(color))
    }

    private func island(_ context: inout GraphicsContext, at center: CGPoint, half: CGFloat) {
        var rock = Path()
        rock.move(to: CGPoint(x: center.x - half, y: center.y))
        rock.addLine(to: CGPoint(x: center.x + half, y: center.y))
        rock.addQuadCurve(to: CGPoint(x: center.x - half, y: center.y), control: CGPoint(x: center.x, y: center.y + half * 1.5))
        context.fill(rock, with: .color(Color(red: 0.72, green: 0.52, blue: 0.40).opacity(0.75)))
        let grass = CGRect(x: center.x - half, y: center.y - half * 0.22, width: half * 2, height: half * 0.44)
        context.fill(Path(ellipseIn: grass), with: .color(Color(red: 0.46, green: 0.74, blue: 0.40)))
        for dx: CGFloat in [-0.5, 0.05, 0.55] {
            let flower = CGPoint(x: center.x + half * dx, y: center.y - half * 0.38)
            var stem = Path()
            stem.move(to: CGPoint(x: flower.x, y: center.y - half * 0.05))
            stem.addLine(to: flower)
            context.stroke(stem, with: .color(Color(red: 0.30, green: 0.58, blue: 0.30)), lineWidth: 2)
            for petal in 0..<5 {
                let angle = Double(petal) * 2 * .pi / 5
                let r = half * 0.09
                let middle = CGPoint(x: flower.x + CGFloat(cos(angle)) * r, y: flower.y + CGFloat(sin(angle)) * r)
                context.fill(Path(ellipseIn: CGRect(x: middle.x - r, y: middle.y - r, width: r * 2, height: r * 2)),
                             with: .color(Color(red: 1.0, green: 0.56, blue: 0.62)))
            }
            let core = half * 0.06
            context.fill(Path(ellipseIn: CGRect(x: flower.x - core, y: flower.y - core, width: core * 2, height: core * 2)),
                         with: .color(Color(red: 1.0, green: 0.86, blue: 0.30)))
        }
    }

    private func drawWind(_ context: inout GraphicsContext, size: CGSize) {
        let wind = engine.activeWind
        guard wind != 0 else { return }
        let direction: CGFloat = wind > 0 ? 1 : -1
        for index in 0..<9 {
            let row = size.height * (0.16 + 0.08 * CGFloat(index))
            let travel = reducesMotion ? 0.5 : (time * 0.6 + Double(index) * 0.37).truncatingRemainder(dividingBy: 1)
            let progress = direction > 0 ? CGFloat(travel) : CGFloat(1 - travel)
            let x = size.width * (progress * 1.2 - 0.1)
            var streak = Path()
            streak.move(to: CGPoint(x: x, y: row))
            streak.addLine(to: CGPoint(x: x + direction * 46, y: row))
            streak.addLine(to: CGPoint(x: x + direction * 38, y: row - 5))
            streak.move(to: CGPoint(x: x + direction * 46, y: row))
            streak.addLine(to: CGPoint(x: x + direction * 38, y: row + 5))
            context.stroke(streak, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }

    // MARK: Pickups

    private func drawPickup(_ context: inout GraphicsContext, _ pickup: StarPickupView, _ p: StarProjection) {
        let center = p.point(x: pickup.x, y: pickup.y)
        let size = p.length(StarPickup.radius * 2.4)
        switch pickup.kind {
        case .star:
            symbol(&context, "star.fill", at: center, size: size, color: Color(red: 1.0, green: 0.84, blue: 0.14))
        case .sun:
            symbol(&context, "sun.max.fill", at: center, size: size * 1.15, color: Color(red: 1.0, green: 0.50, blue: 0.10))
        case .rainbow:
            drawRainbow(&context, at: center, radius: size * 0.75)
        }
    }

    private func symbol(_ context: inout GraphicsContext, _ name: String, at center: CGPoint, size: CGFloat, color: Color) {
        let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
        var outline = context.resolve(Image(systemName: name))
        outline.shading = .color(Color(red: 0.55, green: 0.28, blue: 0.05))
        context.draw(outline, in: rect.insetBy(dx: -size * 0.1, dy: -size * 0.1))
        var image = context.resolve(Image(systemName: name))
        image.shading = .color(color)
        context.draw(image, in: rect)
    }

    /// Arches of colour with "×2" under them: told apart by shape and text, not only by colour.
    private func drawRainbow(_ context: inout GraphicsContext, at center: CGPoint, radius: CGFloat) {
        let foot = CGPoint(x: center.x, y: center.y + radius * 0.35)
        let colors: [Color] = [.red, .orange, .yellow, .green, .blue]
        let band = radius * 0.14
        func arch(_ r: CGFloat) -> Path {
            var path = Path()
            path.addArc(center: foot, radius: r, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            return path
        }
        context.stroke(arch(radius - band * 2), with: .color(.white), lineWidth: band * 5 + 4)
        for (index, color) in colors.enumerated() {
            context.stroke(arch(radius - CGFloat(index) * band), with: .color(color), lineWidth: band)
        }
        context.stroke(arch(radius + band * 0.5 + 2), with: .color(Self.ink), lineWidth: 1.5)
        context.draw(Text("×2").font(.system(size: radius * 0.6, weight: .heavy, design: .rounded)).foregroundStyle(Self.ink),
                     at: CGPoint(x: foot.x, y: foot.y + radius * 0.3))
    }

    // MARK: Hazards

    private func drawHazard(_ context: inout GraphicsContext, _ hazard: StarHazardView, _ p: StarProjection) {
        let center = p.point(x: hazard.x, y: hazard.y)
        let half = p.length(hazard.radius)
        switch hazard.kind {
        case .stormCloud: drawStormCloud(&context, at: center, half: half)
        case .balloon: drawBalloon(&context, at: center, half: half)
        case .kite: drawKite(&context, at: center, half: half, id: hazard.id)
        }
    }

    private func drawStormCloud(_ context: inout GraphicsContext, at center: CGPoint, half: CGFloat) {
        puffs(&context, at: center, half: half * 1.08, color: Self.ink)
        puffs(&context, at: center, half: half, color: Color(red: 0.45, green: 0.42, blue: 0.62))
        // A grumpy little face.
        let eye = max(2.5, half * 0.08)
        for side: CGFloat in [-1, 1] {
            context.fill(Path(ellipseIn: CGRect(x: center.x + side * half * 0.28 - eye, y: center.y - eye * 1.6,
                                                width: eye * 2, height: eye * 2.4)), with: .color(.white))
            var brow = Path()
            brow.move(to: CGPoint(x: center.x + side * half * 0.46, y: center.y - half * 0.34))
            brow.addLine(to: CGPoint(x: center.x + side * half * 0.14, y: center.y - half * 0.20))
            context.stroke(brow, with: .color(.white), style: StrokeStyle(lineWidth: max(2, half * 0.06), lineCap: .round))
        }
        var mouth = Path()
        mouth.move(to: CGPoint(x: center.x - half * 0.18, y: center.y + half * 0.30))
        mouth.addQuadCurve(to: CGPoint(x: center.x + half * 0.18, y: center.y + half * 0.30),
                           control: CGPoint(x: center.x, y: center.y + half * 0.14))
        context.stroke(mouth, with: .color(.white), style: StrokeStyle(lineWidth: max(2, half * 0.06), lineCap: .round))
    }

    private func drawBalloon(_ context: inout GraphicsContext, at center: CGPoint, half: CGFloat) {
        let envelope = CGRect(x: center.x - half, y: center.y - half * 1.25, width: half * 2, height: half * 1.9)
        context.fill(Path(ellipseIn: envelope), with: .color(Color(red: 0.94, green: 0.30, blue: 0.36)))
        for width in [1.2, 0.5] as [CGFloat] {
            let stripe = CGRect(x: center.x - half * width / 2, y: envelope.minY, width: half * width, height: envelope.height)
            context.fill(Path(ellipseIn: stripe), with: .color(width > 1 ? .white : Color(red: 0.94, green: 0.30, blue: 0.36)))
        }
        context.stroke(Path(ellipseIn: envelope), with: .color(Self.ink), lineWidth: max(2, half * 0.09))
        let basket = CGRect(x: center.x - half * 0.28, y: center.y + half * 0.88, width: half * 0.56, height: half * 0.40)
        for side: CGFloat in [-1, 1] {
            var rope = Path()
            rope.move(to: CGPoint(x: center.x + side * half * 0.45, y: envelope.maxY - half * 0.18))
            rope.addLine(to: CGPoint(x: center.x + side * half * 0.24, y: basket.minY))
            context.stroke(rope, with: .color(Self.ink), lineWidth: 2)
        }
        context.fill(Path(roundedRect: basket, cornerRadius: half * 0.08), with: .color(Color(red: 0.62, green: 0.42, blue: 0.24)))
        context.stroke(Path(roundedRect: basket, cornerRadius: half * 0.08), with: .color(Self.ink), lineWidth: 2)
    }

    private func drawKite(_ context: inout GraphicsContext, at center: CGPoint, half: CGFloat, id: Int) {
        let top = CGPoint(x: center.x, y: center.y - half * 1.25)
        let right = CGPoint(x: center.x + half, y: center.y - half * 0.2)
        let bottom = CGPoint(x: center.x, y: center.y + half)
        let left = CGPoint(x: center.x - half, y: center.y - half * 0.2)
        var kite = Path()
        kite.addLines([top, right, bottom, left])
        kite.closeSubpath()
        context.fill(kite, with: .color(Color(red: 0.20, green: 0.66, blue: 0.62)))
        var upper = Path()
        upper.addLines([top, right, left])
        upper.closeSubpath()
        context.fill(upper, with: .color(Color(red: 0.60, green: 0.36, blue: 0.80)))
        context.stroke(kite, with: .color(Self.ink), style: StrokeStyle(lineWidth: max(2, half * 0.12), lineJoin: .round))
        var spars = Path()
        spars.move(to: top)
        spars.addLine(to: bottom)
        spars.move(to: left)
        spars.addLine(to: right)
        context.stroke(spars, with: .color(Self.ink), lineWidth: 1.5)
        // The tail, waving.
        let wave = reducesMotion ? 0 : CGFloat(sin(time * 6 + Double(id))) * half * 0.35
        var tail = Path()
        tail.move(to: bottom)
        tail.addCurve(to: CGPoint(x: bottom.x, y: bottom.y + half * 1.4),
                      control1: CGPoint(x: bottom.x + half * 0.5 + wave, y: bottom.y + half * 0.4),
                      control2: CGPoint(x: bottom.x - half * 0.5 + wave, y: bottom.y + half * 0.9))
        context.stroke(tail, with: .color(Self.ink), lineWidth: 2)
    }
}
