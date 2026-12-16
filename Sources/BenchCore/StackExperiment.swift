import CoreGraphics
import CoreImage
import Foundation
import PlateKit
import RecognitionPipeline
import Vision

/// Does a small plate read better when its last few views are laid over each other first?
///
/// Each tracked plate is cut out and flattened in every frame, as the reader does. The cut-out is read on its own,
/// and again after being averaged with the two and with the four before it, each shifted to lie on the newest.
/// Averaging aligned views cancels the noise and compression blocks that differ from frame to frame and keeps the
/// characters, which do not. Run on real footage and judged like `ReadingLog`: a plate read the same way many times
/// while large gives the answer for its readings while small.
public enum StackExperiment {
    public struct Row: Codable, Sendable {
        public var track: Int
        public var time: Double
        public var width: Double
        public var single: String?
        public var three: String?
        public var five: String?
    }

    static let size = CGSize(width: 480, height: 240)
    static let context = CIContext(options: [.cacheIntermediates: false])

    /// The cut-out brought to one size, so that views of different widths can be laid over each other.
    static func normalized(_ crop: CGImage) -> CIImage {
        let image = CIImage(cgImage: crop)
        return image.transformed(by: CGAffineTransform(scaleX: size.width / image.extent.width, y: size.height / image.extent.height))
    }

    /// `views` averaged after each is shifted to lie on the last one.
    static func stack(_ views: [CGImage]) -> CGImage? {
        guard let reference = views.last else { return nil }
        var sum = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
        let weight = 1 / CGFloat(views.count)
        for view in views {
            var shift = CGAffineTransform.identity
            if view !== reference {
                let request = VNTranslationalImageRegistrationRequest(targetedCGImage: view)
                try? VNImageRequestHandler(cgImage: reference).perform([request])
                if let found = request.results?.first as? VNImageTranslationAlignmentObservation { shift = found.alignmentTransform }
                // A shift of more than a tenth of the picture is a failed match, not a movement of the plate.
                if abs(shift.tx) > size.width * 0.1 || abs(shift.ty) > size.height * 0.1 { shift = .identity }
            }
            let moved = CIImage(cgImage: view).transformed(by: shift).cropped(to: CGRect(origin: .zero, size: size))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: weight, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: weight, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: weight, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
            sum = moved.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: sum])
        }
        return context.createCGImage(sum, from: CGRect(origin: .zero, size: size))
    }

    public static func run(video: URL, stride: Int, config: PlateConfig, detector: any RegionDetector,
                           widths: ClosedRange<Double> = 45...260, perFrame: Int = 6) async throws -> [Row] {
        var tracker = RegionTracker()
        var views: [TrackID: [CGImage]] = [:]
        var rows: [Row] = []
        let reader = PlateTextRecognizer(config: config)
        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            let (matched, lost) = tracker.update(with: try await detector.detect(in: frame), at: frame.time)
            for id in lost { views[id] = nil }
            let frameWidth = Double(frame.size.width)
            let wanted = matched.filter { widths.contains(Double($0.quad.boundingBox.width) * frameWidth) && config.aspectRatioRange.contains(Double($0.quad.aspectRatio(imageSize: frame.size))) }
                .sorted { $0.quad.boundingBox.width > $1.quad.boundingBox.width }.prefix(perFrame)
            for track in wanted {
                guard let crop = PerspectiveCropper.crop(track.quad, from: frame.pixelBuffer, outputHeight: Int(size.height)),
                      let view = context.createCGImage(normalized(crop), from: CGRect(origin: .zero, size: size)) else { continue }
                var kept = views[track.id] ?? []
                kept.append(view)
                if kept.count > 5 { kept.removeFirst() }
                views[track.id] = kept
                var row = Row(track: track.id.rawValue, time: frame.time, width: Double(track.quad.boundingBox.width) * frameWidth)
                row.single = try await reader.read(view)?.text
                if kept.count >= 3, let image = stack(Array(kept.suffix(3))) { row.three = try await reader.read(image)?.text }
                if kept.count >= 5, let image = stack(kept) { row.five = try await reader.read(image)?.text }
                if row.single != nil || row.three != nil || row.five != nil || kept.count >= 5 { rows.append(row) }
            }
        }
        return rows
    }
}
