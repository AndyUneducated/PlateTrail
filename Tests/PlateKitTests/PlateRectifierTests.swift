import CoreGraphics
import Foundation
import RecognitionPipeline
import Testing
import TestSupport
@testable import PlateKit

/// Returns the upright box around a known plate, the way a trained detector would.
private struct BoxDetector: RegionDetector {
    let box: CGRect
    func detect(in frame: Frame) async throws -> [Region] { [Region(quad: Quad(rect: box), confidence: 0.9)] }
}

@Suite struct PlateRectifierTests {
    let size = CGSize(width: 1920, height: 1080)

    /// A plate turned by `degrees` and seen from the side by `foreshortening`.
    func tilted(degrees: Double, foreshortening: CGFloat, width: CGFloat = 300) -> Quad {
        let level = SyntheticScene.skewed(SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: width), foreshortening: foreshortening)
        let c = level.center, angle = degrees * .pi / 180
        func turn(_ p: CGPoint) -> CGPoint {
            // Rotate in pixels, since the frame is not square.
            let x = (p.x - c.x) * size.width, y = (p.y - c.y) * size.height
            return CGPoint(x: c.x + (x * cos(angle) - y * sin(angle)) / size.width, y: c.y + (x * sin(angle) + y * cos(angle)) / size.height)
        }
        return Quad(topLeft: turn(level.topLeft), topRight: turn(level.topRight), bottomRight: turn(level.bottomRight), bottomLeft: turn(level.bottomLeft))
    }

    func frame(_ plate: Quad, text: String = "7ABC123") -> Frame {
        Frame(pixelBuffer: SyntheticScene(items: [.init(kind: .plate(text: text, stateName: "NEVADA"), quad: plate)]).render(), time: 0)
    }

    func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot((a.x - b.x) * size.width, (a.y - b.y) * size.height) }

    @Test(arguments: [(0.0, 0.0), (10.0, 0.0), (-14.0, 0.0), (0.0, 0.3), (12.0, 0.25), (-9.0, 0.35)])
    func findsTheCornersOfATiltedPlate(degrees: Double, foreshortening: Double) async throws {
        let plate = tilted(degrees: degrees, foreshortening: CGFloat(foreshortening))
        let found = try #require(try await PlateRectifier().corners(of: Region(quad: Quad(rect: plate.boundingBox), confidence: 1), in: frame(plate)),
                                 "no rectangle found for tilt \(degrees), side view \(foreshortening)")
        for (a, b) in zip(found.corners, plate.corners) {
            #expect(distance(a, b) < 10, "a corner is \(Int(distance(a, b))) px off at tilt \(degrees), side view \(foreshortening)")
        }
    }

    @Test func aTiltedPlateReadsOnceItsCornersAreKnown() async throws {
        let plate = tilted(degrees: 14, foreshortening: 0.3)
        let frame = frame(plate)
        let recognizer = PlateTextRecognizer(config: .forModel)
        let detector = RectifyingRegionDetector(base: BoxDetector(box: plate.boundingBox))
        let region = try #require(try await detector.detect(in: frame).first)
        #expect(try await recognizer.recognize(region, in: frame)?.text == "7ABC123")
    }

    @Test func whenNoRectangleIsFoundTheBoxIsKeptAsItIs() async throws {
        // Lettering with no panel around it: there are no corners to find.
        let quad = SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: 400, aspect: 6)
        let frame = Frame(pixelBuffer: SyntheticScene(items: [.init(kind: .bodyText("AB12345"), quad: quad)]).render(), time: 0)
        let box = quad.boundingBox
        let regions = try await RectifyingRegionDetector(base: BoxDetector(box: box)).detect(in: frame)
        #expect(regions.first?.quad == Quad(rect: box))
    }

    @Test func aSmallRectangleInsideTheBoxIsNotMistakenForThePlate() async throws {
        // The detector's box is clearly larger than the plate inside it: the plate covers too little of the box to be trusted,
        // and the panel it is mounted on covers too much.
        let plate = tilted(degrees: 0, foreshortening: 0, width: 120)
        let box = plate.boundingBox.insetBy(dx: -plate.boundingBox.width * 0.3, dy: -plate.boundingBox.height * 0.3)
        #expect(try await PlateRectifier().corners(of: Region(quad: Quad(rect: box), confidence: 1), in: frame(plate)) == nil)
    }

    @Test func aBoxAtTheFrameEdgeDoesNotCrash() async throws {
        let plate = tilted(degrees: 0, foreshortening: 0)
        _ = try await PlateRectifier().corners(of: Region(quad: Quad(rect: CGRect(x: 0.97, y: 0.97, width: 0.03, height: 0.03)), confidence: 1), in: frame(plate))
        _ = try await PlateRectifier().corners(of: Region(quad: Quad(rect: CGRect(x: 0, y: 0, width: 0.004, height: 0.004)), confidence: 1), in: frame(plate))
    }
}
