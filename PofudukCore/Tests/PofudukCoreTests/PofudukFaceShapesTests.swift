import XCTest
@testable import PofudukCore

final class PofudukFaceShapesTests: XCTestCase {
    private typealias Face = PofudukFaceShapes

    private var allPieces: [(name: String, mesh: CloudMesh, anchor: Face.Point)] {
        let glasses = Face.sunglasses()
        var pieces: [(String, CloudMesh, Face.Point)] = [
            ("brows", Face.brows(), Face.browCentre),
            ("cheeks", Face.cheeks(rx: 14.5, ry: 9, lift: 0.008), Face.mouthCentre),
            ("lenses", glasses.lenses, Face.glassesCentre),
            ("bridge", glasses.bridge, Face.glassesCentre),
            ("lens glints", glasses.glints, Face.glassesCentre)
        ]
        for centre in Face.eyeCentres {
            pieces.append(("eye", Face.eye(centre), centre))
            pieces.append(("wide eye", Face.eye(centre, size: 1.18), centre))
            pieces.append(("shut eye", Face.eye(centre, open: 0.12), centre))
            pieces.append(("eye glints", Face.glints(centre), centre))
            pieces.append(("happy eye", Face.happyEye(centre), centre))
        }
        let mouths: [Face.Mouth] = [.smile, .frown, .flat, .oh, .bigSmile, .talking(0), .talking(3)]
        for mouth in mouths {
            pieces.append(("lips \(mouth)", Face.lips(mouth), Face.mouthCentre))
            if let tongue = Face.tongue(mouth) { pieces.append(("tongue \(mouth)", tongue, Face.mouthCentre)) }
        }
        return pieces.map { (name: $0.0, mesh: $0.1, anchor: $0.2) }
    }

    func testEveryPieceFacesTheCameraInFrontOfTheBody() {
        for piece in allPieces {
            XCTAssertGreaterThan(piece.mesh.triangleCount, 0, piece.name)
            XCTAssertTrue(piece.mesh.windingMatchesNormals, piece.name)
            let origin = Face.surface(piece.anchor)
            for position in piece.mesh.positions {
                let world = position + origin
                guard let skin = PofudukCloudShape.frontZ(x: world.x, y: world.y) else {
                    return XCTFail("\(piece.name) hangs off the body")
                }
                XCTAssertGreaterThan(world.z, skin + 0.004, piece.name)
            }
        }
    }

    func testTheGlintsStayOnTopOfTheEyeHoweverHeLooks() {
        for centre in Face.eyeCentres {
            let origin = Face.surface(centre)
            let glints = Face.glints(centre)
            for open: Float in [0.75, 1] {
                for lookX: Float in [-1, 0, 1] {
                    for lookY: Float in [-1, 0, 1] {
                        let shift = Face.glintShift(lookX: lookX, lookY: lookY, open: open)
                        for position in glints.positions {
                            let world = origin + shift + SkyVec3(position.x, position.y * open, position.z)
                            let skin = PofudukCloudShape.frontZ(x: world.x, y: world.y) ?? 0
                            XCTAssertGreaterThan(world.z, skin + 0.008, "open \(open), look \(lookX) \(lookY)")
                        }
                    }
                }
            }
        }
    }

    func testTheClipsWearTheFlatFaces() {
        func pose(_ clip: PofudukAnimation) -> PofudukPose { PofudukPoseSampler.pose(clip, at: 0.1) }
        XCTAssertEqual(Face.mouth(for: pose(.idle)), .smile)
        XCTAssertFalse(Face.hasHappyEyes(pose(.idle)))
        XCTAssertEqual(Face.mouth(for: pose(.excited)), .bigSmile)
        XCTAssertTrue(Face.hasHappyEyes(pose(.excited)))
        XCTAssertEqual(Face.mouth(for: pose(.happy)), .bigSmile)
        XCTAssertTrue(Face.hasHappyEyes(pose(.happy)))
        XCTAssertEqual(Face.mouth(for: pose(.sad)), .frown)
        XCTAssertTrue(Face.hasWorriedBrows(pose(.sad)))
        XCTAssertEqual(Face.mouth(for: pose(.surprised)), .oh)
        XCTAssertTrue(Face.hasWideEyes(pose(.surprised)))
        XCTAssertEqual(Face.mouth(for: pose(.thinking)), .flat)
    }

    func testTalkingOpensTheMouthWithTheVoice() {
        let loud = PofudukPoseSampler.pose(.talking, at: 0, speechEnergy: 1)
        let soft = PofudukPoseSampler.pose(.talking, at: 0, speechEnergy: 0.4)
        XCTAssertEqual(Face.mouth(for: loud), .talking(3))
        XCTAssertEqual(Face.mouth(for: soft), .talking(1))
    }
}
