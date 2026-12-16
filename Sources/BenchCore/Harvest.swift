import CoreGraphics
import Foundation
import PlateKit
import RecognitionPipeline

/// Cut-outs from driving footage of everything that reads as a plate number, for teaching the verifier.
///
/// The verifier was taught from photographs, and on the road it lets through things photographs rarely show: exit
/// signs, street names, lettering on lorries. This walks a video and keeps the verifier's own view of every region
/// that reads as a plate number, whether the detector marked it or it is lettering found elsewhere in the frame.
/// Nothing here knows which are plates; a person sorts them afterwards.
public enum Harvest {
    public struct Row: Codable, Sendable {
        public var file: String
        public var frame: Int
        public var time: Double
        /// "mark" for a region the detector marked, "lettering" for text found elsewhere in the frame.
        public var kind: String
        public var width: Int
        public var text: String
        /// How much the verifier in use takes it for a plate, when one is given.
        public var plateConfidence: Float?
    }

    /// - Parameter letteringEvery: lettering is looked for on every this-many-th of the frames visited; it is slow.
    public static func run(video: URL, stride: Int, letteringEvery: Int, detector: any RegionDetector, config: PlateConfig, verifier: PlateVerifier?,
                           minimumWidth: Double = 60, dump: URL) async throws -> [Row] {
        var rows: [Row] = []
        var reading = config
        reading.minimumReadingWidth = nil
        let reader = PlateTextRecognizer(config: reading), lines = TextLineDetector()
        let name = video.deletingPathExtension().lastPathComponent
        var visited = 0
        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            defer { visited += 1 }
            let number = visited * stride
            var taken: [CGRect] = []
            func keep(_ quad: Quad, text: String, kind: String, index: Int) async throws {
                guard let look = PlateVerifier.cutOut(quad, from: frame.pixelBuffer) else { return }
                let file = "\(name)_\(number)_\(kind.prefix(1))\(index).jpg"
                var row = Row(file: file, frame: number, time: frame.time, kind: kind, width: Int(Double(quad.boundingBox.width) * Double(frame.size.width)), text: text)
                if let verifier { row.plateConfidence = try await verifier.plateConfidence(look) }
                StillExperiment.write(look, to: dump.appendingPathComponent(file))
                rows.append(row)
            }
            for (index, region) in try await detector.detect(in: frame).enumerated() {
                let box = region.quad.boundingBox
                guard Double(box.width) * Double(frame.size.width) >= minimumWidth, let text = try await reader.recognize(region, in: frame)?.text else { continue }
                taken.append(box)
                try await keep(region.quad, text: text, kind: "mark", index: index)
            }
            guard visited % letteringEvery == 0 else { continue }
            for (index, line) in try await lines.detect(in: frame).enumerated() {
                let quad = line.quad.scaled(width: 1.25, height: 1.9).clampedToImage
                let box = quad.boundingBox
                guard Double(box.width) * Double(frame.size.width) >= minimumWidth, config.aspectRatioRange.contains(Double(quad.aspectRatio(imageSize: frame.size))),
                      !taken.contains(where: { FalseFindExperiment.overlap(box, $0) > 0.3 }),
                      let text = try await reader.recognize(Region(quad: quad, confidence: line.confidence), in: frame)?.text else { continue }
                taken.append(box)
                try await keep(quad, text: text, kind: "lettering", index: index)
            }
        }
        return rows
    }
}
