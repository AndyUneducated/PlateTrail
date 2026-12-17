import Foundation
import PlateKit
import RecognitionPipeline

/// For every region the detector marks in a video, the step at which the reader gives up on it, frame by frame.
/// Set against a list of the plates a person can read in that video, this says where the missed ones are lost.
public enum WhyVideo {
    public struct Row: Codable, Sendable {
        public var time: Double
        public var width: Int
        public var step: String
        /// The tallest line text recognition saw in the region, as it came.
        public var tallest: String?
    }

    public static func run(video: URL, stride: Int, detector: any RegionDetector, config: PlateConfig, verifier: PlateVerifier?, minimumWidth: Double = 60) async throws -> [Row] {
        var rows: [Row] = []
        let reader = PlateTextRecognizer(config: config, verifiedBy: verifier)
        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            for region in try await detector.detect(in: frame) {
                let width = Double(region.quad.boundingBox.width) * Double(frame.size.width)
                guard width >= minimumWidth else { continue }
                let (step, tallest) = try await reader.explain(region, in: frame)
                rows.append(Row(time: frame.time, width: Int(width), step: step, tallest: tallest))
            }
        }
        return rows
    }
}
