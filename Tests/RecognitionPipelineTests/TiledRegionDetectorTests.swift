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

/// Reports one region wherever the test says, in tile coordinates.
private struct FixedDetector: RegionDetector {
    let rect: CGRect
    func detect(in frame: Frame) async throws -> [Region] { [Region(quad: Quad(rect: rect), confidence: 1)] }
}

/// Reports the size of what it is shown, as one region scaled to it.
private struct SizeProbe: RegionDetector {
    func detect(in frame: Frame) async throws -> [Region] {
        [Region(quad: Quad(rect: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)), confidence: Float(frame.size.width))]
    }
}

@Suite struct TiledRegionDetectorTests {
    @Test func aRegionCutOffByASeamIsDropped() async throws {
        let buffer = VideoWriter.solid(width: 2560, height: 720, gray: 90)
        // Touching the right edge of each tile: in the left tile that is a seam, in the right tile it is the frame's own edge.
        let detector = TiledRegionDetector(base: FixedDetector(rect: CGRect(x: 0.8, y: 0.4, width: 0.2, height: 0.2)), tileSize: CGSize(width: 1280, height: 720), overlap: 0)
        let regions = try await detector.detect(in: Frame(pixelBuffer: buffer, time: 0))
        #expect(regions.count == 1)
        #expect((regions.first?.quad.center.x ?? 0) > 0.9)
    }

    @Test func shrinkingShowsTheBaseASmallerPictureOfMoreOfTheFrame() async throws {
        let buffer = VideoWriter.solid(width: 1920, height: 1080, gray: 90)
        let detector = TiledRegionDetector(base: SizeProbe(), tileSize: CGSize(width: 640, height: 360), overlap: 0, shrink: 3)
        #expect(detector.tiles(for: CGSize(width: 1920, height: 1080)) == [CGRect(x: 0, y: 0, width: 1920, height: 1080)])
        let regions = try await detector.detect(in: Frame(pixelBuffer: buffer, time: 0))
        #expect(regions.count == 1)
        #expect(regions[0].confidence == 640)
        #expect(abs(regions[0].quad.center.x - 0.5) < 0.001)
    }

    @Test func unionReportsTheSameThingOnce() async throws {
        let buffer = VideoWriter.solid(width: 640, height: 360, gray: 90)
        let a = FixedDetector(rect: CGRect(x: 0.40, y: 0.40, width: 0.20, height: 0.10))
        let b = FixedDetector(rect: CGRect(x: 0.41, y: 0.41, width: 0.20, height: 0.10))
        let c = FixedDetector(rect: CGRect(x: 0.05, y: 0.05, width: 0.10, height: 0.05))
        let regions = try await UnionRegionDetector([a, b, c]).detect(in: Frame(pixelBuffer: buffer, time: 0))
        #expect(regions.count == 2)
    }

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
