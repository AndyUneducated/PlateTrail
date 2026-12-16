import Foundation
import PlateKit
import RecognitionPipeline

/// Every single-frame reading of every tracked plate in a video, with the plate's width at that moment.
///
/// Nothing is ever settled, so a plate goes on being read for as long as it is in view. A plate that is read the same
/// way many times while large gives its own answer; its readings while small can then be marked right or wrong
/// without anyone labelling the video. That is how "how wide must a plate be before its reading can be trusted" is
/// measured on real footage.
public enum ReadingLog {
    public struct Row: Codable, Sendable {
        public var track: Int
        public var time: Double
        public var width: Double
        /// Nil when the region was looked at and gave no reading.
        public var text: String?
    }

    final class Sink: @unchecked Sendable {
        private let lock = NSLock()
        private var rows: [Row] = []
        private var now = 0.0, frameWidth = 0.0, nextTrack = 0
        func begin(time: Double, frameWidth: Double) { lock.withLock { now = time; self.frameWidth = frameWidth } }
        func newTrack() -> Int { lock.withLock { nextTrack += 1; return nextTrack } }
        func add(track: Int, quad: Quad, text: String?) {
            lock.withLock { rows.append(Row(track: track, time: now, width: Double(quad.boundingBox.width) * frameWidth, text: text)) }
        }
        func all() -> [Row] { lock.withLock { rows } }
    }

    // One sink for the process: the aggregator has to be created without arguments.
    nonisolated(unsafe) static var sink = Sink()

    struct Votes: Aggregator {
        let track = ReadingLog.sink.newTrack()
        init() {}
        mutating func add(_ reading: PlateRead) { ReadingLog.sink.add(track: track, quad: reading.quad, text: reading.text) }
        var progress: Double { 0 }
        var result: String? { nil }
    }

    /// Logs the looks that gave nothing, which never reach the aggregator. Track 0: which plate it was is not known here.
    struct Recognizer: ContentRecognizer {
        let inner: PlateTextRecognizer
        func recognize(_ region: Region, in frame: Frame) async throws -> PlateRead? {
            let read = try await inner.recognize(region, in: frame)
            if read == nil { ReadingLog.sink.add(track: 0, quad: region.quad, text: nil) }
            return read
        }
    }

    public static func run(video: URL, stride: Int, config: PlateConfig, detector: any RegionDetector, verifier: PlateVerifier?) async throws -> [Row] {
        sink = Sink()
        let pipeline = Pipeline<AnyRegionDetector, Recognizer, Votes, String>(
            detector: AnyRegionDetector(detector), recognizer: Recognizer(inner: PlateTextRecognizer(config: config, verifiedBy: verifier)), key: { $0 })
        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            sink.begin(time: frame.time, frameWidth: Double(frame.size.width))
            _ = try await pipeline.process(frame)
        }
        return sink.all()
    }
}
