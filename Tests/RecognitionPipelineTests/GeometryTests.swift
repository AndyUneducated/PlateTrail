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

@Suite struct QuadScalingTests {
    @Test func scalingALevelQuadMatchesInsettingItsBox() {
        let quad = Quad(rect: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.1))
        let grown = quad.scaled(width: 1.2, height: 1.4)
        #expect(abs(grown.boundingBox.width - 0.24) < 1e-9 && abs(grown.boundingBox.height - 0.14) < 1e-9)
        #expect(abs(grown.center.x - 0.5) < 1e-9 && abs(grown.center.y - 0.45) < 1e-9)
        let trimmed = quad.scaled(width: 0.5, height: 1)
        #expect(abs(trimmed.boundingBox.width - 0.1) < 1e-9 && abs(trimmed.boundingBox.height - 0.1) < 1e-9)
    }

    @Test func scalingKeepsATiltedQuadTilted() {
        // A parallelogram leaning to the right.
        let quad = Quad(topLeft: CGPoint(x: 0.42, y: 0.40), topRight: CGPoint(x: 0.62, y: 0.44), bottomRight: CGPoint(x: 0.60, y: 0.54), bottomLeft: CGPoint(x: 0.40, y: 0.50))
        let grown = quad.scaled(width: 1.5, height: 1)
        // The top edge keeps its direction and becomes half as long again; the sides keep their length.
        let before = CGPoint(x: quad.topRight.x - quad.topLeft.x, y: quad.topRight.y - quad.topLeft.y)
        let after = CGPoint(x: grown.topRight.x - grown.topLeft.x, y: grown.topRight.y - grown.topLeft.y)
        #expect(abs(after.x - before.x * 1.5) < 1e-9 && abs(after.y - before.y * 1.5) < 1e-9)
        let side = hypot(quad.bottomLeft.x - quad.topLeft.x, quad.bottomLeft.y - quad.topLeft.y)
        let sideAfter = hypot(grown.bottomLeft.x - grown.topLeft.x, grown.bottomLeft.y - grown.topLeft.y)
        #expect(abs(side - sideAfter) < 1e-9)
        #expect(abs(grown.center.x - quad.center.x) < 1e-9 && abs(grown.center.y - quad.center.y) < 1e-9)
    }

    @Test func scalingByOneChangesNothing() {
        let quad = Quad(topLeft: CGPoint(x: 0.42, y: 0.40), topRight: CGPoint(x: 0.62, y: 0.44), bottomRight: CGPoint(x: 0.60, y: 0.54), bottomLeft: CGPoint(x: 0.40, y: 0.50))
        let same = quad.scaled(width: 1, height: 1)
        for (a, b) in zip(quad.corners, same.corners) { #expect(abs(a.x - b.x) < 1e-12 && abs(a.y - b.y) < 1e-12) }
    }

    @Test func clampingPullsCornersInside() {
        let quad = Quad(rect: CGRect(x: -0.1, y: 0.9, width: 0.3, height: 0.2)).clampedToImage
        #expect(quad.isInsideImage())
    }
}
