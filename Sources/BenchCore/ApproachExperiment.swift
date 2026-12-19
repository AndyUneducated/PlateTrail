import CoreGraphics
import CoreImage
import Foundation
import PlateKit
import RecognitionPipeline

/// Plays each photograph as a vehicle coming closer: the plate grows from small to large over a couple of seconds,
/// the picture shakes a little and is sometimes soft. The whole pipeline, voting included, runs on it as it would on the road.
///
/// Single frames say how often one look is right. This says what ends up recorded for each plate.
public enum ApproachExperiment {
    public struct Outcome: Codable, Sendable {
        public var file: String
        /// Everything the pipeline confirmed during the approach. Empty means the plate was missed.
        public var confirmed: [String]
        public var correct: Bool
        public var wrong: Bool
        /// Plate width in pixels in the frame that settled the first confirmation.
        public var widthAtConfirmation: Int?
        public var frames: Int
        /// True for a plate holder with no number to read (blank, blurred out, a dealer's or maker's name, cut off by
        /// the edge of the picture): whatever is recorded from it is wrong, and recording nothing is the right outcome.
        public var nothingToRead: Bool?
    }

    public static func run(directory: URL, truth: [StillExperiment.Truth], config: PlateConfig,
                           minimumReadings: Int = PlateVoter.minimumReadings, tiltDegrees: Double = 0, yaw: Double = 0, characters: CharacterReader? = nil, verifier: PlateVerifier? = nil, frames: Int = 75, from startWidth: Double = 60, to endWidth: Double = 320, seed: UInt64 = 7,
                           makeDetector: @Sendable () async throws -> any RegionDetector) async throws -> [Outcome] {
        var outcomes: [Outcome] = []
        var generator = SplitMix(state: seed)
        for item in truth {
            guard let image = StillExperiment.load(directory.appendingPathComponent(item.file)) else { continue }
            let nativePlateWidth = item.width / StillExperiment.textToPlateWidth
            let pipeline = Pipeline<AnyRegionDetector, PlateTextRecognizer, PlateVoter, String>(
                detector: AnyRegionDetector(try await makeDetector()), recognizer: try ExternalReader.applied(to: PlateTextRecognizer(config: config, agreeingWith: characters, verifiedBy: verifier)),
                tracker: config.tracker, makeVotes: { PlateVoter(minimumReadings: config.agreeingReadings ?? minimumReadings, minimumEndorsed: config.minimumEndorsedReadings ?? 0, unendorsedReadings: config.unendorsedReadings, doubtfulEndorsed: config.doubtfulEndorsedReadings) }, key: \.text)
            await pipeline.setMinimumCleanShare(config.minimumCleanShare ?? 0)
            if let reads = config.maximumReadsPerFrame { await pipeline.setMaximumReadsPerFrame(reads) }
            await pipeline.setWaitsAfterNearMisses(config.waitsAfterNearMisses ?? true)
            var outcome = Outcome(file: item.file, confirmed: [], correct: false, wrong: false, widthAtConfirmation: nil, frames: 0, nothingToRead: item.text.isEmpty ? true : nil)
            let text = CGRect(x: item.x, y: item.y, width: item.width, height: item.height)
            for index in 0..<frames {
                // Geometric growth: a car closing at steady speed grows faster the nearer it is.
                let width = startWidth * pow(min(endWidth, nativePlateWidth) / startWidth, Double(index) / Double(frames - 1))
                guard width <= nativePlateWidth else { break }
                let jitter = CGPoint(x: generator.uniform(-9, 9), y: generator.uniform(-6, 6))
                let blur = generator.uniform(0, 1) < 0.35 ? generator.uniform(0.6, 1.8) : 0
                let buffer = compose(image, scale: width / nativePlateWidth, text: text, offset: jitter, blur: blur, tiltDegrees: tiltDegrees, yaw: yaw)
                let frame = Frame(pixelBuffer: buffer, time: Double(index) / 30)
                outcome.frames += 1
                for case let .confirmed(_, _, plate) in try await pipeline.process(frame) {
                    outcome.confirmed.append(plate.text)
                    if plate.text == item.text { outcome.correct = true } else { outcome.wrong = true }
                    if outcome.widthAtConfirmation == nil { outcome.widthAtConfirmation = Int(width) }
                }
            }
            outcomes.append(outcome)
        }
        return outcomes
    }

    public static func summarize(_ all: [Outcome]) -> String {
        let outcomes = all.filter { $0.nothingToRead != true }, blanks = all.filter { $0.nothingToRead == true }
        let total = outcomes.count
        let correct = outcomes.filter { $0.correct && !$0.wrong }.count
        let wrong = outcomes.filter(\.wrong).count
        let missed = outcomes.filter { $0.confirmed.isEmpty }.count
        let widths = outcomes.compactMap(\.widthAtConfirmation).sorted()
        var lines = ["plates \(total): recorded correctly \(correct), recorded wrongly \(wrong), missed \(missed)"]
        if !blanks.isEmpty {
            lines.append("holders with no number \(blanks.count): something recorded from \(blanks.filter { !$0.confirmed.isEmpty }.count)")
        }
        let records = correct + wrong + blanks.filter { !$0.confirmed.isEmpty }.count
        if records > 0 {
            let bad = records - correct
            lines.append(String(format: "of %d records, %d wrong (%.1f%%)", records, bad, 100 * Double(bad) / Double(records)))
        }
        if !widths.isEmpty { lines.append("plate width when first recorded: median \(widths[widths.count / 2]) px, smallest \(widths[0]) px") }
        return lines.joined(separator: "\n")
    }

    /// - Parameters:
    ///   - tiltDegrees: the whole picture is turned by this much about the plate, as when the car or the phone leans.
    ///   - yaw: 0...1, how much the far side of the picture is foreshortened, as when the plate is seen from the side.
    static func compose(_ image: CGImage, scale: Double, text: CGRect, offset: CGPoint, blur: Double, tiltDegrees: Double = 0, yaw: Double = 0) -> CVPixelBuffer {
        let frameSize = StillExperiment.frameSize
        let scaledText = CGRect(x: text.minX * scale, y: text.minY * scale, width: text.width * scale, height: text.height * scale)
        let dx = frameSize.width / 2 - scaledText.midX + offset.x, dy = frameSize.height * 0.6 - scaledText.midY + offset.y
        var photo = CIImage(cgImage: image)
            .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1.0])
        let height = Double(image.height) * scale
        photo = photo.transformed(by: CGAffineTransform(translationX: dx, y: frameSize.height - height - dy))
        let extent = CGRect(origin: .zero, size: frameSize)
        // The plate sits here in the frame, in Core Image coordinates (origin bottom-left).
        let plateCentre = CGPoint(x: frameSize.width / 2 + offset.x, y: frameSize.height - (frameSize.height * 0.6 + offset.y))
        if yaw > 0 {
            // Seen from the left: the right-hand side is farther away, so it is shorter and the width is squeezed.
            let e = photo.extent
            func squeeze(_ p: CGPoint) -> CGPoint {
                let u = (p.x - plateCentre.x) / max(e.width, 1)
                let shrink = 1 - yaw * (0.5 + u) * 0.6
                return CGPoint(x: plateCentre.x + (p.x - plateCentre.x) * (1 - yaw * 0.35), y: plateCentre.y + (p.y - plateCentre.y) * shrink)
            }
            photo = photo.applyingFilter("CIPerspectiveTransform", parameters: [
                "inputTopLeft": CIVector(cgPoint: squeeze(CGPoint(x: e.minX, y: e.maxY))), "inputTopRight": CIVector(cgPoint: squeeze(CGPoint(x: e.maxX, y: e.maxY))),
                "inputBottomRight": CIVector(cgPoint: squeeze(CGPoint(x: e.maxX, y: e.minY))), "inputBottomLeft": CIVector(cgPoint: squeeze(CGPoint(x: e.minX, y: e.minY))),
            ])
        }
        if tiltDegrees != 0 {
            let turn = CGAffineTransform(translationX: plateCentre.x, y: plateCentre.y).rotated(by: tiltDegrees * .pi / 180).translatedBy(x: -plateCentre.x, y: -plateCentre.y)
            photo = photo.transformed(by: turn)
        }
        var composed = photo.composited(over: CIImage(color: CIColor(red: 0.35, green: 0.36, blue: 0.38)).cropped(to: extent)).cropped(to: extent)
        if blur > 0 { composed = composed.clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: extent) }
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(frameSize.width), Int(frameSize.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &buffer)
        CIContext().render(composed, to: buffer!, bounds: extent, colorSpace: CGColorSpaceCreateDeviceRGB())
        return buffer!
    }

    /// A small fixed random source, so every run shakes the picture the same way.
    struct SplitMix {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func uniform(_ low: Double, _ high: Double) -> Double {
            low + (high - low) * Double(next() >> 11) / Double(1 << 53)
        }
    }
}
