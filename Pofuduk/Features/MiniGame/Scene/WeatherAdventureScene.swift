import SpriteKit
import UIKit
import PofudukCore

/// Draws the game that `WeatherAdventureViewModel` runs. It holds no game state: every frame it puts reused sprites
/// where the engine says things are. Touches are handled by SwiftUI above it.
final class WeatherAdventureScene: SKScene {
    private weak var model: WeatherAdventureViewModel?
    private var art: WeatherAdventureArt?
    private let backdrop = SKSpriteNode()
    /// Pofuduk and everything around him; shaken by a hit.
    private let world = SKNode()
    private let pofuduk = SKSpriteNode()
    private let umbrella = SKSpriteNode()
    private let shield = SKSpriteNode()
    private let gustArrow = SKSpriteNode()
    private var gustStreaks: [SKSpriteNode] = []
    private var flying: [Int: SKSpriteNode] = [:]
    private var strikes: [Int: Strike] = [:]
    private var spareSprites: [SKSpriteNode] = []
    private var spareStrikes: [Strike] = []
    /// Fixed sets for the effects, used in turn: nothing is created while playing.
    private var sparks: [SKSpriteNode] = []
    private var labels: [SKLabelNode] = []
    private var nextSpark = 0
    private var nextLabel = 0
    private var skyClouds: [(node: SKSpriteNode, x: Double, y: Double, size: Double, speed: Double)] = []
    /// Animation time; stands still while the game is paused.
    private var clock: TimeInterval = 0
    private var lastUpdate: TimeInterval?
    private var reducesMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    init(model: WeatherAdventureViewModel) {
        self.model = model
        super.init(size: CGSize(width: 360, height: 540))
        scaleMode = .resizeFill
        backgroundColor = UIColor(red: 0.82, green: 0.88, blue: 1, alpha: 1)
    }

    required init?(coder: NSCoder) { fatalError("made in code only") }

    override func didMove(to view: SKView) {
        build()
    }

    override func update(_ currentTime: TimeInterval) {
        let seconds = lastUpdate.map { min(max(currentTime - $0, 0), 0.1) } ?? 0
        lastUpdate = currentTime
        model?.frame(at: currentTime)
        render(seconds)
    }

    /// An empty sky for a new game.
    func reset() {
        for id in Array(flying.keys) { recycle(sprite: id) }
        for id in Array(strikes.keys) { recycle(strike: id) }
        clock = 0
    }

    /// The game is closed: drop the sprites and textures.
    func releaseResources() {
        isPaused = true
        removeAllActions()
        world.removeAllChildren()
        removeAllChildren()
        flying = [:]
        strikes = [:]
        spareSprites = []
        spareStrikes = []
        sparks = []
        labels = []
        skyClouds = []
        gustStreaks = []
        art = nil
        model = nil
    }

    // MARK: - Building

    private func build() {
        guard art == nil, model != nil else { return }
        let art = WeatherAdventureArt()
        self.art = art

        backdrop.texture = art.sky
        backdrop.zPosition = -20
        addChild(backdrop)
        let places: [(Double, Double, Double, Double)] = [
            (0.18, 0.10, 0.42, 0.030), (0.82, 0.28, 0.30, 0.022), (0.30, 0.52, 0.26, 0.018),
            (0.74, 0.70, 0.38, 0.034), (0.12, 0.86, 0.24, 0.026)
        ]
        for place in places {
            let node = SKSpriteNode(texture: art.cloudDecor)
            node.alpha = 0.65
            node.zPosition = -10
            addChild(node)
            skyClouds.append((node, place.0, place.1, place.2, place.3))
        }
        addChild(world)

        pofuduk.zPosition = 10
        shield.texture = art.shield
        shield.zPosition = 11
        shield.isHidden = true
        umbrella.texture = art.umbrella
        umbrella.zPosition = 12
        umbrella.isHidden = true
        gustArrow.texture = art.arrow
        gustArrow.zPosition = 15
        gustArrow.isHidden = true
        [pofuduk, shield, umbrella, gustArrow].forEach { world.addChild($0) }

        for _ in 0..<6 {
            let streak = SKSpriteNode(texture: art.streak)
            streak.zPosition = 4
            streak.isHidden = true
            world.addChild(streak)
            gustStreaks.append(streak)
        }
        for _ in 0..<16 {
            let spark = SKSpriteNode(texture: art.spark)
            spark.zPosition = 20
            spark.isHidden = true
            world.addChild(spark)
            sparks.append(spark)
        }
        for _ in 0..<4 {
            let label = SKLabelNode()
            label.fontName = "AvenirNext-Heavy"
            label.fontSize = 22
            label.fontColor = UIColor(red: 0.36, green: 0.22, blue: 0.62, alpha: 1)
            label.zPosition = 21
            label.isHidden = true
            world.addChild(label)
            labels.append(label)
        }
        render(0)
    }

    // MARK: - Every frame

    private func render(_ seconds: TimeInterval) {
        guard let model, let art, size.width > 10, size.height > 10 else { return }
        let layout = WeatherAdventureLayout(width: size.width, height: size.height)
        let engine = model.engine
        let isStill = model.stage == .paused
        if !isStill { clock += seconds }

        // After the end the sky is empty: a warning or a lump of ice frozen behind the result says nothing.
        let isOver = model.stage == .victory || model.stage == .gameOver
        renderSky(layout, seconds: isStill || reducesMotion ? 0 : seconds, level: engine?.level ?? .easy)
        renderPofuduk(layout, engine: engine, model: model, art: art)
        renderObjects(layout, engine: isOver ? nil : engine, art: art)
        renderGust(layout, engine: isOver ? nil : engine)
    }

    private func renderSky(_ layout: WeatherAdventureLayout, seconds: TimeInterval, level: WeatherAdventureLevel) {
        backdrop.size = size
        backdrop.position = CGPoint(x: size.width / 2, y: size.height / 2)
        let hurry = 1 + Double(level.rawValue) * 0.8
        for index in skyClouds.indices {
            var cloud = skyClouds[index]
            cloud.y += cloud.speed * hurry * seconds
            if cloud.y > 1.15 { cloud.y = -0.15 }
            skyClouds[index] = cloud
            let width = size.width * cloud.size
            cloud.node.size = CGSize(width: width, height: width * 0.57)
            cloud.node.position = CGPoint(x: size.width * cloud.x, y: layout.y(fraction: cloud.y))
        }
    }

    private func renderPofuduk(_ layout: WeatherAdventureLayout, engine: WeatherAdventureEngine?,
                               model: WeatherAdventureViewModel, art: WeatherAdventureArt) {
        let line = engine?.configuration.playerLine ?? model.playerLine
        let position = engine?.playerX ?? 1
        let side = layout.points(lanes: WeatherAdventureArt.pofudukSize)
        let state = model.characterState
        let bob = reducesMotion ? 0 : sin(clock * (state == .ready || state == .victory ? 7 : 3)) * 4
        pofuduk.texture = art.pofuduk(state, speaking: model.isSpeaking, time: clock)
        pofuduk.size = CGSize(width: side, height: side)
        pofuduk.position = CGPoint(x: layout.x(lane: position), y: layout.y(fraction: line) + bob)
        // Leans into the lane he is sliding to.
        let lean = Double(engine?.lane ?? 1) - position
        pofuduk.zRotation = reducesMotion ? 0 : CGFloat(-lean * 0.3)
        let protected = model.stage == .playing && (engine?.isInvulnerable ?? false)
        pofuduk.alpha = protected ? (reducesMotion || Int(clock * 10) % 2 == 0 ? 0.55 : 1) : 1

        let hasShield = engine?.hasShield ?? false
        shield.isHidden = !hasShield
        umbrella.isHidden = !hasShield
        if hasShield {
            shield.size = CGSize(width: side, height: side)
            shield.position = pofuduk.position
            umbrella.size = CGSize(width: side * 0.7, height: side * 0.7)
            umbrella.position = CGPoint(x: pofuduk.position.x + side * 0.22, y: pofuduk.position.y + side * 0.36)
        }
    }

    private func renderObjects(_ layout: WeatherAdventureLayout, engine: WeatherAdventureEngine?, art: WeatherAdventureArt) {
        var seen: Set<Int> = []
        if let engine {
            let time = engine.elapsed
            let line = engine.configuration.playerLine
            for object in engine.visibleObjects {
                seen.insert(object.id)
                if object.kind == .lightning {
                    render(strike: object, at: time, layout: layout, line: line,
                           lasting: engine.configuration.lightningStrike, art: art)
                    continue
                }
                let node = flying[object.id] ?? sprite(for: object, art: art)
                // Sprites are reused, so the anchor is set for every kind: it stays in the middle of what can hit.
                let tail = object.kind == .hail ? WeatherAdventureArt.hailTail : 0
                node.size = CGSize(width: layout.points(lanes: object.size.width),
                                   height: layout.points(lanes: object.size.height) * (1 + tail))
                node.anchorPoint = CGPoint(x: 0.5, y: 0.5 / (1 + tail))
                node.position = CGPoint(x: layout.x(lane: object.x(at: time, playerLine: line)),
                                        y: layout.y(fraction: object.y(at: time, playerLine: line)))
                node.zRotation = reducesMotion ? 0 : spin(of: object, at: time)
            }
        }
        for id in flying.keys.filter({ !seen.contains($0) }) { recycle(sprite: id) }
        for id in strikes.keys.filter({ !seen.contains($0) }) { recycle(strike: id) }
    }

    private func spin(of object: WeatherAdventureObject, at time: TimeInterval) -> CGFloat {
        switch object.kind {
        case .ice: return CGFloat((time - object.arrival) * 2.4)
        case .sun: return CGFloat((time - object.arrival) * 0.9)
        case .star: return CGFloat(sin((time - object.arrival) * 4) * 0.2)
        default: return 0
        }
    }

    private func sprite(for object: WeatherAdventureObject, art: WeatherAdventureArt) -> SKSpriteNode {
        let node = spareSprites.popLast() ?? SKSpriteNode()
        node.texture = art.texture(for: object.kind)
        node.zPosition = object.kind.isHazard ? 8 : 6
        node.zRotation = 0
        world.addChild(node)
        flying[object.id] = node
        return node
    }

    private func recycle(sprite id: Int) {
        guard let node = flying.removeValue(forKey: id) else { return }
        node.removeFromParent()
        spareSprites.append(node)
    }

    private func render(strike object: WeatherAdventureObject, at time: TimeInterval, layout: WeatherAdventureLayout,
                        line: Double, lasting: TimeInterval, art: WeatherAdventureArt) {
        let strike: Strike
        if let existing = strikes[object.id] {
            strike = existing
        } else {
            strike = spareStrikes.popLast() ?? Strike(art: art)
            world.addChild(strike.node)
            strikes[object.id] = strike
        }
        let laneWidth = layout.laneWidth
        let height = layout.height
        let target = layout.y(fraction: line)
        strike.node.position = CGPoint(x: layout.x(lane: Double(object.lane)), y: 0)
        strike.lane.size = CGSize(width: laneWidth - 6, height: height)
        strike.lane.position = CGPoint(x: 0, y: height / 2)
        strike.marker.setScale(1)     // the size is set unscaled, then the pulse scales it
        strike.marker.size = CGSize(width: laneWidth * 0.5, height: laneWidth * 0.47)
        strike.marker.position = CGPoint(x: 0, y: height - laneWidth * 0.45)
        strike.bolt.size = CGSize(width: laneWidth * 0.55, height: height - target)
        strike.bolt.position = CGPoint(x: 0, y: target + (height - target) / 2)

        let isWarning = time < object.arrival
        strike.marker.isHidden = !isWarning
        strike.bolt.isHidden = isWarning
        if isWarning {
            let pulse = reducesMotion ? 0.5 : (sin(time * 14) + 1) / 2
            strike.lane.alpha = CGFloat(0.16 + 0.22 * pulse)
            strike.marker.setScale(CGFloat(1 + 0.1 * pulse))
        } else {
            let fade = max(0, 1 - max(0, time - object.arrival - lasting) / 0.15)
            strike.lane.alpha = CGFloat(0.5 * fade)
            strike.bolt.alpha = CGFloat(fade)
        }
    }

    private func recycle(strike id: Int) {
        guard let strike = strikes.removeValue(forKey: id) else { return }
        strike.node.removeFromParent()
        spareStrikes.append(strike)
    }

    private func renderGust(_ layout: WeatherAdventureLayout, engine: WeatherAdventureEngine?) {
        let gust = engine.flatMap { engine in
            engine.winds.first {
                engine.elapsed >= $0.time - engine.configuration.windWarning && engine.elapsed <= $0.time + 0.45
            }
        }
        gustArrow.isHidden = gust == nil
        gustStreaks.forEach { $0.isHidden = gust == nil }
        guard let gust else { return }
        let width = layout.width
        for (index, streak) in gustStreaks.enumerated() {
            let phase = reducesMotion ? 0.5 : (clock * 0.9 + Double(index) * 0.17).truncatingRemainder(dividingBy: 1)
            let along = phase * (width + 90) - 45
            streak.xScale = 1
            streak.size = CGSize(width: 90, height: 8)
            streak.xScale = CGFloat(gust.direction)      // mirrored when blowing to the left
            streak.position = CGPoint(x: gust.direction > 0 ? along : width - along,
                                      y: layout.y(fraction: 0.2 + 0.11 * Double(index)))
        }
        gustArrow.xScale = 1
        gustArrow.size = CGSize(width: layout.points(lanes: 0.42), height: layout.points(lanes: 0.31))
        gustArrow.xScale = CGFloat(gust.direction)
        gustArrow.position = CGPoint(x: width / 2, y: layout.y(fraction: 0.62))
    }

    // MARK: - Effects

    func show(_ events: [WeatherAdventureEvent]) {
        for event in events {
            switch event {
            case .collected(let kind, let points, _):
                float("+\(points)")
                burst(color: kind == .sun ? .orange : .yellow, count: 7)
            case .shieldGained:
                burst(color: .white, count: 8)
            case .shieldUsed:
                burst(color: UIColor(red: 0.55, green: 0.75, blue: 1, alpha: 1), count: 14)
            case .damaged:
                hurt()
            default:
                break
            }
        }
    }

    private func float(_ text: String) {
        guard !labels.isEmpty else { return }
        let label = labels[nextLabel % labels.count]
        nextLabel += 1
        label.removeAllActions()
        label.text = text
        label.alpha = 1
        label.isHidden = false
        label.position = CGPoint(x: pofuduk.position.x, y: pofuduk.position.y + pofuduk.size.height * 0.45)
        let rise = SKAction.moveBy(x: 0, y: reducesMotion ? 0 : 46, duration: 0.6)
        label.run(.sequence([.group([rise, .fadeOut(withDuration: 0.6)]), .hide()]))
    }

    private func burst(color: UIColor, count: Int) {
        guard !sparks.isEmpty else { return }
        let number = reducesMotion ? 3 : count
        for index in 0..<number {
            let spark = sparks[nextSpark % sparks.count]
            nextSpark += 1
            spark.removeAllActions()
            spark.isHidden = false
            spark.alpha = 1
            spark.size = CGSize(width: 18, height: 18)
            spark.color = color
            spark.colorBlendFactor = 0.85
            spark.position = pofuduk.position
            let angle = Double(index) / Double(number) * 2 * .pi
            let reach = pofuduk.size.width * 0.55
            let move = SKAction.moveBy(x: cos(angle) * reach, y: sin(angle) * reach, duration: reducesMotion ? 0 : 0.45)
            spark.run(.sequence([move, .fadeOut(withDuration: 0.2), .hide()]))
        }
    }

    private func hurt() {
        pofuduk.removeAllActions()
        pofuduk.color = UIColor(red: 1, green: 0.35, blue: 0.4, alpha: 1)
        pofuduk.run(.sequence([.colorize(withColorBlendFactor: 0.65, duration: 0.05),
                               .colorize(withColorBlendFactor: 0, duration: 0.4)]))
        guard !reducesMotion else { return }
        world.removeAllActions()
        world.position = .zero
        world.run(.sequence([.moveBy(x: -9, y: 0, duration: 0.05), .moveBy(x: 17, y: 0, duration: 0.08),
                             .moveBy(x: -12, y: 0, duration: 0.07), .move(to: .zero, duration: 0.06)]))
    }

    /// The warning in a lane and the bolt that follows it.
    @MainActor
    private struct Strike {
        let node: SKNode
        let lane: SKSpriteNode
        let marker: SKSpriteNode
        let bolt: SKSpriteNode

        init(art: WeatherAdventureArt) {
            node = SKNode()
            lane = SKSpriteNode(color: UIColor(red: 1, green: 0.8, blue: 0.1, alpha: 1), size: .zero)
            marker = SKSpriteNode(texture: art.warning)
            bolt = SKSpriteNode(texture: art.bolt)
            lane.zPosition = 1
            marker.zPosition = 14
            bolt.zPosition = 13
            [lane, marker, bolt].forEach { node.addChild($0) }
        }
    }
}
