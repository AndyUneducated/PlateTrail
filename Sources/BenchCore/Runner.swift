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
    /// Runs detection then reading on every `stride`-th frame. No tracking, no voting.
    public static func run(video: URL, stride: Int, config: PlateConfig, textFirst: Bool = false) async throws -> RunResult {
        let detector: any RegionDetector = textFirst ? TextFirstRegionDetector(config: config) : RectangleRegionDetector(config: config)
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
            detector: textFirst ? TextFirstRegionDetector.identifier : RectangleRegionDetector.identifier,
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
