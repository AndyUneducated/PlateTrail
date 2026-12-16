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
    public static func detector(named name: String, config: PlateConfig, tile: CGSize?, model: URL?, confidence: Float, rectify: Bool = false) async throws -> (any RegionDetector, String) {
        if rectify {
            let (base, label) = try await detector(named: name, config: config, tile: tile, model: model, confidence: confidence)
            return (RectifyingRegionDetector(base: AnyRegionDetector(base)), label + "+corners")
        }
        switch name {
        case "text":
            return (TextFirstRegionDetector(config: config, tileSize: tile ?? CGSize(width: 1280, height: 720)), TextFirstRegionDetector.identifier)
        case "attentive":
            guard let model else { throw BenchError("--detector attentive needs --model <path>") }
            let base = try await ModelRegionDetector(modelURL: model, minimumConfidence: confidence)
            // PLATE_RUN_EVERY=2 tries running the detector on every other frame.
            let every = Int(ProcessInfo.processInfo.environment["PLATE_RUN_EVERY"] ?? "1") ?? 1
            return (base.attentive(runEvery: every), ModelRegionDetector.identifier + "-attentive")
        case "model":
            guard let model else { throw BenchError("--detector model needs --model <path>") }
            let base = try await ModelRegionDetector(modelURL: model, minimumConfidence: confidence)
            // One tile size given: a single full-size pass. None given: the two-scale search the app uses.
            if let tile { return (TiledRegionDetector(base: base, tileSize: tile), ModelRegionDetector.identifier) }
            return (base.searching(), ModelRegionDetector.identifier)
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

/// A plate the full pipeline confirmed, and when.
public struct Confirmation: Codable, Sendable, Equatable {
    public var time: Double
    public var text: String
    public var confidence: Double
    public var readings: Int
}

public struct PipelineRunResult: Codable, Sendable {
    public var video: String
    public var detector: String
    public var confirmations: [Confirmation]
    public var framesProcessed: Int
    public var msPerFrame: Double
    /// Tracks that were seen but never settled.
    public var unsettledTracks: Int
}

extension Runner {
    /// Runs the whole pipeline (detect, track, read, vote) the way the app does, and lists what it would record.
    public static func runPipeline(video: URL, stride: Int, config: PlateConfig, detector: any RegionDetector, detectorName: String, verifier: PlateVerifier? = nil) async throws -> PipelineRunResult {
        let pipeline = Pipeline<AnyRegionDetector, PlateTextRecognizer, PlateVoter, String>(
            detector: AnyRegionDetector(detector), recognizer: PlateTextRecognizer(config: config, verifiedBy: verifier), key: \.text)
        var confirmations: [Confirmation] = []
        var frames = 0, lost = 0, settledTracks = Set<TrackID>()
        let clock = ContinuousClock()
        var elapsed = Duration.zero
        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            let started = clock.now
            for event in try await pipeline.process(frame) {
                switch event {
                case let .confirmed(id, _, plate):
                    settledTracks.insert(id)
                    confirmations.append(Confirmation(time: frame.time, text: plate.text, confidence: plate.confidence, readings: plate.readings))
                case let .recorded(id, _, _): settledTracks.insert(id)
                case let .lost(id): if !settledTracks.contains(id) { lost += 1 }
                case .locking: break
                }
            }
            elapsed += clock.now - started
            frames += 1
        }
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        return PipelineRunResult(video: video.lastPathComponent, detector: detectorName, confirmations: confirmations, framesProcessed: frames,
                                 msPerFrame: frames == 0 ? 0 : seconds * 1000 / Double(frames), unsettledTracks: lost)
    }
}

public struct BenchError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}
