import SwiftUI
import PofudukCore

/// The sky behind the whole screen: warm near the ground, deeper and cooler up high, grey when it rains.
struct WaterSkyBackground: View {
    let stage: WaterStage

    var body: some View {
        LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    private var colors: [Color] {
        switch stage {
        case .evaporation, .ground:
            return [Color(red: 0.55, green: 0.8, blue: 0.98), Color(red: 0.86, green: 0.95, blue: 0.9)]
        case .rising:
            return [Color(red: 0.48, green: 0.72, blue: 0.96), Color(red: 0.8, green: 0.92, blue: 0.98)]
        case .condensation, .cloud:
            return [Color(red: 0.36, green: 0.55, blue: 0.86), Color(red: 0.68, green: 0.83, blue: 0.97)]
        case .rain:
            return [Color(red: 0.48, green: 0.56, blue: 0.72), Color(red: 0.72, green: 0.8, blue: 0.88)]
        }
    }
}

/// The picture of the current step: places and weather. The pieces are views of their own, so they can be touched.
/// Positions are the same shares of the size as the core's `WaterSpot`s.
struct WaterSceneCanvas: View {
    let stage: WaterStage
    let phase: WaterPhase
    /// Moves made in this step (the puddle shrinks, the cloud and the drop grow).
    let done: Int
    let time: TimeInterval
    let reducesMotion: Bool

    private static let landColor = Color(red: 0.42, green: 0.72, blue: 0.4)
    private static let mountainColor = Color(red: 0.3, green: 0.52, blue: 0.45)

    /// The colour at the bottom of the picture.
    static func groundColor(for stage: WaterStage, phase: WaterPhase) -> Color {
        if phase == .ordering || phase == .finished { return landColor }
        switch stage {
        case .evaporation, .rising, .ground: return landColor
        case .condensation, .cloud, .rain: return mountainColor
        }
    }

    private var motion: Double { reducesMotion ? 0 : time }
    /// The pieces are all in place (the explanation is up).
    private var isDone: Bool { phase == .explanation }

    var body: some View {
        Canvas { context, size in
            if phase == .ordering || phase == .finished {
                wholeCycle(in: &context, size: size)
                return
            }
            switch stage {
            case .evaporation: evaporation(in: &context, size: size)
            case .rising: rising(in: &context, size: size)
            case .condensation: condensation(in: &context, size: size)
            case .cloud: cloudForming(in: &context, size: size)
            case .rain: raining(in: &context, size: size)
            case .ground: ground(in: &context, size: size)
            }
        }
    }

    // MARK: Steps

    private func evaporation(in context: inout GraphicsContext, size: CGSize) {
        sun(in: &context, at: CGPoint(x: size.width * 0.84, y: size.width * 0.11 + 4), radius: size.width * 0.11)
        land(in: &context, size: size)
        let shrink = 1 - Double(min(done, 3)) * 0.14
        water(in: &context, center: CGPoint(x: size.width * 0.55, y: size.height * 0.86),
              width: size.width * 0.44 * shrink, height: size.height * 0.13 * shrink)
        // Rising warmth over the puddle, one wisp for each ray.
        for index in 0..<min(done, 3) {
            wisp(in: &context, at: CGPoint(x: size.width * (0.42 + 0.13 * Double(index)), y: size.height * 0.68),
                 height: size.height * 0.16, shift: Double(index))
        }
    }

    private func rising(in context: inout GraphicsContext, size: CGSize) {
        land(in: &context, size: size)
        water(in: &context, center: CGPoint(x: size.width * 0.5, y: size.height * 0.93),
              width: size.width * 0.34, height: size.height * 0.08)
        for (index, move) in stage.action.moves.enumerated() {
            let center = CGPoint(x: size.width * move.to.x, y: size.height * move.to.y)
            let radius = size.width * 0.085
            let circle = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.fill(circle, with: .color(.white.opacity(index < done ? 0.75 : 0.35)))
            context.stroke(circle, with: .color(.white), lineWidth: 2)
            wisp(in: &context, at: CGPoint(x: center.x, y: center.y + radius * 0.7), height: radius * 1.4, shift: Double(index))
        }
    }

    private func condensation(in context: inout GraphicsContext, size: CGSize) {
        mountains(in: &context, size: size)
        let spot = stage.action.moves[0].to
        let center = CGPoint(x: size.width * spot.x, y: size.height * spot.y)
        // The droplet grows around the grain as the vapour arrives.
        if done > 0 {
            let radius = size.width * (0.02 + 0.018 * Double(done))
            let drop = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.fill(drop, with: .color(Color(red: 0.45, green: 0.72, blue: 0.96).opacity(0.85)))
            context.stroke(drop, with: .color(.white), lineWidth: 2)
        }
        for offset in [CGPoint(x: -4, y: 2), CGPoint(x: 5, y: -3), CGPoint(x: 1, y: 6), CGPoint(x: -1, y: -5)] {
            context.fill(Path(ellipseIn: CGRect(x: center.x + offset.x - 3, y: center.y + offset.y - 3, width: 6, height: 6)),
                         with: .color(Color(red: 0.45, green: 0.33, blue: 0.22)))
        }
        context.draw(Text("toz").font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.17, green: 0.19, blue: 0.33)),
                     at: CGPoint(x: center.x, y: center.y + size.width * 0.12))
    }

    private func cloudForming(in context: inout GraphicsContext, size: CGSize) {
        mountains(in: &context, size: size)
        let spot = stage.action.moves[0].to
        let grown = Double(done) / Double(stage.action.required)
        cloud(in: &context, center: CGPoint(x: size.width * spot.x, y: size.height * spot.y),
              width: size.width * (0.28 + 0.3 * grown), opacity: 0.35 + 0.65 * grown)
    }

    private func raining(in context: inout GraphicsContext, size: CGSize) {
        mountains(in: &context, size: size)
        cloud(in: &context, center: CGPoint(x: size.width * 0.5, y: max(size.height * 0.3, size.width * 0.24)),
              width: size.width * 0.7, opacity: 0.95)
        let spot = stage.action.moves[0].to
        let center = CGPoint(x: size.width * spot.x, y: size.height * spot.y)
        drop(in: &context, at: CGPoint(x: center.x, y: center.y + (isDone ? size.height * 0.16 : 0)),
             width: size.width * (0.08 + 0.018 * Double(done)))
        if isDone { rainStreaks(in: &context, size: size) }
    }

    private func ground(in context: inout GraphicsContext, size: CGSize) {
        cloud(in: &context, center: CGPoint(x: size.width * 0.52, y: size.width * 0.17), width: size.width * 0.5, opacity: 0.95)
        // High enough to carry the river, the lake and the soil; the usual plants would peek out from under them.
        land(in: &context, size: size, crest: 0.48, withPlants: false)
        plants(in: &context, at: CGPoint(x: size.width * 0.54, y: size.height * 0.67), height: 36)
        // River, lake and soil with plants, where the three places are.
        var river = Path()
        river.move(to: CGPoint(x: size.width * -0.06, y: size.height * 0.58))   // comes in from off screen
        river.addCurve(to: CGPoint(x: size.width * 0.4, y: size.height * 0.87),   // into the lake
                       control1: CGPoint(x: size.width * 0.4, y: size.height * 0.58),
                       control2: CGPoint(x: size.width * 0.02, y: size.height * 0.82))
        context.stroke(river, with: .color(Color(red: 0.32, green: 0.62, blue: 0.93)),
                       style: StrokeStyle(lineWidth: size.width * 0.09, lineCap: .round))
        water(in: &context, center: CGPoint(x: size.width * 0.52, y: size.height * 0.86),
              width: size.width * 0.36, height: size.height * 0.2)
        let soil = CGRect(x: size.width * 0.68, y: size.height * 0.62, width: size.width * 0.34, height: size.height * 0.2)
        context.fill(Path(ellipseIn: soil), with: .color(Color(red: 0.6, green: 0.45, blue: 0.3)))
        plants(in: &context, at: CGPoint(x: size.width * 0.93, y: size.height * 0.66), height: size.height * 0.16)
        if isDone { wisp(in: &context, at: CGPoint(x: size.width * 0.52, y: size.height * 0.72), height: size.height * 0.2, shift: 0) }
    }

    /// Behind the last puzzle and the result: sun, cloud, rain, lake and a rainbow together.
    private func wholeCycle(in context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.95)
        let colors: [Color] = [.red, .orange, .yellow, .green, .blue, .purple]
        for (index, color) in colors.enumerated() {
            var arc = Path()
            arc.addArc(center: center, radius: size.width * 0.42 - CGFloat(index) * 7,
                       startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            context.stroke(arc, with: .color(color.opacity(0.8)), lineWidth: 7)
        }
        sun(in: &context, at: CGPoint(x: size.width * 0.84, y: size.height * 0.16), radius: size.width * 0.09)
        cloud(in: &context, center: CGPoint(x: size.width * 0.3, y: size.height * 0.22), width: size.width * 0.42, opacity: 1)
        land(in: &context, size: size)
        water(in: &context, center: CGPoint(x: size.width * 0.55, y: size.height * 0.9),
              width: size.width * 0.42, height: size.height * 0.12)
    }

    // MARK: Pieces of the picture

    private func sun(in context: inout GraphicsContext, at center: CGPoint, radius: CGFloat) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.6), Color(red: 1, green: 0.74, blue: 0.2)]),
            center: center, startRadius: 0, endRadius: radius))
    }

    private func land(in context: inout GraphicsContext, size: CGSize, crest: Double = 0.78, withPlants: Bool = true) {
        var hill = Path()
        hill.move(to: CGPoint(x: 0, y: size.height * (crest + 0.06)))
        hill.addQuadCurve(to: CGPoint(x: size.width, y: size.height * (crest + 0.04)),
                          control: CGPoint(x: size.width * 0.5, y: size.height * (crest - 0.06)))
        hill.addLine(to: CGPoint(x: size.width, y: size.height))
        hill.addLine(to: CGPoint(x: 0, y: size.height))
        hill.closeSubpath()
        context.fill(hill, with: .color(Self.landColor))
        guard withPlants else { return }
        for x in [0.08, 0.3, 0.8, 0.94] {
            plants(in: &context, at: CGPoint(x: size.width * x, y: size.height * 0.84), height: min(size.height * 0.09, 44))
        }
    }

    private func plants(in context: inout GraphicsContext, at base: CGPoint, height: CGFloat) {
        for lean in [-0.5, 0, 0.5] {
            var leaf = Path()
            leaf.move(to: base)
            leaf.addQuadCurve(to: CGPoint(x: base.x + height * lean, y: base.y - height),
                              control: CGPoint(x: base.x + height * (lean * 0.7 - 0.3), y: base.y - height * 0.7))
            leaf.addQuadCurve(to: base,
                              control: CGPoint(x: base.x + height * (lean * 0.4 + 0.3), y: base.y - height * 0.4))
            context.fill(leaf, with: .color(Color(red: 0.18, green: 0.5, blue: 0.26)))
        }
    }

    private func water(in context: inout GraphicsContext, center: CGPoint, width: CGFloat, height: CGFloat) {
        let rect = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        context.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.32, green: 0.62, blue: 0.93)))
        context.stroke(Path(ellipseIn: rect.insetBy(dx: width * 0.18, dy: height * 0.24)), with: .color(.white.opacity(0.6)),
                       lineWidth: 2)
    }

    private func mountains(in context: inout GraphicsContext, size: CGSize) {
        var range = Path()
        range.move(to: CGPoint(x: 0, y: size.height))
        for (x, y) in [(0.0, 0.92), (0.2, 0.78), (0.38, 0.9), (0.62, 0.74), (0.82, 0.9), (1.0, 0.8)] {
            range.addLine(to: CGPoint(x: size.width * x, y: size.height * y))
        }
        range.addLine(to: CGPoint(x: size.width, y: size.height))
        range.closeSubpath()
        context.fill(range, with: .color(Self.mountainColor))
    }

    private func cloud(in context: inout GraphicsContext, center: CGPoint, width: CGFloat, opacity: Double) {
        var shape = Path()
        for (dx, dy, r) in [(-0.3, 0.04, 0.18), (-0.08, -0.08, 0.24), (0.18, -0.03, 0.21), (0.34, 0.06, 0.15), (0.0, 0.08, 0.2)] {
            let radius = width * r
            shape.addEllipse(in: CGRect(x: center.x + width * dx - radius, y: center.y + width * dy - radius,
                                        width: radius * 2, height: radius * 2))
        }
        var layer = context
        layer.opacity = opacity
        layer.drawLayer { inner in inner.fill(shape, with: .color(.white)) }
    }

    private func drop(in context: inout GraphicsContext, at center: CGPoint, width: CGFloat) {
        var shape = Path()
        shape.move(to: CGPoint(x: center.x, y: center.y - width))
        shape.addQuadCurve(to: CGPoint(x: center.x + width / 2, y: center.y + width * 0.2),
                           control: CGPoint(x: center.x + width * 0.4, y: center.y - width * 0.4))
        shape.addArc(center: CGPoint(x: center.x, y: center.y + width * 0.2), radius: width / 2,
                     startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        shape.addQuadCurve(to: CGPoint(x: center.x, y: center.y - width),
                           control: CGPoint(x: center.x - width * 0.4, y: center.y - width * 0.4))
        context.fill(shape, with: .color(Color(red: 0.25, green: 0.55, blue: 0.92)))
        context.stroke(shape, with: .color(.white), lineWidth: 2)
    }

    /// Soft wavy lines going up: warmth and vapour.
    private func wisp(in context: inout GraphicsContext, at base: CGPoint, height: CGFloat, shift: Double) {
        var path = Path()
        path.move(to: base)
        for step in 1...6 {
            let part = Double(step) / 6
            path.addLine(to: CGPoint(x: base.x + sin(part * .pi * 3 + motion * 2 + shift) * 5,
                                     y: base.y - height * part))
        }
        context.stroke(path, with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }

    private func rainStreaks(in context: inout GraphicsContext, size: CGSize) {
        for index in 0..<14 {
            let x = size.width * (0.18 + 0.66 * Double((index * 5) % 14) / 14)
            let fall = (motion * 0.9 + Double(index) * 0.137).truncatingRemainder(dividingBy: 1)
            let y = size.height * (0.4 + 0.45 * fall)
            var streak = Path()
            streak.move(to: CGPoint(x: x, y: y))
            streak.addLine(to: CGPoint(x: x - 3, y: y + 14))
            context.stroke(streak, with: .color(Color(red: 0.25, green: 0.55, blue: 0.92)),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }
}

/// A piece to carry. Each kind has its own shape, so it is not told by colour alone.
struct WaterPieceIcon: View {
    let stage: WaterStage

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.92))
            switch stage {
            case .evaporation:
                Circle().stroke(Color(red: 0.72, green: 0.36, blue: 0), lineWidth: 3)
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Color(red: 0.72, green: 0.36, blue: 0))
            case .rising, .condensation:
                // Vapour cannot be seen; the broken outline says it is only drawn so it can be carried.
                Circle().stroke(PofudukColor.accentOnWhite, style: StrokeStyle(lineWidth: 3, dash: [5, 4]))
                Image(systemName: "humidity.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(PofudukColor.accentOnWhite)
            case .cloud, .rain:
                Circle().stroke(Color(red: 0.2, green: 0.48, blue: 0.86), lineWidth: 3)
                Image(systemName: "drop.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(Color(red: 0.25, green: 0.55, blue: 0.92))
            case .ground:
                Circle().stroke(Color(red: 0.2, green: 0.48, blue: 0.86), lineWidth: 3)
                ZStack {
                    Image(systemName: "drop.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(Color(red: 0.25, green: 0.55, blue: 0.92))
                    HStack(spacing: 6) {
                        Circle().fill(.white).frame(width: 6, height: 6)
                        Circle().fill(.white).frame(width: 6, height: 6)
                    }
                    .offset(y: 6)
                }
            }
        }
        .frame(width: 56, height: 56)
        .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
    }
}

/// Marks where the pieces go.
struct WaterRing: View {
    var body: some View {
        Circle()
            .stroke(.white, style: StrokeStyle(lineWidth: 4, dash: [8, 6]))
            .shadow(color: .black.opacity(0.3), radius: 2)
            .frame(width: 72, height: 72)
            .contentShape(Circle())
    }
}

/// One of the last step's places, with its name.
struct WaterPlaceLabel: View {
    let index: Int

    var body: some View {
        let place = [("Dere", "water.waves"), ("Göl", "drop.circle.fill"), ("Toprak", "leaf.fill")][index % 3]
        VStack(spacing: 2) {
            Image(systemName: place.1).font(.system(size: 22, weight: .bold))
            Text(place.0).font(.system(size: 14, weight: .bold, design: .rounded))
        }
        .foregroundStyle(PofudukColor.ink)
        .frame(width: 68, height: 60)
        .background(PofudukColor.surfaceStrong, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(PofudukColor.accent, style: StrokeStyle(lineWidth: 3, dash: [7, 5])))
    }
}
