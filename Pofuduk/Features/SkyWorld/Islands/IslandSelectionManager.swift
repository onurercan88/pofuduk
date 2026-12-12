import Foundation
import Observation
import PofudukCore

/// Where the camera should be. Asked for by the view model, carried out by the scene.
enum SkyCameraTarget: Equatable {
    case arrival, character, overview, island(SkyIsland)

    var shot: SkyCameraShot {
        switch self {
        case .arrival: return SkyCameraPlan.arrival
        case .character: return SkyCameraPlan.character
        case .overview: return SkyCameraPlan.overview
        case .island(let island): return SkyCameraPlan.shot(focusing: island)
        }
    }
}

/// Which island is chosen (from a tap on it in 3D or from the list) and where the camera has been asked to go.
@MainActor
@Observable
final class IslandSelectionManager {
    private(set) var selected: SkyIsland?
    private(set) var cameraTarget: SkyCameraTarget = .arrival
    /// Grows with every request, so asking for the same place twice still moves the camera.
    private(set) var cameraRequest = 0

    func select(_ island: SkyIsland) {
        selected = island
        move(to: .island(island))
    }

    func deselect() {
        selected = nil
        move(to: .overview)
    }

    func move(to target: SkyCameraTarget) {
        cameraTarget = target
        cameraRequest += 1
    }
}
