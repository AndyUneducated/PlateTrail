import CoreGraphics
import Testing
import TestSupport
@testable import RecognitionPipeline

/// Reports one region covering the middle of whatever it is shown.
private struct CentreDetector: RegionDetector {
    func detect(in frame: Frame) async throws -> [Region] {
        [Region(quad: Quad(rect: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)), confidence: 1)]
    }
}

@Suite struct TiledRegionDetectorTests {
    @Test func tilesCoverTheFrameAndStayInside() {
        let detector = TiledRegionDetector(base: CentreDetector(), tileSize: CGSize(width: 1280, height: 720))
        let size = CGSize(width: 3840, height: 2160)
        let tiles = detector.tiles(for: size)
        #expect(tiles.allSatisfy { CGRect(origin: .zero, size: size).contains($0) })
        #expect(tiles.map(\.minX).min() == 0 && tiles.map(\.maxX).max() == 3840)
        #expect(tiles.map(\.minY).min() == 0 && tiles.map(\.maxY).max() == 2160)
        // Every point is inside some tile.
        for x in stride(from: 0.0, to: 3840, by: 97) {
            for y in stride(from: 0.0, to: 2160, by: 89) {
                #expect(tiles.contains { $0.contains(CGPoint(x: x, y: y)) })
            }
        }
    }

    @Test func frameSmallerThanTileIsOneTile() {
        let detector = TiledRegionDetector(base: CentreDetector(), tileSize: CGSize(width: 1280, height: 720))
        #expect(detector.tiles(for: CGSize(width: 640, height: 480)) == [CGRect(x: 0, y: 0, width: 640, height: 480)])
    }

    @Test func regionOfInterestLimitsTiles() {
        let detector = TiledRegionDetector(base: CentreDetector(), tileSize: CGSize(width: 1280, height: 720),
                                           regionOfInterest: CGRect(x: 0, y: 0.5, width: 1, height: 0.5))
        #expect(detector.tiles(for: CGSize(width: 3840, height: 2160)).allSatisfy { $0.minY >= 1080 })
    }

    @Test func regionsAreMappedBackToFrameCoordinates() async throws {
        let buffer = VideoWriter.solid(width: 2560, height: 720, gray: 90)
        let detector = TiledRegionDetector(base: CentreDetector(), tileSize: CGSize(width: 1280, height: 720), overlap: 0)
        let regions = try await detector.detect(in: Frame(pixelBuffer: buffer, time: 0))
        let centres = regions.map(\.quad.center.x).sorted()
        #expect(centres.count == 2)
        #expect(abs(centres[0] - 0.25) < 0.001 && abs(centres[1] - 0.75) < 0.001)
        #expect(abs(regions[0].quad.center.y - 0.5) < 0.001)
    }
}
