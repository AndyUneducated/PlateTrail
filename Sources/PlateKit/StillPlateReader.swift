import CoreGraphics
import CoreImage
import Foundation

/// Reads a plate from pictures of it taken earlier, with no hurry.
///
/// While driving, a plate that cannot be confirmed in time is kept as a few pictures. This goes back over them:
/// each picture is read at two sizes, which must agree, and enough pictures must then agree with each other.
public struct StillPlateReader: Sendable {
    public struct Result: Sendable, Equatable {
        public let text: String
        public let confidence: Double
        /// How many of the pictures gave this text.
        public let agreeing: Int
    }

    private let recognizer: PlateTextRecognizer
    private let config: PlateConfig
    /// Pictures that must give the same text. One is enough only when the person asked for the relaxed mode.
    public let minimumAgreeing: Int

    public init(config: PlateConfig = .forModel, minimumAgreeing: Int = 2) {
        self.config = config
        self.recognizer = PlateTextRecognizer(config: config)
        self.minimumAgreeing = max(1, minimumAgreeing)
    }

    public func read(_ pictures: [CGImage]) async throws -> Result? {
        var texts: [String] = []
        var confidences: [String: [Float]] = [:]
        for picture in pictures {
            guard let first = try await recognizer.read(Self.resized(picture, height: config.cropHeight)) else { continue }
            // The same picture at another size: text recognition rarely makes the same mistake twice.
            if let height = config.secondOpinionHeight {
                guard try await recognizer.read(Self.resized(picture, height: height))?.text == first.text else { continue }
            }
            texts.append(first.text)
            confidences[first.text, default: []].append(first.confidence)
        }
        let counts = Dictionary(grouping: texts, by: { $0 }).mapValues(\.count)
        guard let best = counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), best.value >= minimumAgreeing else { return nil }
        // Two different texts each seen often enough means nobody knows which is right.
        guard counts.filter({ $0.key != best.key && $0.value >= minimumAgreeing }).isEmpty else { return nil }
        let recognizerConfidence = Double(confidences[best.key]!.reduce(0, +)) / Double(best.value)
        return Result(text: best.key, confidence: recognizerConfidence * Double(best.value) / Double(texts.count), agreeing: best.value)
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func resized(_ image: CGImage, height: Int) -> CGImage {
        guard image.height != height, image.height > 0 else { return image }
        let scale = CGFloat(height) / CGFloat(image.height)
        let scaled = CIImage(cgImage: image).applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1.0])
        return context.createCGImage(scaled, from: scaled.extent.integral) ?? image
    }
}
