import CoreGraphics
import Foundation
import PlateKit
import Testing
import TestSupport
@testable import BenchCore

@Suite struct EndToEndTests {
    @Test func runnerReadsPlateFromVideoAndIgnoresSign() async throws {
        let scene = SyntheticScene(size: CGSize(width: 1280, height: 720), items: [
            .init(kind: .sign(lines: ["EXIT 25"]), quad: SyntheticScene.frontal(center: CGPoint(x: 0.3, y: 0.2), pixelWidth: 360, aspect: 4, in: CGSize(width: 1280, height: 720))),
            .init(kind: .plate(text: "7ABC123", stateName: nil), quad: SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: 220, in: CGSize(width: 1280, height: 720))),
        ])
        let frame = scene.render()
        let url = try await VideoWriter.write(frames: Array(repeating: frame, count: 30))
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await Runner.run(video: url, stride: 5, config: .initial, detector: RectangleRegionDetector(), detectorName: "rect")
        #expect(result.framesProcessed == 6)
        #expect(Set(result.reads.map(\.text)) == ["7ABC123"])
        #expect(result.frameWidth == 1280)

        let truth = GroundTruth(video: "x", condition: "day-highway", plates: [.init(text: "7ABC123", start: 0, end: 1, readability: .clear)])
        let score = Scoring.score(reads: result.reads, truth: truth, minFrames: 3)
        #expect(score.clearReadStable == 1 && score.wrongCandidates == 0)
    }
}
