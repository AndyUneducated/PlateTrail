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
        /// Nil when the look gave no reading.
        public var text: String?
        /// "read", "nearly" (it passed for a plate and the frame's readings disagreed), "notYet" (too small) or "nothing".
        public var kind: String
    }

    final class Sink: @unchecked Sendable {
        private let lock = NSLock()
        private var rows: [Row] = []
        func add(_ row: Row) { lock.withLock { rows.append(row) } }
        func all() -> [Row] { lock.withLock { rows } }
    }

    /// Never settles, so a plate goes on being read for as long as it is in view.
    struct Votes: Aggregator {
        init() {}
        mutating func add(_ reading: PlateRead) {}
        var progress: Double { 0 }
        var result: String? { nil }
    }

    public static func run(video: URL, stride: Int, config: PlateConfig, detector: any RegionDetector, verifier: PlateVerifier?) async throws -> [Row] {
        let sink = Sink()
        let pipeline = Pipeline<AnyRegionDetector, PlateTextRecognizer, Votes, String>(
            detector: AnyRegionDetector(detector), recognizer: PlateTextRecognizer(config: config, verifiedBy: verifier), key: { $0 })
        var frameWidth = 0.0
        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            if frameWidth == 0 {
                frameWidth = Double(frame.size.width)
                let width = frameWidth
                await pipeline.setObserver { track, time, quad, attempt in
                    let (kind, text): (String, String?) = switch attempt {
                    case .read(let read): ("read", read.text)
                    case .nearly: ("nearly", nil)
                    case .notYet: ("notYet", nil)
                    case .nothing: ("nothing", nil)
                    }
                    sink.add(Row(track: track.rawValue, time: time, width: Double(quad.boundingBox.width) * width, text: text, kind: kind))
                }
            }
            _ = try await pipeline.process(frame)
        }
        return sink.all()
    }
}
