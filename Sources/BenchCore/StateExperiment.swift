import CoreGraphics
import Foundation
import PlateKit
import RecognitionPipeline

/// Tests state recognition on photographs sorted into one folder per state: each plate is found and flattened as in the
/// app, then judged by its looks and, separately, by the words read on it.
public enum StateExperiment {
    public struct Trial: Codable, Sendable {
        public var file: String, truth: String
        public var plateFound: Bool
        public var looks: String?
        public var confidence: Float, margin: Float
        public var words: String?
    }

    public static func run(directory: URL, classifier: StateClassifier, detector: ModelRegionDetector) async throws -> [Trial] {
        let recognizer = PlateTextRecognizer(config: .forModel)
        let search = RectifyingRegionDetector(base: detector.searching())
        var trials: [Trial] = []
        for state in try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() where state.count == 2 {
            let folder = directory.appendingPathComponent(state)
            for file in try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() where file.hasSuffix(".jpg") {
                guard let image = StillExperiment.load(folder.appendingPathComponent(file)) else { continue }
                let buffer = CCPDExperiment.buffer(from: image)
                let frame = Frame(pixelBuffer: buffer, time: 0)
                // The most prominent plate in the photograph; a photograph that is itself one flat plate is used whole.
                let regions = try await search.detect(in: frame)
                let best = regions.max { $0.quad.boundingBox.width * CGFloat($0.confidence) < $1.quad.boundingBox.width * CGFloat($1.confidence) }
                let crop = best.flatMap { PerspectiveCropper.crop($0.quad, from: buffer, outputHeight: 240) } ?? image
                var trial = Trial(file: "\(state)/\(file)", truth: state, plateFound: best != nil, looks: nil, confidence: 0, margin: 0, words: nil)
                if let guess = try await classifier.guess(crop) { trial.looks = guess.code; trial.confidence = guess.confidence; trial.margin = guess.margin }
                trial.words = try await recognizer.state(in: crop)?.code
                trials.append(trial)
            }
        }
        return trials
    }

    public static func summarize(_ trials: [Trial]) -> String {
        guard !trials.isEmpty else { return "no photographs" }
        func line(_ name: String, _ answer: (Trial) -> String?) -> String {
            let answered = trials.filter { answer($0) != nil }
            let right = answered.filter { answer($0) == $0.truth }.count
            return String(format: "%@ answered %3d of %3d (%4.1f%%), right %3d, wrong %3d (%4.1f%% of answers)", name.padding(toLength: 34, withPad: " ", startingAt: 0) as NSString,
                          answered.count, trials.count, 100 * Double(answered.count) / Double(trials.count), right, answered.count - right,
                          answered.isEmpty ? 0 : 100 * Double(answered.count - right) / Double(answered.count))
        }
        var lines = ["photographs \(trials.count), plate found in \(trials.filter(\.plateFound).count)"]
        lines.append(line("by words", { $0.words }))
        for bar in [Float(0), 0.5, 0.7, 0.85, 0.95] {
            lines.append(line("by looks, confidence >= \(bar)", { $0.confidence >= bar ? $0.looks : nil }))
        }
        for bar in [Float(0.7), 0.85, 0.95] {
            lines.append(line("words, else looks >= \(bar)", { $0.words ?? ($0.confidence >= bar ? $0.looks : nil) }))
        }
        return lines.joined(separator: "\n")
    }
}
