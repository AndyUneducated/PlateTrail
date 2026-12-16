import CoreGraphics
import Foundation
import PlateKit
import RecognitionPipeline

/// Says, for each plate, at which step a single clear view of it is lost: not found, wrong shape, not read as a
/// number, refused by the verifier, or the second and third readings disagreeing. One sharp frame at the plate's
/// largest size, so what it reports is the best case; the approach test says what actually gets recorded.
public enum WhyMissed {
    public struct Finding: Codable, Sendable {
        public var file: String
        public var expected: String
        public var step: String
        /// What the first reading said, when there was one.
        public var read: String?
        public var detail: String?
    }

    public static func run(directory: URL, truth: [StillExperiment.Truth], config: PlateConfig, verifier: PlateVerifier?,
                           width endWidth: Double = 320, makeDetector: @Sendable () async throws -> any RegionDetector) async throws -> [Finding] {
        var findings: [Finding] = []
        let reader = PlateTextRecognizer(config: config)
        let size = StillExperiment.frameSize
        for item in truth where !item.text.isEmpty {
            guard let image = StillExperiment.load(directory.appendingPathComponent(item.file)) else { continue }
            let native = item.width / StillExperiment.textToPlateWidth
            let scale = min(endWidth, native) / native
            let box = CGRect(x: item.x, y: item.y, width: item.width, height: item.height)
            let buffer = ApproachExperiment.compose(image, scale: scale, text: box, offset: .zero, blur: 0)
            let frame = Frame(pixelBuffer: buffer, time: 0)
            // Where the labelled plate landed in the frame, normalized.
            let w = item.width * scale / size.width, h = item.height * scale / size.height
            let expected = CGRect(x: 0.5 - w / 2, y: 0.6 - h / 2, width: w, height: h)
            func finding(_ step: String, read: String? = nil, _ detail: String? = nil) {
                findings.append(Finding(file: item.file, expected: item.text, step: step, read: read, detail: detail))
            }
            let regions = try await makeDetector().detect(in: frame)
            func overlap(_ r: Region) -> CGFloat {
                let b = r.quad.boundingBox, i = b.intersection(expected)
                return i.isNull ? 0 : i.width * i.height / (b.width * b.height + expected.width * expected.height - i.width * i.height)
            }
            guard let region = regions.max(by: { overlap($0) < overlap($1) }), overlap(region) > 0.2 else { finding("not found", "\(regions.count) regions"); continue }
            let aspect = Double(region.quad.aspectRatio(imageSize: size))
            guard config.aspectRatioRange.contains(aspect) else { finding("shape", String(format: "aspect %.2f", aspect)); continue }
            guard let crop = PerspectiveCropper.crop(region.quad, from: buffer, outputHeight: config.cropHeight) else { finding("no crop"); continue }
            guard let first = try await reader.read(crop) else {
                finding("not read as a number", try await reader.describe(region, in: frame).joined(separator: " | ")); continue
            }
            if let verifier, let look = PlateVerifier.cutOut(region.quad, from: buffer) {
                let confidence = try await verifier.plateConfidence(look)
                guard try await verifier.isPlate(look) else { finding("verifier refused", read: first.text, String(format: "%.2f", confidence)); continue }
            }
            var others: [String] = []
            if let height = config.secondOpinionHeight {
                let padding = config.secondOpinionPadding ?? 0
                let wide = region.quad.scaled(width: 1 + 2 * padding, height: 1 + 2 * padding).clampedToImage
                var text: String?
                if let crop = PerspectiveCropper.crop(wide, from: buffer, outputHeight: height) { text = try await reader.read(crop)?.text }
                if text != first.text {
                    let seen = text == nil ? " [" + (try await reader.describe(Region(quad: wide, confidence: 1), in: frame).joined(separator: " | ")) + "]" : ""
                    others.append("wide: \(text ?? "nothing")\(seen)")
                }
            }
            if let inset = config.trimmedOpinionInset {
                let trimmed = region.quad.scaled(width: 1 - 2 * inset, height: 1)
                var text: String?
                if let crop = PerspectiveCropper.crop(trimmed, from: buffer, outputHeight: config.cropHeight) { text = try await reader.read(crop)?.text }
                if text != first.text { others.append("trimmed: \(text ?? "nothing")") }
            }
            if !others.isEmpty { finding("readings disagree", read: first.text, others.joined(separator: ", ")); continue }
            finding(first.text == item.text ? "read correctly" : "read wrongly", read: first.text)
        }
        return findings
    }
}
