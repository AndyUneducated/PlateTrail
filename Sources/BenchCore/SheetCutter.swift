import CoreGraphics
import CoreImage
import Foundation
import PlateKit
import RecognitionPipeline
import Vision

/// Cuts a collector's sheet (many plates in a grid, each with the year it was introduced printed underneath) into
/// single plates, each named with its year. The plates are found with the same detector the app uses.
public enum SheetCutter {
    public struct Piece: Sendable {
        public var image: CGImage
        public var year: Int?
    }

    public static func cut(_ sheet: CGImage, detector: ModelRegionDetector, enlarge: CGFloat = 3) async throws -> [Piece] {
        let width = Int(CGFloat(sheet.width) * enlarge), height = Int(CGFloat(sheet.height) * enlarge)
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.interpolationQuality = .high
        ctx.draw(sheet, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let large = ctx.makeImage() else { return [] }
        let buffer = CCPDExperiment.buffer(from: large)
        let frame = Frame(pixelBuffer: buffer, time: 0)

        var plates: [CGRect] = []
        for region in try await detector.searching().detect(in: frame).sorted(by: { $0.confidence > $1.confidence }) {
            let box = region.quad.boundingBox
            let aspect = box.width * CGFloat(width) / (box.height * CGFloat(height))
            guard aspect > 1.4, aspect < 2.9, box.width > 0.12 else { continue }
            if !plates.contains(where: { $0.intersection(box).width * $0.intersection(box).height > 0.3 * box.width * box.height }) { plates.append(box) }
        }

        // The captions: a year, sometimes followed by the colours.
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        var captions: [(box: CGRect, year: Int)] = []
        for observation in try await request.perform(on: large) {
            guard let text = observation.topCandidates(1).first?.string,
                  let match = text.firstMatch(of: /^\s*((?:19|20)\d\d)\b/), let year = Int(match.1) else { continue }
            let b = observation.boundingBox.cgRect
            captions.append((CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height), year))
        }

        return plates.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }.compactMap { plate in
            let below = captions.filter { $0.box.minY > plate.maxY - plate.height * 0.1 && $0.box.minY < plate.maxY + plate.height * 0.6
                && $0.box.midX > plate.minX && $0.box.midX < plate.maxX }
                .min { $0.box.minY < $1.box.minY }
            let pixels = CGRect(x: plate.minX * CGFloat(width), y: plate.minY * CGFloat(height), width: plate.width * CGFloat(width), height: plate.height * CGFloat(height)).integral
            return large.cropping(to: pixels).map { Piece(image: $0, year: below?.year) }
        }
    }
}
