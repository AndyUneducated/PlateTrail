import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import PlateKit
import RecognitionPipeline
import UniformTypeIdentifiers
import Vision

/// Measures how large a plate must be, in pixels, before it can be found and read.
///
/// Road video from the web shows plates far too small for anyone to read, so it cannot answer that question.
/// Photographs of real vehicles can: each is scaled so its plate has a chosen width, placed on a frame the size
/// of the camera's, and run through detection and reading.
public enum StillExperiment {
    /// One annotated photograph. `x`, `width` and friends locate the plate number's text box in image pixels, top-left origin.
    public struct Truth: Codable, Sendable {
        public var file: String
        public var text: String
        public var x: Double, y: Double, width: Double, height: Double
    }

    public struct Hit: Codable, Sendable {
        public var file: String
        public var text: String
        public var x: Double, y: Double, width: Double, height: Double
        public var imageWidth: Int, imageHeight: Int
        public var crop: String
        /// The text exactly as recognized, before plate rules.
        public var raw: String
    }

    public struct Trial: Codable, Sendable {
        public var file: String
        /// Width of the whole plate in frame pixels.
        public var plateWidth: Int
        /// A plate-shaped rectangle was found around the plate.
        public var regionFound: Bool
        /// The plate reader returned exactly the right text.
        public var readCorrect: Bool
        /// The plate reader returned some other text for the plate's region.
        public var readWrong: Bool
        /// Reads from anywhere else in the frame: text that is not this plate.
        public var strayReads: [String]
        /// The plate reader got the right text when handed the plate's true location. What a perfect detector would give.
        public var oracleCorrect: Bool
        /// A text detector run on tiles put a box on the plate number. The ceiling for a text-first detector.
        public var textProposalFound: Bool
        /// The plate reader got the right text from that box grown to plate size.
        public var textProposalCorrect: Bool
        /// Reading all text in the frame, with no plate logic, found the right text. The ceiling for any detector.
        public var wholeFrameCorrect: Bool
    }

    /// The plate number spans roughly this share of a US plate's width.
    public static let textToPlateWidth = 0.80
    public static let frameSize = CGSize(width: 3840, height: 2160)

    // MARK: Annotation aid

    public static func propose(directory: URL, cropsTo output: URL) async throws -> [Hit] {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var loose = PlateConfig.initial
        loose.lengthRange = 3...8
        var hits: [Hit] = []
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            guard let image = load(file) else { continue }
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.minimumTextHeightFraction = 0.005
            let size = CGSize(width: image.width, height: image.height)
            var index = 0
            for observation in try await request.perform(on: image) {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let box = observation.boundingBox.cgRect
                let rect = CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height, width: box.width * size.width, height: box.height * size.height)
                guard let text = USPlateValidator.normalize(candidate.string, config: loose) else {
                    hits.append(Hit(file: file.lastPathComponent, text: "", x: rect.minX, y: rect.minY, width: rect.width, height: rect.height,
                                    imageWidth: image.width, imageHeight: image.height, crop: "", raw: candidate.string))
                    continue
                }
                let name = "\(file.deletingPathExtension().lastPathComponent)_\(index)_\(text).jpg"
                index += 1
                let grown = rect.insetBy(dx: -rect.width * 0.6, dy: -rect.height * 1.5).intersection(CGRect(origin: .zero, size: size))
                if let crop = image.cropping(to: grown) {
                    write(resize(crop, height: 160), to: output.appendingPathComponent(name))
                }
                hits.append(Hit(file: file.lastPathComponent, text: text, x: rect.minX, y: rect.minY, width: rect.width, height: rect.height,
                                imageWidth: image.width, imageHeight: image.height, crop: name, raw: candidate.string))
            }
        }
        return hits
    }

    // MARK: Experiment

    public static func run(directory: URL, truth: [Truth], plateWidths: [Int], config: PlateConfig, detector: any RegionDetector, dumpTo dump: URL? = nil) async throws -> [Trial] {
        let recognizer = PlateTextRecognizer(config: config)
        var trials: [Trial] = []
        if let dump { try FileManager.default.createDirectory(at: dump, withIntermediateDirectories: true) }

        for item in truth {
            guard let image = load(directory.appendingPathComponent(item.file)) else { continue }
            let nativePlateWidth = item.width / textToPlateWidth
            for target in plateWidths where Double(target) <= nativePlateWidth {
                let scale = Double(target) / nativePlateWidth
                let (buffer, textRect) = compose(image, scale: scale, text: CGRect(x: item.x, y: item.y, width: item.width, height: item.height))
                let frame = Frame(pixelBuffer: buffer, time: 0)
                let plateRect = textRect.insetBy(dx: -textRect.width * 0.2, dy: -textRect.height * 0.9)
                let center = Quad(rect: CGRect(x: textRect.midX - 0.0005, y: textRect.midY - 0.0005, width: 0.001, height: 0.001))

                var trial = Trial(file: item.file, plateWidth: target, regionFound: false, readCorrect: false, readWrong: false, strayReads: [], oracleCorrect: false, textProposalFound: false, textProposalCorrect: false, wholeFrameCorrect: false)
                for box in try await textBoxes(in: frame, tile: CGSize(width: 1280, height: 720)) where box.contains(CGPoint(x: textRect.midX, y: textRect.midY)) && box.width < textRect.width * 1.6 {
                    trial.textProposalFound = true
                    if ProcessInfo.processInfo.environment["PLATE_DEBUG"] == String(target) {
                        let outcome = PanelVerifier().examine(box, in: buffer)
                        var line = "\(item.file) w\(target) textbox \(Int(box.width * frameSize.width))x\(Int(box.height * frameSize.height)) -> "
                        if case let .panel(rect) = outcome {
                            let q = Quad(rect: rect)
                            line += String(format: "panel %dx%d aspect %.2f ", Int(rect.width * frameSize.width), Int(rect.height * frameSize.height), q.aspectRatio(imageSize: frameSize))
                            line += try await recognizer.describe(Region(quad: q, confidence: 1), in: frame).joined(separator: " | ")
                        } else { line += "\(outcome)" }
                        print(line)
                    }
                    let grown = box.insetBy(dx: -box.width * 0.2, dy: -box.height * 0.9)
                    if grown.minX >= 0, grown.minY >= 0, grown.maxX <= 1, grown.maxY <= 1,
                       let read = try await recognizer.recognize(Region(quad: Quad(rect: grown), confidence: 1), in: frame), read.text == item.text {
                        trial.textProposalCorrect = true
                    }
                }
                if plateRect.minX >= 0, plateRect.minY >= 0, plateRect.maxX <= 1, plateRect.maxY <= 1,
                   let read = try await recognizer.recognize(Region(quad: Quad(rect: plateRect), confidence: 1), in: frame) {
                    trial.oracleCorrect = read.text == item.text
                }
                if ProcessInfo.processInfo.environment["ORACLE_DEBUG"] == String(target), !trial.oracleCorrect {
                    let seen = try await recognizer.describe(Region(quad: Quad(rect: plateRect), confidence: 1), in: frame)
                    print("\(item.file) w\(target) want \(item.text): " + seen.joined(separator: " | "))
                }
                for region in try await detector.detect(in: frame) {
                    let onPlate = region.quad.contains(center) && region.quad.boundingBox.width < plateRect.width * 2.2
                    if onPlate { trial.regionFound = true }
                    guard let read = try await recognizer.recognize(region, in: frame) else { continue }
                    if onPlate {
                        if read.text == item.text { trial.readCorrect = true } else {
                            trial.readWrong = true
                            if ProcessInfo.processInfo.environment["WRONG_DEBUG"] != nil { print("WRONG \(item.file) w\(target): read \(read.text) want \(item.text)") }
                        }
                    } else if read.text != item.text {
                        trial.strayReads.append(read.text)
                    } else {
                        trial.readCorrect = true
                    }
                }

                var request = RecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                request.minimumTextHeightFraction = 0.004
                for observation in try await request.perform(on: buffer) {
                    if let string = observation.topCandidates(1).first?.string,
                       USPlateValidator.normalize(string, config: config) == item.text { trial.wholeFrameCorrect = true }
                }
                if let dump, let cg = CIContext().createCGImage(CIImage(cvPixelBuffer: buffer), from: CGRect(origin: .zero, size: frameSize)) {
                    let px = CGRect(x: plateRect.minX * frameSize.width, y: plateRect.minY * frameSize.height, width: plateRect.width * frameSize.width, height: plateRect.height * frameSize.height)
                        .insetBy(dx: -40, dy: -40).intersection(CGRect(origin: .zero, size: frameSize))
                    if let crop = cg.cropping(to: px) {
                        write(crop, to: dump.appendingPathComponent("\(item.file.dropLast(4))_w\(target)_\(trial.regionFound ? "R" : "-")\(trial.readCorrect ? "C" : "-").jpg"))
                    }
                }
                trials.append(trial)
            }
        }
        return trials
    }

    public static func summarize(_ trials: [Trial]) -> String {
        var lines = ["plate-width  photos  region-found  read-correct  read-wrong  oracle-read  text-box-found  text-box-read  whole-frame-text  stray-reads"]
        for (width, group) in Dictionary(grouping: trials, by: \.plateWidth).sorted(by: { $0.key < $1.key }) {
            func pct(_ test: (Trial) -> Bool) -> String { String(format: "%5.1f%%", 100 * Double(group.filter(test).count) / Double(group.count)) }
            lines.append(String(format: "%8d px %7d ", width, group.count)
                + "      \(pct(\.regionFound))        \(pct(\.readCorrect))      \(pct(\.readWrong))       \(pct(\.oracleCorrect))          \(pct(\.textProposalFound))         \(pct(\.textProposalCorrect))            \(pct(\.wholeFrameCorrect))"
                + String(format: "  %11d", group.map(\.strayReads.count).reduce(0, +)))
        }
        return lines.joined(separator: "\n")
    }

    /// Boxes of text found by the fast text detector on overlapping tiles, normalized to the frame, top-left origin.
    static func textBoxes(in frame: Frame, tile: CGSize) async throws -> [CGRect] {
        struct TextDetector: RegionDetector {
            func detect(in frame: Frame) async throws -> [Region] {
                var request = DetectTextRectanglesRequest()
                request.reportCharacterBoxes = false
                return try await request.perform(on: frame.pixelBuffer).map {
                    let b = $0.boundingBox.cgRect
                    return Region(quad: Quad(rect: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)), confidence: $0.confidence)
                }
            }
        }
        return try await TiledRegionDetector(base: TextDetector(), tileSize: tile).detect(in: frame).map(\.quad.boundingBox)
    }

    // MARK: Helpers

    /// Scales the photo and puts it on a camera-sized frame with the plate near the middle. Returns the text box, normalized.
    static func compose(_ image: CGImage, scale: Double, text: CGRect) -> (CVPixelBuffer, CGRect) {
        let scaledText = CGRect(x: text.minX * scale, y: text.minY * scale, width: text.width * scale, height: text.height * scale)
        // Offset so the plate lands at the frame's centre; whatever falls outside the frame is cut off.
        let dx = frameSize.width / 2 - scaledText.midX, dy = frameSize.height / 2 - scaledText.midY
        let photo = CIImage(cgImage: image)
            .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1.0])
        let height = Double(image.height) * scale
        // Core Image has its origin at the bottom-left.
        let placed = photo.transformed(by: CGAffineTransform(translationX: dx, y: frameSize.height - height - dy))
        let extent = CGRect(origin: .zero, size: frameSize)
        let canvas = CIImage(color: CIColor(red: 0.35, green: 0.36, blue: 0.38)).cropped(to: extent)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(frameSize.width), Int(frameSize.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &buffer)
        CIContext().render(placed.composited(over: canvas).cropped(to: extent), to: buffer!, bounds: extent, colorSpace: CGColorSpaceCreateDeviceRGB())
        let rect = CGRect(x: (scaledText.minX + dx) / frameSize.width, y: (scaledText.minY + dy) / frameSize.height,
                          width: scaledText.width / frameSize.width, height: scaledText.height / frameSize.height)
        return (buffer!, rect)
    }

    public static func load(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func resize(_ image: CGImage, height: Int) -> CGImage {
        let scale = Double(height) / Double(image.height)
        let scaled = CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return CIContext().createCGImage(scaled, from: scaled.extent) ?? image
    }

    public static func write(_ image: CGImage, to url: URL) {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        CGImageDestinationFinalize(destination)
    }
}
