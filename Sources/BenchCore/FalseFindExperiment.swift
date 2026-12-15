import CoreGraphics
import Foundation
import PlateKit
import RecognitionPipeline

/// Counts what the detector marks as a plate that nobody labelled as one, in photographs whose plates are labelled,
/// and how many of those marks also read as a plate number: those are what would end up recorded.
///
/// The labels are not exhaustive, so a "false find" can be a real plate the labeller skipped. The cut-outs are
/// written out to be looked at; the counts alone are an upper bound.
public enum FalseFindExperiment {
    public struct Find: Codable, Sendable {
        public var file: String
        public var confidence: Float
        public var width: Int
        /// What the reader makes of it, when it passes every check a plate has to pass.
        public var text: String?
    }

    public struct Result: Codable, Sendable {
        public var photographs = 0
        public var labelled = 0
        public var labelledFound = 0
        public var finds: [Find] = []
    }

    /// - Parameter boxes: per photograph (file name without extension), the labelled plates as fractions of the picture.
    public static func run(directory: URL, boxes: [String: [CGRect]], detector: any RegionDetector, config: PlateConfig,
                           minimumWidth: Double = 60, dump: URL?) async throws -> Result {
        var result = Result()
        let reader = PlateTextRecognizer(config: config)
        for (name, labels) in boxes.sorted(by: { $0.key < $1.key }) {
            guard let image = StillExperiment.load(directory.appendingPathComponent(name + ".jpg")) else { continue }
            let frame = Frame(pixelBuffer: CCPDExperiment.buffer(from: image), time: 0)
            result.photographs += 1
            result.labelled += labels.count
            var hit = Set<Int>()
            var index = 0
            for region in try await detector.detect(in: frame) {
                let box = region.quad.boundingBox
                let matches = labels.indices.filter { overlap(box, labels[$0]) > 0.3 }
                if !matches.isEmpty {
                    // The same cut-out the reader would be given, kept as an example of a real plate.
                    if let dump, hit.isDisjoint(with: matches), let crop = PlateVerifier.cutOut(region.quad, from: frame.pixelBuffer) {
                        StillExperiment.write(crop, to: dump.appendingPathComponent("plate-\(name)-\(matches[0]).jpg"))
                    }
                    hit.formUnion(matches); continue
                }
                let width = Double(box.width) * Double(image.width)
                guard width >= minimumWidth else { continue }
                let text = try await reader.recognize(region, in: frame)?.text
                result.finds.append(Find(file: name, confidence: region.confidence, width: Int(width), text: text))
                if let dump, let crop = PlateVerifier.cutOut(region.quad, from: frame.pixelBuffer) {
                    StillExperiment.write(crop, to: dump.appendingPathComponent("\(text == nil ? "unread" : "read")-\(name)-\(index).jpg"))
                }
                index += 1
            }
            result.labelledFound += hit.count
        }
        return result
    }

    /// The share of the smaller box that the two have in common, so a mark inside a label, or around it, counts.
    static func overlap(_ a: CGRect, _ b: CGRect) -> Double {
        let common = a.intersection(b)
        guard !common.isNull else { return 0 }
        return Double(common.width * common.height) / Double(min(a.width * a.height, b.width * b.height))
    }

    public static func summarize(_ result: Result) -> String {
        let read = result.finds.filter { $0.text != nil }.count
        return """
        photographs \(result.photographs), labelled plates \(result.labelled), of which found \(result.labelledFound)
        marks on something not labelled as a plate: \(result.finds.count), of which read as a plate number: \(read)
        """
    }
}
