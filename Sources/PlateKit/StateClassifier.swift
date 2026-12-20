import CoreGraphics
import CoreML
import Foundation
import Vision

/// Tells which state issued a plate from how it looks (colours, layout, artwork), for plates whose state name
/// cannot be read. It answers only when it is sure enough; otherwise the state stays unknown.
public struct StateClassifier: Sendable {
    public struct Guess: Sendable, Equatable {
        public var code: String
        public var confidence: Float
        /// How far ahead of the next most likely state this one is.
        public var margin: Float
    }

    private let container: CoreMLModelContainer

    public init(modelURL: URL, computeUnits: MLComputeUnits = .all) async throws {
        let compiled = modelURL.pathExtension == "mlmodelc" ? modelURL : try await MLModel.compileModel(at: modelURL)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .resolved(computeUnits)
        self.container = try CoreMLModelContainer(model: try MLModel(contentsOf: compiled, configuration: configuration))
    }

    /// The most likely state for a flattened plate, however unsure.
    public func guess(_ plate: CGImage) async throws -> Guess? {
        let container = self.container
        // One request at a time: see `Turnstile`.
        let ranked = try await Turnstile.cutOutModels.alone {
            var request = CoreMLRequest(model: container)
            request.cropAndScaleAction = .scaleToFill
            return try await request.perform(on: plate).compactMap { $0 as? ClassificationObservation }.sorted { $0.confidence > $1.confidence }
        }
        guard let best = ranked.first else { return nil }
        return Guess(code: best.identifier, confidence: best.confidence, margin: best.confidence - (ranked.dropFirst().first?.confidence ?? 0))
    }

    /// The state, only when the guess clears both bars.
    public func state(of plate: CGImage, minimumConfidence: Float, minimumMargin: Float = 0.3) async throws -> USState? {
        guard let guess = try await guess(plate), guess.confidence >= minimumConfidence, guess.margin >= minimumMargin else { return nil }
        return USState.all.first { $0.code == guess.code }
    }
}
