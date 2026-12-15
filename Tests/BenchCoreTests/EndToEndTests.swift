import CoreGraphics
import CoreVideo
import RecognitionPipeline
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

@Suite struct PipelineVideoTests {
    static let size = CGSize(width: 1280, height: 720)

    /// A plate drifting across the road with two road signs in view the whole time.
    static func movingPlateVideo(text: String, frames: Int, blur: Double = 0) async throws -> URL {
        let buffers = (0..<frames).map { index -> CVPixelBuffer in
            let x = 0.3 + 0.3 * Double(index) / Double(frames)
            return SyntheticScene(size: size, items: [
                .init(kind: .sign(lines: ["EXIT 25"]), quad: SyntheticScene.frontal(center: CGPoint(x: 0.25, y: 0.18), pixelWidth: 360, aspect: 4, in: size)),
                .init(kind: .sign(lines: ["NEXT", "EXIT 4", "2 MI"]), quad: SyntheticScene.frontal(center: CGPoint(x: 0.78, y: 0.2), pixelWidth: 260, aspect: 2, in: size)),
                .init(kind: .plate(text: text, stateName: "NEVADA"), quad: SyntheticScene.frontal(center: CGPoint(x: x, y: 0.6), pixelWidth: 200, in: size)),
            ], blurRadius: blur).render()
        }
        return try await VideoWriter.write(frames: buffers)
    }

    @Test func aMovingPlateIsConfirmedExactlyOnceAndSignsNever() async throws {
        let url = try await Self.movingPlateVideo(text: "7ABC123", frames: 45)
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await Runner.runPipeline(video: url, stride: 1, config: .initial, detector: RectangleRegionDetector(), detectorName: "rect")
        #expect(result.confirmations.map(\.text) == ["7ABC123"])
        #expect((result.confirmations.first?.confidence ?? 0) > 0.8)
        // It takes five agreeing frames, so the confirmation cannot come before the fifth.
        #expect((result.confirmations.first?.time ?? 0) >= 4.0 / 30 - 0.001)
    }

    @Test func aPlateSeenForOnlyThreeFramesIsNotRecorded() async throws {
        let url = try await Self.movingPlateVideo(text: "7ABC123", frames: 3)
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await Runner.runPipeline(video: url, stride: 1, config: .initial, detector: RectangleRegionDetector(), detectorName: "rect")
        #expect(result.confirmations.isEmpty)
    }

    @Test func aHeavilyBlurredPlateIsNotRecordedWrongly() async throws {
        let url = try await Self.movingPlateVideo(text: "7ABC123", frames: 30, blur: 7)
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await Runner.runPipeline(video: url, stride: 1, config: .initial, detector: RectangleRegionDetector(), detectorName: "rect")
        // Missing it is acceptable. Recording anything other than the true text is not.
        #expect(result.confirmations.allSatisfy { $0.text == "7ABC123" })
    }
}
