import CoreGraphics
import RecognitionPipeline
import Vision

/// Finds plate-shaped rectangles with the system rectangle detector. No trained model involved.
public struct RectangleRegionDetector: RegionDetector {
    public static let identifier = "rectangle-v1"
    private let config: PlateConfig

    public init(config: PlateConfig = .initial) {
        self.config = config
    }

    public func detect(in frame: Frame) async throws -> [Region] {
        var request = DetectRectanglesRequest()
        // Vision expresses aspect ratio as short side / long side.
        request.minimumAspectRatio = Float(1 / config.aspectRatioRange.upperBound) * 0.85
        request.maximumAspectRatio = min(1, Float(1 / config.aspectRatioRange.lowerBound) * 1.15)
        request.minimumSize = 0.015
        request.maximumObservations = 24
        request.minimumConfidence = config.minimumRectangleConfidence
        request.quadratureToleranceDegrees = config.quadratureToleranceDegrees

        let size = frame.size
        return try await request.perform(on: frame.pixelBuffer).compactMap { observation in
            let quad = Quad(
                topLeft: flip(observation.topLeft),
                topRight: flip(observation.topRight),
                bottomRight: flip(observation.bottomRight),
                bottomLeft: flip(observation.bottomLeft)
            )
            guard config.aspectRatioRange.contains(Double(quad.aspectRatio(imageSize: size))),
                  Double(quad.area(imageSize: size)) >= config.minimumRegionPixelArea
            else { return nil }
            return Region(quad: quad, confidence: observation.confidence)
        }
    }

    private func flip(_ point: NormalizedPoint) -> CGPoint {
        CGPoint(x: point.x, y: 1 - point.y)
    }
}
