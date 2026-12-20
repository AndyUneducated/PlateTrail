import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import RecognitionPipeline
import Vision

/// A second look at something the detector marked: is this cut-out a licence plate, or one of the plate-shaped
/// things that are not (a bumper sticker, sponsor lettering, a dealer's placard, a house number)?
///
/// The detector is as sure of a white rectangular sticker as of a plate, so its own confidence cannot tell them
/// apart. This model is trained on exactly those marks, sorted by whether a person had labelled a plate there.
public struct PlateVerifier: Sendable {
    public static let plateLabel = "plate"

    private let container: CoreMLModelContainer
    /// A cut-out counts as a plate when the model gives "plate" at least this much.
    public let minimumPlateConfidence: Float

    public init(modelURL: URL, minimumPlateConfidence: Float = 0.5, computeUnits: MLComputeUnits = .all) async throws {
        let compiled = modelURL.pathExtension == "mlmodelc" ? modelURL : try await MLModel.compileModel(at: modelURL)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .resolved(computeUnits)
        self.container = try CoreMLModelContainer(model: try MLModel(contentsOf: compiled, configuration: configuration))
        self.minimumPlateConfidence = minimumPlateConfidence
    }

    /// The picture the verifier is shown: the marked region with its surroundings. What is around a plate (a frame,
    /// bolts, a recess in the bodywork, the state's name) tells it from a sticker better than the lettering does.
    /// Training examples and live regions are both cut with this, so the model sees the same thing in both.
    public static func cutOut(_ quad: Quad, from buffer: CVPixelBuffer) -> CGImage? {
        PerspectiveCropper.crop(quad.scaled(width: 1.5, height: 1.8).clampedToImage, from: buffer, outputHeight: 160)
    }

    /// How much the model takes the cut-out for a plate, 0...1.
    public func plateConfidence(_ crop: CGImage) async throws -> Float {
        // Waiting for a turn and being asked are noted apart: six waiting is ordinary, six being asked is not.
        let waiting = StallRecorder.enter("verifier, waiting and asked")
        defer { StallRecorder.leave("verifier, waiting and asked", waiting) }
        let container = self.container
        // One request at a time: see `Turnstile`.
        return try await Turnstile.cutOutModels.alone {
            let asking = StallRecorder.enter("verifier")
            defer { StallRecorder.leave("verifier", asking) }
            var request = CoreMLRequest(model: container)
            request.cropAndScaleAction = .scaleToFill
            for observation in try await request.perform(on: crop) {
                if let classification = observation as? ClassificationObservation, classification.identifier == Self.plateLabel {
                    return classification.confidence
                }
            }
            return 0
        }
    }

    public func isPlate(_ crop: CGImage) async throws -> Bool {
        try await plateConfidence(crop) >= minimumPlateConfidence
    }
}
