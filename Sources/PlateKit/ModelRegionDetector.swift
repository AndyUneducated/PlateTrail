import CoreGraphics
import CoreML
import Foundation
import RecognitionPipeline
import Vision

/// Finds plates with a trained object-detection model. Works on one image at the model's own scale;
/// wrap it in `TiledRegionDetector` to search a large frame.
public struct ModelRegionDetector: RegionDetector {
    public static let identifier = "model-v1"
    private let container: CoreMLModelContainer
    public let minimumConfidence: Float

    /// - Parameter modelURL: a compiled model (`.mlmodelc`) or a source model (`.mlmodel`), which is compiled first.
    public init(modelURL: URL, minimumConfidence: Float = 0.3, computeUnits: MLComputeUnits = .all) async throws {
        let compiled = modelURL.pathExtension == "mlmodelc" ? modelURL : try await MLModel.compileModel(at: modelURL)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits
        self.container = try CoreMLModelContainer(model: try MLModel(contentsOf: compiled, configuration: configuration))
        self.minimumConfidence = minimumConfidence
    }

    public func detect(in frame: Frame) async throws -> [Region] {
        var request = CoreMLRequest(model: container)
        // The model sees the whole tile stretched to its input, exactly as it was trained.
        request.cropAndScaleAction = .scaleToFill
        return try await request.perform(on: frame.pixelBuffer).compactMap { observation in
            guard let object = observation as? RecognizedObjectObservation, object.confidence >= minimumConfidence else { return nil }
            let box = object.boundingBox.cgRect
            let rect = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }
            return Region(quad: Quad(rect: rect), confidence: object.confidence)
        }
    }
}
