import Combine
import RealityKit
import UIKit
import simd
import PofudukCore

/// The 3D Sky World: sky, the square with Pofuduk, five floating islands joined by rainbow bridges, drifting clouds.
/// Everything is built once from simple shapes; per frame only transforms change (no entities are created while it
/// runs, so there is nothing to pool in the world itself). Rules and numbers come from the core; this class only
/// draws them.
@MainActor
final class SkyWorldScene {
    let arView: ARView
    let character = Pofuduk3DCharacter()
    let animations: CharacterAnimationController
    let camera = SkyWorldCameraController(start: SkyCameraPlan.arrival)

    /// Called with the island that was tapped, or with nil for Pofuduk himself.
    var onTap: ((SkyIsland?) -> Void)?
    /// 0 ... 1 (low power / low quality draws fewer moving things).
    var effectDensity: Float = 1 { didSet { applyDensity() } }
    var reducesMotion = false {
        didSet { animations.intensity = reducesMotion ? 0.35 : 1 }
    }

    private let anchor = AnchorEntity(world: .zero)
    private let cameraEntity = PerspectiveCamera()
    private var islands: [SkyIsland: Entity] = [:]
    private var clouds: [Entity] = []
    private var highlighted: SkyIsland?
    private let tapTarget = SkyTapTarget()
    private var subscription: Cancellable?
    private var lastTime: TimeInterval?
    private var time: TimeInterval = 0

    init() {
        arView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        animations = CharacterAnimationController(character: character, animation: .idle)
        arView.environment.background = .color(SkyWorldPalette.skyTop)
        arView.renderOptions.insert(.disableMotionBlur)
        arView.renderOptions.insert(.disableDepthOfField)
        arView.renderOptions.insert(.disableHDR)
        arView.isAccessibilityElement = false
        arView.accessibilityElementsHidden = true
        buildScene()
        tapTarget.onTap = { [weak self] point in self?.handleTap(at: point) }
        arView.addGestureRecognizer(UITapGestureRecognizer(target: tapTarget, action: #selector(SkyTapTarget.handle(_:))))
        applyShot(camera.shot)
        subscription = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            let delta = event.deltaTime
            MainActor.assumeIsolated { self?.update(deltaTime: delta) }
        }
    }

    /// Stops the per-frame work (the world is closed or covered).
    func stop() {
        subscription?.cancel()
        subscription = nil
    }

    // MARK: Building

    private func buildScene() {
        arView.scene.addAnchor(anchor)
        anchor.addChild(cameraEntity)
        cameraEntity.camera.near = 0.1
        cameraEntity.camera.far = 80

        let sun = DirectionalLight()
        sun.light.intensity = 3200
        sun.look(at: .zero, from: SIMD3<Float>(3, 8, 6), relativeTo: nil)
        anchor.addChild(sun)
        let fill = DirectionalLight()
        fill.light.intensity = 1400
        fill.look(at: .zero, from: SIMD3<Float>(-4, 2, 7), relativeTo: nil)
        anchor.addChild(fill)

        // The square: a soft white platform with a pink rim and a rocky underside.
        let square = Entity()
        square.name = "square"
        square.addChild(SkyWorldEntityFactory.sphere(SkyWorldPalette.cloudWhite, radius: SkyWorldLayout.squareRadius,
                                                     stretch: SIMD3<Float>(1, 0.2, 1)))
        square.addChild(SkyWorldEntityFactory.sphere(SkyWorldPalette.cloudPink, radius: SkyWorldLayout.squareRadius * 1.04,
                                                     at: SIMD3<Float>(0, -0.03, 0), stretch: SIMD3<Float>(1, 0.1, 1)))
        let rock = SkyWorldEntityFactory.cone(SkyWorldPalette.rock, radius: SkyWorldLayout.squareRadius * 0.85, height: 1.0,
                                              at: SIMD3<Float>(0, -0.15, 0))
        rock.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(1, 0, 0))
        square.addChild(rock)
        anchor.addChild(square)

        character.root.scale = SIMD3<Float>(repeating: 1.5)
        character.root.position = SIMD3<Float>(0, 1.0, 0)
        character.root.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.75)]))
        anchor.addChild(character.root)

        for placement in SkyWorldLayout.placements {
            let island = SkyWorldEntityFactory.island(placement.island, radius: placement.radius)
            island.position = placement.position.simd
            island.components.set(CollisionComponent(shapes: [.generateSphere(radius: placement.radius * 1.25)]))
            anchor.addChild(island)
            islands[placement.island] = island
        }
        for bridge in SkyWorldLayout.bridges {
            anchor.addChild(SkyWorldEntityFactory.bridge(from: bridge.start.simd, to: bridge.end.simd))
        }

        let colors = [SkyWorldPalette.cloudWhite, SkyWorldPalette.cloudPink, SkyWorldPalette.cloudWhite]
        let spots: [(Float, Float, Float, Float)] = [
            (-4.5, 1.8, -3.0, 1.1), (4.6, 5.2, -7.0, 1.4), (-5.5, 6.5, -9.0, 1.6), (2.5, -2.4, -1.0, 1.0),
            (-1.0, 9.0, -11.0, 1.8), (5.5, 1.0, -5.0, 1.2), (-3.0, -2.0, -4.0, 1.3), (0.5, 4.8, -12.0, 1.7)
        ]
        for (index, spot) in spots.enumerated() {
            let blobs = PofudukCloudShape.backgroundCloudBlobs(seed: index % 3)
            let cloud = SkyWorldEntityFactory.cloud(blobs: blobs, color: colors[index % 3], scale: spot.3, rings: 8, segments: 16)
            cloud.position = SIMD3<Float>(spot.0, spot.1, spot.2)
            anchor.addChild(cloud)
            clouds.append(cloud)
        }
        applyDensity()
    }

    private func applyDensity() {
        let count = max(2, Int((Float(clouds.count) * effectDensity).rounded()))
        for (index, cloud) in clouds.enumerated() { cloud.isEnabled = index < count }
    }

    // MARK: Control

    func setOutfit(_ items: [SkyAccessory]) { character.setOutfit(items) }

    func moveCamera(to target: SkyCameraTarget) {
        camera.move(to: target.shot, reduceMotion: reducesMotion)
        applyShot(camera.shot)
    }

    func highlight(_ island: SkyIsland?) { highlighted = island }

    /// Pofuduk's resting clip and one-off clips.
    func rest(in animation: PofudukAnimation) { animations.rest(in: animation, at: time) }
    func play(_ animation: PofudukAnimation, for seconds: TimeInterval) { animations.play(animation, for: seconds, at: time) }
    func setSpeechEnergy(_ energy: Double) { animations.speechEnergy = energy }

    // MARK: Frame

    private func update(deltaTime: TimeInterval) {
        let dt = min(deltaTime, 0.1)
        time += dt
        applyShot(camera.advance(by: dt))
        animations.update(at: time)

        let motion: Float = reducesMotion ? 0 : 1
        for placement in SkyWorldLayout.placements {
            guard let island = islands[placement.island] else { continue }
            let bob = motion * 0.09 * sin(Float(time) * 0.8 + placement.bobPhase)
            island.position = SIMD3<Float>(placement.position.x, placement.position.y + bob, placement.position.z)
            let wanted: Float = highlighted == placement.island ? 1.1 : 1
            let current = island.scale.x
            island.scale = SIMD3<Float>(repeating: current + (wanted - current) * min(1, Float(dt) * 8))
        }
        for (index, cloud) in clouds.enumerated() where cloud.isEnabled {
            let drift = motion * 0.15 * sin(Float(time) * 0.2 + Float(index))
            cloud.position.x += drift * Float(dt)
        }
    }

    private func applyShot(_ shot: SkyCameraShot) {
        cameraEntity.camera.fieldOfViewInDegrees = shot.fieldOfView
        cameraEntity.look(at: shot.target.simd, from: shot.position.simd, relativeTo: nil)
    }

    // MARK: Taps

    private func handleTap(at point: CGPoint) {
        guard let hit = arView.entity(at: point) else { return }
        var entity: Entity? = hit
        while let current = entity {
            if current.name.hasPrefix("island."), let island = SkyIsland(rawValue: String(current.name.dropFirst("island.".count))) {
                onTap?(island)
                return
            }
            if current.name == "pofuduk" {
                onTap?(nil)
                return
            }
            entity = current.parent
        }
    }
}

/// UIKit wants an Objective-C target for a tap recogniser; the scene keeps this one alive.
@MainActor
final class SkyTapTarget: NSObject {
    var onTap: ((CGPoint) -> Void)?

    @objc func handle(_ recognizer: UITapGestureRecognizer) {
        guard let view = recognizer.view, recognizer.state == .ended else { return }
        onTap?(recognizer.location(in: view))
    }
}
