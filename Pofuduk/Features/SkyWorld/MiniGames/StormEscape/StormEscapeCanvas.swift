import SwiftUI
import PofudukCore

/// Where things are on screen: the valley seen from behind Pofuduk, far things small and high, near things big and low.
struct StormProjection {
    let size: CGSize

    var horizon: CGFloat { size.height * 0.30 }
    var playerY: CGFloat { size.height * 0.66 }
    var halfWidth: CGFloat { size.width * 0.44 }
    var centerX: CGFloat { size.width / 2 }

    func scale(depth: Double) -> CGFloat { 1 - 0.66 * CGFloat(min(1, max(0, depth))) }

    func point(x: Double, depth: Double) -> CGPoint {
        let d = Double(min(1, max(0, depth)))
        let t = CGFloat(pow(d, 0.85))
        let px = centerX + CGFloat(x) * halfWidth * scale(depth: depth)
        return CGPoint(x: px, y: playerY - (playerY - horizon) * t)
    }

    func width(_ units: Double, depth: Double) -> CGFloat { CGFloat(units) * halfWidth * scale(depth: depth) }

    /// A finger's horizontal position as a playing position, -1 ... 1.
    func lane(forScreenX px: CGFloat) -> Double { Double(max(-1, min(1, (px - centerX) / halfWidth))) }
}

/// Draws the storm valley from the engine's state. Nothing here decides anything about the game.
struct StormEscapeCanvas: View {
    let engine: StormEscapeEngine
    let time: TimeInterval
    let reducesMotion: Bool

    var body: some View {
        Canvas { context, size in
            let projection = StormProjection(size: size)
            drawBackdrop(&context, size: size, projection: projection)
            drawWind(&context, size: size)
            var things: [(depth: Double, draw: (inout GraphicsContext) -> Void)] = []
            for hazard in engine.visibleHazards where hazard.phase != .passed || hazard.kind != .lightning {
                things.append((hazard.depth, { drawHazard(&$0, hazard, projection) }))
            }
            for pickup in engine.visiblePickups {
                let depth = engine.depth(of: pickup)
                things.append((depth, { drawPickup(&$0, pickup, depth: depth, projection) }))
            }
            for thing in things.sorted(by: { $0.depth > $1.depth }) { thing.draw(&context) }
        }
        .accessibilityHidden(true)
    }

    // MARK: Backdrop

    private func drawBackdrop(_ context: inout GraphicsContext, size: CGSize, projection p: StormProjection) {
        let skyRect = CGRect(x: 0, y: 0, width: size.width, height: p.horizon + 2)
        let sky = Gradient(colors: [Color(red: 0.27, green: 0.24, blue: 0.50), Color(red: 0.74, green: 0.60, blue: 0.86)])
        context.fill(Path(skyRect), with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: p.horizon)))

        // Far mountains.
        var mountains = Path()
        mountains.move(to: CGPoint(x: 0, y: p.horizon))
        let peaks: [(CGFloat, CGFloat)] = [(0.10, 0.70), (0.26, 0.42), (0.42, 0.66), (0.58, 0.36), (0.76, 0.62), (0.90, 0.45), (1.0, 0.7)]
        for peak in peaks {
            mountains.addLine(to: CGPoint(x: size.width * peak.0, y: p.horizon - p.horizon * 0.34 * (1 - peak.1) - 8))
        }
        mountains.addLine(to: CGPoint(x: size.width, y: p.horizon))
        mountains.closeSubpath()
        context.fill(mountains, with: .color(Color(red: 0.43, green: 0.37, blue: 0.64)))

        let groundRect = CGRect(x: 0, y: p.horizon, width: size.width, height: size.height - p.horizon)
        let ground = Gradient(colors: [Color(red: 0.46, green: 0.42, blue: 0.70), Color(red: 0.26, green: 0.23, blue: 0.47)])
        context.fill(Path(groundRect), with: .linearGradient(ground, startPoint: CGPoint(x: 0, y: p.horizon), endPoint: CGPoint(x: 0, y: size.height)))

        // A few lines that run to the horizon, so the way forward reads as depth.
        for lane in [-1.0, -0.5, 0.0, 0.5, 1.0] {
            var line = Path()
            line.move(to: p.point(x: lane, depth: 1))
            line.addLine(to: CGPoint(x: p.centerX + CGFloat(lane) * p.halfWidth * 1.6, y: size.height))
            context.stroke(line, with: .color(.white.opacity(0.12)), lineWidth: 1.5)
        }
    }

    private func drawWind(_ context: inout GraphicsContext, size: CGSize) {
        let wind = engine.activeWind
        guard wind != 0 else { return }
        let direction: CGFloat = wind > 0 ? 1 : -1
        for index in 0..<9 {
            let row = size.height * (0.12 + 0.09 * CGFloat(index))
            let travel = reducesMotion ? 0.5 : (time * 0.6 + Double(index) * 0.37).truncatingRemainder(dividingBy: 1)
            let progress = direction > 0 ? CGFloat(travel) : CGFloat(1 - travel)
            let x = size.width * (progress * 1.2 - 0.1)
            var streak = Path()
            streak.move(to: CGPoint(x: x, y: row))
            streak.addLine(to: CGPoint(x: x + direction * 46, y: row))
            streak.addLine(to: CGPoint(x: x + direction * 38, y: row - 5))
            streak.move(to: CGPoint(x: x + direction * 46, y: row))
            streak.addLine(to: CGPoint(x: x + direction * 38, y: row + 5))
            context.stroke(streak, with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }

    // MARK: Hazards

    private func drawHazard(_ context: inout GraphicsContext, _ hazard: StormHazardView, _ p: StormProjection) {
        switch hazard.kind {
        case .hail: drawHail(&context, hazard, p)
        case .stormCloud: drawStormCloud(&context, hazard, p)
        case .lightning: drawLightning(&context, hazard, p)
        }
    }

    private func drawHail(_ context: inout GraphicsContext, _ hazard: StormHazardView, _ p: StormProjection) {
        let center = p.point(x: hazard.x, depth: hazard.depth)
        let half = max(10, p.width(hazard.halfWidth, depth: hazard.depth))
        let rect = CGRect(x: center.x - half, y: center.y - half, width: half * 2, height: half * 2)
        let ice = Gradient(colors: [Color(red: 0.92, green: 0.98, blue: 1.0), Color(red: 0.55, green: 0.78, blue: 0.96)])
        context.fill(Path(ellipseIn: rect), with: .linearGradient(ice, startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
        context.stroke(Path(ellipseIn: rect), with: .color(Color(red: 0.10, green: 0.20, blue: 0.45)), lineWidth: max(2, half * 0.12))
        // Facets, so it reads as ice and not only by its colour.
        var facets = Path()
        facets.move(to: CGPoint(x: rect.midX - half * 0.5, y: rect.midY - half * 0.1))
        facets.addLine(to: CGPoint(x: rect.midX - half * 0.1, y: rect.midY - half * 0.5))
        facets.move(to: CGPoint(x: rect.midX + half * 0.1, y: rect.midY + half * 0.5))
        facets.addLine(to: CGPoint(x: rect.midX + half * 0.5, y: rect.midY + half * 0.1))
        context.stroke(facets, with: .color(.white), style: StrokeStyle(lineWidth: max(2, half * 0.1), lineCap: .round))
    }

    private func drawStormCloud(_ context: inout GraphicsContext, _ hazard: StormHazardView, _ p: StormProjection) {
        let center = p.point(x: hazard.x, depth: hazard.depth)
        let half = max(14, p.width(hazard.halfWidth, depth: hazard.depth))
        let color = Color(red: 0.30, green: 0.25, blue: 0.48)
        let puffs: [(CGFloat, CGFloat, CGFloat)] = [(-0.55, 0.12, 0.52), (0.0, -0.18, 0.66), (0.55, 0.10, 0.52), (0.0, 0.22, 0.62)]
        for puff in puffs {
            let radius = half * puff.2
            let rect = CGRect(x: center.x + half * puff.0 - radius, y: center.y + half * puff.1 - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(color))
        }
        let outline = Path(ellipseIn: CGRect(x: center.x - half * 1.05, y: center.y - half * 0.75, width: half * 2.1, height: half * 1.5))
        // A light edge under the dark dashes, so the cloud stands out from the dark valley.
        let strong = context.environment.colorSchemeContrast == .increased
        context.stroke(outline, with: .color(.white.opacity(strong ? 1 : 0.55)), lineWidth: max(3, half * (strong ? 0.16 : 0.1)))
        context.stroke(outline, with: .color(Color(red: 0.12, green: 0.10, blue: 0.28).opacity(0.7)), style: StrokeStyle(lineWidth: max(2, half * 0.06), dash: [6, 5]))
        // A cross little face.
        let eye = max(2.5, half * 0.07)
        for side: CGFloat in [-1, 1] {
            context.fill(Path(ellipseIn: CGRect(x: center.x + side * half * 0.28 - eye, y: center.y - eye, width: eye * 2, height: eye * 2.4)), with: .color(.white))
        }
        var mouth = Path()
        mouth.move(to: CGPoint(x: center.x - half * 0.16, y: center.y + half * 0.32))
        mouth.addQuadCurve(to: CGPoint(x: center.x + half * 0.16, y: center.y + half * 0.32), control: CGPoint(x: center.x, y: center.y + half * 0.2))
        context.stroke(mouth, with: .color(.white), style: StrokeStyle(lineWidth: max(2, half * 0.05), lineCap: .round))
    }

    private func drawLightning(_ context: inout GraphicsContext, _ hazard: StormHazardView, _ p: StormProjection) {
        let ground = p.point(x: hazard.x, depth: 0)
        let half = max(16, p.width(hazard.halfWidth, depth: 0))
        let size = p.size
        switch hazard.phase {
        case .approaching:
            // A small dark cloud gathers high up at the spot.
            let cloud = CGRect(x: ground.x - half, y: size.height * 0.04, width: half * 2, height: half * 0.9)
            context.fill(Path(ellipseIn: cloud), with: .color(Color(red: 0.30, green: 0.25, blue: 0.48).opacity(0.85)))
        case .warning:
            let pulse = reducesMotion ? 1.0 : 0.85 + 0.15 * sin(time * 14)
            let spot = CGRect(x: ground.x - half, y: ground.y - half * 0.42, width: half * 2, height: half * 0.84)
            let strength = 0.25 + 0.4 * hazard.warningProgress
            context.fill(Path(ellipseIn: spot), with: .color(Color(red: 1.0, green: 0.86, blue: 0.30).opacity(strength)))
            context.stroke(Path(ellipseIn: spot.insetBy(dx: -4 * pulse, dy: -2 * pulse)), with: .color(.white),
                           style: StrokeStyle(lineWidth: 3.5, dash: [9, 6]))
            context.draw(Text("!").font(.system(size: max(22, half * 0.9), weight: .heavy, design: .rounded)).foregroundStyle(Color(red: 0.35, green: 0.12, blue: 0.45)),
                         at: CGPoint(x: ground.x, y: ground.y))
            var beam = Path()
            beam.move(to: CGPoint(x: ground.x, y: 0))
            beam.addLine(to: CGPoint(x: ground.x, y: spot.minY))
            context.stroke(beam, with: .color(.white.opacity(0.28 + 0.3 * hazard.warningProgress)), style: StrokeStyle(lineWidth: 3, dash: [4, 8]))
        case .active:
            var bolt = Path()
            let steps = 7
            bolt.move(to: CGPoint(x: ground.x, y: 0))
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let wiggle: CGFloat = step % 2 == 0 ? half * 0.35 : -half * 0.35
                bolt.addLine(to: CGPoint(x: ground.x + (step == steps ? 0 : wiggle), y: ground.y * t))
            }
            context.stroke(bolt, with: .color(Color(red: 0.35, green: 0.12, blue: 0.45)), style: StrokeStyle(lineWidth: max(10, half * 0.5), lineCap: .round, lineJoin: .round))
            context.stroke(bolt, with: .color(Color(red: 1.0, green: 0.92, blue: 0.40)), style: StrokeStyle(lineWidth: max(6, half * 0.3), lineCap: .round, lineJoin: .round))
            context.stroke(bolt, with: .color(.white), style: StrokeStyle(lineWidth: max(2, half * 0.1), lineCap: .round, lineJoin: .round))
        case .passed:
            break
        }
    }

    // MARK: Pickups

    private func drawPickup(_ context: inout GraphicsContext, _ pickup: StormPickup, depth: Double, _ p: StormProjection) {
        let center = p.point(x: pickup.x, depth: depth)
        let size = max(26, p.width(pickup.radius * 2.2, depth: depth))
        let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
        let symbol: String
        let color: Color
        switch pickup.kind {
        case .star: symbol = "star.fill"; color = Color(red: 1.0, green: 0.84, blue: 0.20)
        case .sun: symbol = "sun.max.fill"; color = Color(red: 1.0, green: 0.60, blue: 0.15)
        case .shield: symbol = "umbrella.fill"; color = Color(red: 1.0, green: 0.55, blue: 0.75)
        case .energy: symbol = "sparkles"; color = Color(red: 0.55, green: 0.95, blue: 0.85)
        }
        var outline = context.resolve(Image(systemName: symbol))
        outline.shading = .color(Color(red: 0.16, green: 0.12, blue: 0.34))
        context.draw(outline, in: rect.insetBy(dx: -size * 0.1, dy: -size * 0.1))
        var image = context.resolve(Image(systemName: symbol))
        image.shading = .color(color)
        context.draw(image, in: rect)
    }
}
