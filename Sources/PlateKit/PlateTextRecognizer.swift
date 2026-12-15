import Foundation

import CoreGraphics
import RecognitionPipeline
import Vision

/// One single-frame reading of a plate.
public struct PlateRead: Sendable, Equatable {
    public let text: String
    public let confidence: Float
    public let quad: Quad

    public init(text: String, confidence: Float, quad: Quad) {
        self.text = text
        self.confidence = confidence
        self.quad = quad
    }
}

/// Reads the main line of text inside a plate-shaped region.
public struct PlateTextRecognizer: ContentRecognizer {
    public typealias Content = PlateRead
    private let config: PlateConfig

    public init(config: PlateConfig = .initial) {
        self.config = config
    }

    public func recognize(_ region: Region, in frame: Frame) async throws -> PlateRead? {
        let size = frame.size
        guard config.aspectRatioRange.contains(Double(region.quad.aspectRatio(imageSize: size))) else { return nil }
        if let margin = config.frameEdgeMargin {
            let box = region.quad.boundingBox
            guard box.minX >= margin, box.minY >= margin, box.maxX <= 1 - margin, box.maxY <= 1 - margin else { return nil }
        }
        guard let crop = PerspectiveCropper.crop(region.quad, from: frame.pixelBuffer, outputHeight: config.cropHeight),
              let first = try await read(crop) else { return nil }
        if let height = config.secondOpinionHeight {
            var wider = region.quad
            if let padding = config.secondOpinionPadding {
                let box = region.quad.boundingBox
                wider = Quad(rect: box.insetBy(dx: -box.width * padding, dy: -box.height * padding).intersection(CGRect(x: 0, y: 0, width: 1, height: 1)))
            }
            guard let other = PerspectiveCropper.crop(wider, from: frame.pixelBuffer, outputHeight: height),
                  try await read(other)?.text == first.text else { return nil }
        }
        if let inset = config.trimmedOpinionInset {
            let box = region.quad.boundingBox
            let trimmed = Quad(rect: box.insetBy(dx: box.width * inset, dy: 0))
            guard let other = PerspectiveCropper.crop(trimmed, from: frame.pixelBuffer, outputHeight: config.cropHeight),
                  try await read(other)?.text == first.text else { return nil }
        }
        if config.secondOpinionFast == true {
            guard try await read(crop, level: .fast)?.text == first.text else { return nil }
        }
        return PlateRead(text: first.text, confidence: first.confidence, quad: region.quad)
    }

    /// Everything text recognition sees in a rectified crop, for diagnosis: text, height, width and left edge as fractions of the crop.
    public func describe(_ region: Region, in frame: Frame) async throws -> [String] {
        guard let crop = PerspectiveCropper.crop(region.quad, from: frame.pixelBuffer, outputHeight: config.cropHeight) else { return ["no crop"] }
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        return try await request.perform(on: crop).map {
            String(format: "'%@' h=%.2f w=%.2f x=%.2f c=%.2f", $0.topCandidates(1).first?.string ?? "", $0.boundingBox.height, $0.boundingBox.width, $0.boundingBox.origin.x, $0.topCandidates(1).first?.confidence ?? 0)
        }
    }

    /// Reads an already rectified plate image.
    public func read(_ crop: CGImage, level: RecognizeTextRequest.RecognitionLevel = .accurate) async throws -> (text: String, confidence: Float)? {
        var request = RecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = false
        request.recognitionLanguages = [Locale.Language(identifier: "en-US")]
        request.minimumTextHeightFraction = Float(config.minimumTextHeightRatio) * 0.5

        let observations = try await request.perform(on: crop)
        // The plate number is the tallest line. State names and slogans are much smaller.
        guard let main = observations.max(by: { $0.boundingBox.height < $1.boundingBox.height }),
              Double(main.boundingBox.height) >= config.minimumTextHeightRatio,
              Double(main.boundingBox.height) <= config.maximumTextHeightRatio,
              Double(main.boundingBox.width) >= config.minimumTextWidthRatio,
              Double(main.boundingBox.origin.x) <= config.maximumTextSideMargin,
              Double(1 - main.boundingBox.origin.x - main.boundingBox.width) <= config.maximumTextSideMargin,
              let candidate = main.topCandidates(1).first,
              candidate.confidence >= config.minimumTextConfidence,
              let text = USPlateValidator.normalize(candidate.string, config: config)
        else { return nil }
        return (text, candidate.confidence)
    }
}
