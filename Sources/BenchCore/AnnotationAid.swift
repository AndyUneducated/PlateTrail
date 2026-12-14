import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import PlateKit
import RecognitionPipeline
import UniformTypeIdentifiers
import Vision

/// Helps a person annotate a video and shows where the rectangle approach loses plates.
///
/// It reads all text in the whole frame, with no notion of plates, keeps strings shaped like a plate number,
/// and saves a picture of each so a person can confirm or reject it. For each such string it also records
/// whether the rectangle detector found a region around it and what the plate reader made of that region.
public enum AnnotationAid {
    public struct Hit: Codable, Sendable {
        public var time: Double
        public var text: String
        public var confidence: Float
        /// Text box in normalized top-left coordinates.
        public var x: Double, y: Double, width: Double, height: Double
        public var pixelHeight: Double
        /// Whether a detected rectangle surrounds this text.
        public var regionFound: Bool
        /// What the plate reader returned for that rectangle, if anything.
        public var regionRead: String?
        public var image: String?
    }

    public static func run(video: URL, every seconds: Double, from start: Double, to end: Double, config: PlateConfig, imagesTo directory: URL?) async throws -> [Hit] {
        let source = VideoFileSource(url: video)
        let detector = RectangleRegionDetector(config: config)
        let recognizer = PlateTextRecognizer(config: config)
        var loose = config
        loose.lengthRange = 3...8
        var hits: [Hit] = []
        var nextTime = start
        let context = CIContext()
        if let directory { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }

        for try await frame in source.frames() {
            if frame.time > end { break }
            guard frame.time >= nextTime else { continue }
            nextTime = frame.time + seconds

            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.minimumTextHeightFraction = 0.008
            let observations = try await request.perform(on: frame.pixelBuffer)
            let regions = try await detector.detect(in: frame)
            var reads: [(Region, String?)] = []
            for region in regions {
                reads.append((region, try await recognizer.recognize(region, in: frame)?.text))
            }

            for observation in observations {
                guard let candidate = observation.topCandidates(1).first,
                      let text = USPlateValidator.normalize(candidate.string, config: loose) else { continue }
                let box = observation.boundingBox.cgRect
                let rect = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
                let center = Quad(rect: CGRect(x: rect.midX - 0.0005, y: rect.midY - 0.0005, width: 0.001, height: 0.001))
                let around = reads.first { $0.0.quad.contains(center) && $0.0.quad.boundingBox.width < rect.width * 3 }

                var name: String?
                if let directory {
                    name = String(format: "%07.2f_%@.jpg", frame.time, text)
                    let size = frame.size
                    let grown = rect.insetBy(dx: -rect.width * 0.8, dy: -rect.height * 2.0)
                    let pixels = CGRect(x: grown.minX * size.width, y: (1 - grown.maxY) * size.height, width: grown.width * size.width, height: grown.height * size.height)
                        .intersection(CGRect(origin: .zero, size: size))
                    let image = CIImage(cvPixelBuffer: frame.pixelBuffer).cropped(to: pixels)
                    let scale = max(1, 220 / pixels.height)
                    let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                    if let cg = context.createCGImage(scaled, from: scaled.extent) {
                        write(cg, to: directory.appendingPathComponent(name!))
                    }
                }
                hits.append(Hit(time: frame.time, text: text, confidence: candidate.confidence,
                                x: rect.minX, y: rect.minY, width: rect.width, height: rect.height,
                                pixelHeight: rect.height * frame.size.height,
                                regionFound: around != nil, regionRead: around?.1, image: name))
            }
        }
        return hits
    }

    /// Saves evenly spaced, downscaled frames so a person can look for plates the text reader missed.
    public static func frames(video: URL, every seconds: Double, from start: Double, to end: Double, maxWidth: CGFloat, to directory: URL) async throws -> Int {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let context = CIContext()
        var nextTime = start, count = 0
        for try await frame in VideoFileSource(url: video).frames() {
            if frame.time > end { break }
            guard frame.time >= nextTime else { continue }
            nextTime = frame.time + seconds
            let scale = min(1, maxWidth / frame.size.width)
            let image = CIImage(cvPixelBuffer: frame.pixelBuffer).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            if let cg = context.createCGImage(image, from: image.extent) {
                write(cg, to: directory.appendingPathComponent(String(format: "%07.2f.jpg", frame.time)))
                count += 1
            }
        }
        return count
    }

    /// Saves one region of one frame at full resolution.
    public static func crop(video: URL, at time: Double, rect: CGRect, to url: URL) async throws {
        for try await frame in VideoFileSource(url: video).frames() where frame.time >= time {
            let size = frame.size
            let pixels = CGRect(x: rect.minX * size.width, y: (1 - rect.maxY) * size.height, width: rect.width * size.width, height: rect.height * size.height)
            let image = CIImage(cvPixelBuffer: frame.pixelBuffer).cropped(to: pixels)
            if let cg = CIContext().createCGImage(image, from: image.extent) { write(cg, to: url) }
            return
        }
    }

    private static func write(_ image: CGImage, to url: URL) {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        CGImageDestinationFinalize(destination)
    }
}
