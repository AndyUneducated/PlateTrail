import CoreGraphics
import CoreML
import Foundation
import RecognitionPipeline
import Vision

/// Reads a flattened plate with a model trained for nothing else: it marks each letter and digit, and the marks
/// read left to right are the number. General text recognition confuses 8 with B and D with 0 on plates; this is a second,
/// independent reader to set against it.
public struct CharacterReader: Sendable {
    public struct Character: Sendable, Equatable {
        public var label: String
        /// In the crop, origin top-left, each side 0...1.
        public var box: CGRect
        public var confidence: Float
    }

    public struct Reading: Sendable, Equatable {
        public var text: String
        /// The least certain character decides how far the whole number can be trusted.
        public var confidence: Float
        public var characters: [Character]
    }

    private let container: CoreMLModelContainer
    public let minimumConfidence: Float

    public init(modelURL: URL, minimumConfidence: Float = 0.35, computeUnits: MLComputeUnits = .all) async throws {
        let compiled = modelURL.pathExtension == "mlmodelc" ? modelURL : try await MLModel.compileModel(at: modelURL)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .resolved(computeUnits)
        self.container = try CoreMLModelContainer(model: try MLModel(contentsOf: compiled, configuration: configuration))
        self.minimumConfidence = minimumConfidence
    }

    public func read(_ crop: CGImage) async throws -> Reading? {
        let container = self.container, minimumConfidence = self.minimumConfidence
        // One request at a time: see `Turnstile`.
        let found: [Character] = try await Turnstile.cutOutModels.alone {
            var request = CoreMLRequest(model: container)
            request.cropAndScaleAction = .scaleToFill
            return try await request.perform(on: crop).compactMap { observation in
                guard let object = observation as? RecognizedObjectObservation, let label = object.labels.first,
                      label.confidence >= minimumConfidence else { return nil }
                let box = object.boundingBox.cgRect
                return Character(label: label.identifier, box: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height), confidence: label.confidence)
            }
        }
        return Self.assemble(found)
    }

    /// Keeps one mark per place, drops marks that are not on the number's row, and reads the rest left to right.
    static func assemble(_ found: [Character]) -> Reading? {
        var kept: [Character] = []
        for candidate in found.sorted(by: { $0.confidence > $1.confidence }) {
            let clashes = kept.contains { other in
                let shared = other.box.intersection(candidate.box)
                guard !shared.isNull else { return false }
                // Two marks for one character overlap mostly sideways; neighbours only touch.
                return shared.width > 0.5 * min(other.box.width, candidate.box.width) && shared.height > 0.5 * min(other.box.height, candidate.box.height)
            }
            // A mark stretched across two characters is mostly covered by the surer marks on each of them.
            let covered = kept.reduce(CGFloat(0)) { sum, other in
                let shared = other.box.intersection(candidate.box)
                return shared.isNull || shared.height < 0.5 * candidate.box.height ? sum : sum + shared.width
            }
            if !clashes, covered < 0.6 * candidate.box.width { kept.append(candidate) }
        }
        guard kept.count >= 2 else { return nil }
        let heights = kept.map(\.box.height).sorted(), middles = kept.map(\.box.midY).sorted()
        let height = heights[heights.count / 2], middle = middles[middles.count / 2]
        let row = kept.filter { $0.box.height > 0.6 * height && $0.box.height < 1.6 * height && abs($0.box.midY - middle) < 0.4 * height }
            .sorted { $0.box.midX < $1.box.midX }
        guard !row.isEmpty else { return nil }
        return Reading(text: row.map(\.label).joined(), confidence: row.map(\.confidence).min() ?? 0, characters: row)
    }
}
