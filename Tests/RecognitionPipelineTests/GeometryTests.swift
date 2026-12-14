import CoreGraphics
import Testing
@testable import RecognitionPipeline

@Suite struct GeometryTests {
    let unit = Quad(rect: CGRect(x: 0, y: 0, width: 1, height: 1))

    @Test func aspectRatioIsMeasuredInPixels() {
        #expect(abs(unit.aspectRatio(imageSize: CGSize(width: 200, height: 100)) - 2) < 1e-9)
    }

    @Test func areaIsInPixels() {
        let half = Quad(rect: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        #expect(abs(half.area(imageSize: CGSize(width: 100, height: 100)) - 2500) < 1e-6)
    }

    @Test func containsInnerQuadAndRejectsOverflow() {
        let outer = Quad(rect: CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4))
        #expect(outer.contains(Quad(rect: CGRect(x: 0.3, y: 0.3, width: 0.1, height: 0.1))))
        #expect(!outer.contains(Quad(rect: CGRect(x: 0.5, y: 0.3, width: 0.2, height: 0.1))))
        #expect(outer.contains(Quad(rect: CGRect(x: 0.19, y: 0.3, width: 0.1, height: 0.1)), tolerance: 0.1))
    }

    @Test func insideImageCheck() {
        #expect(unit.isInsideImage())
        #expect(!Quad(rect: CGRect(x: 0.9, y: 0.4, width: 0.2, height: 0.1)).isInsideImage())
    }

    @Test func iouOfIdenticalAndDisjoint() {
        let a = Quad(rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.1))
        #expect(abs(a.boundingBoxIoU(a) - 1) < 1e-9)
        #expect(a.boundingBoxIoU(Quad(rect: CGRect(x: 0.6, y: 0.6, width: 0.2, height: 0.1))) == 0)
    }
}
