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
    /// Boxes are grown by this fraction of their size on every side, because a box drawn a little tight cuts characters off.
    public let padding: CGFloat

    /// - Parameter modelURL: a compiled model (`.mlmodelc`) or a source model (`.mlmodel`), which is compiled first.
    public init(modelURL: URL, minimumConfidence: Float = 0.3, padding: CGFloat = 0.08, computeUnits: MLComputeUnits = .all) async throws {
        self.padding = padding
        let compiled = modelURL.pathExtension == "mlmodelc" ? modelURL : try await MLModel.compileModel(at: modelURL)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .resolved(computeUnits)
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
                .insetBy(dx: -box.width * padding, dy: -box.height * padding)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }
            return Region(quad: Quad(rect: rect), confidence: object.confidence)
        }
    }
}

extension ModelRegionDetector {
    /// The real-time search the app uses: follow known plates, glance at the whole frame, scan a few tiles per frame.
    public func attentive(_ regionOfInterest: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), scanTilesPerFrame: Int = 2, runEvery: Int = 1, runBudget: Int? = nil, followsBetween: Bool = false, maximumFollowedBetween: Int? = nil) -> AttentiveRegionDetector<ModelRegionDetector> {
        var settings = AttentiveRegionDetector<ModelRegionDetector>.Settings()
        settings.regionOfInterest = regionOfInterest
        settings.scanTilesPerFrame = scanTilesPerFrame
        settings.runEvery = max(1, runEvery)
        if let runBudget { settings.runBudget = max(1, runBudget) }
        settings.followsBetween = followsBetween
        if let maximumFollowedBetween { settings.maximumFollowedBetween = max(0, maximumFollowedBetween) }
        return AttentiveRegionDetector(base: self, settings: settings)
    }

    /// Searches a camera frame at two scales: full-size tiles for distant plates, and the frame shrunk for near ones
    /// that would not fit inside a tile. Together they cover plates from about 50 to 600 pixels wide.
    public func searching(_ regionOfInterest: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), tile: CGFloat = 608, shrink: CGFloat = 3) -> UnionRegionDetector {
        UnionRegionDetector([
            TiledRegionDetector(base: self, tileSize: CGSize(width: tile, height: tile), overlap: 0.3, regionOfInterest: regionOfInterest),
            TiledRegionDetector(base: self, tileSize: CGSize(width: tile, height: tile), overlap: 0.3, regionOfInterest: regionOfInterest, shrink: shrink),
        ])
    }
}
