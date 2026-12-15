import Foundation
import PlateKit
import RecognitionPipeline

public struct RunResult: Codable, Sendable {
    public var video: String
    public var detector: String
    public var stride: Int
    public var reads: [FrameRead]
    public var framesProcessed: Int
    /// Mean plate-shaped regions found per frame, before reading.
    public var regionsPerFrame: Double
    public var msPerFrame: Double
    public var frameWidth: Int
    public var frameHeight: Int
}

public enum Runner {
    /// Builds the detector named on the command line: "rect", "text" or "model".
    public static func detector(named name: String, config: PlateConfig, tile: CGSize?, model: URL?, confidence: Float) async throws -> (any RegionDetector, String) {
        switch name {
        case "text":
            return (TextFirstRegionDetector(config: config, tileSize: tile ?? CGSize(width: 1280, height: 720)), TextFirstRegionDetector.identifier)
        case "model":
            guard let model else { throw BenchError("--detector model needs --model <path>") }
            let base = try await ModelRegionDetector(modelURL: model, minimumConfidence: confidence)
            return (TiledRegionDetector(base: base, tileSize: tile ?? CGSize(width: 608, height: 608)), ModelRegionDetector.identifier)
        default:
            let base = RectangleRegionDetector(config: config)
            return (tile.map { TiledRegionDetector(base: base, tileSize: $0) } ?? base, RectangleRegionDetector.identifier)
        }
    }

    /// Runs detection then reading on every `stride`-th frame. No tracking, no voting.
    public static func run(video: URL, stride: Int, config: PlateConfig, detector: any RegionDetector, detectorName: String) async throws -> RunResult {
        let recognizer = PlateTextRecognizer(config: config)
        var reads: [FrameRead] = []
        var frames = 0, regions = 0
        var size = CGSize.zero
        let clock = ContinuousClock()
        var elapsed = Duration.zero

        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            let started = clock.now
            let found = try await detector.detect(in: frame)
            for region in found {
                if let read = try await recognizer.recognize(region, in: frame) {
                    reads.append(FrameRead(time: frame.time, text: read.text, confidence: read.confidence))
                }
            }
            elapsed += clock.now - started
            frames += 1
            regions += found.count
            size = frame.size
        }
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        return RunResult(
            video: video.lastPathComponent,
            detector: detectorName,
            stride: stride,
            reads: reads,
            framesProcessed: frames,
            regionsPerFrame: frames == 0 ? 0 : Double(regions) / Double(frames),
            msPerFrame: frames == 0 ? 0 : seconds * 1000 / Double(frames),
            frameWidth: Int(size.width),
            frameHeight: Int(size.height)
        )
    }
}

public struct BenchError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}
