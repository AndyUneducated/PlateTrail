import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import PlateKit
import UniformTypeIdentifiers
import Vision

/// Turns clean pictures of single real plates into training data for the character reader. The number and each
/// character's box are taken from the system's recognition of the clean picture, where it is at its most reliable;
/// the reader is then trained on worn copies (small, soft, smeared), so it learns real plate lettering as the camera sees it.
public enum PlateLabeler {
    static let size = CGSize(width: 416, height: 208)
    static let context = CIContext()

    struct Mark { let label: String; let box: CGRect }   // box in 0...1, origin top-left

    /// The plate's number with a box per character, or nil when it cannot be labelled with confidence.
    /// The system's recognition reads the number but only boxes whole lines; the character reader boxes each character
    /// but mislabels some. So the boxes are the reader's and the labels are the system's, and a plate is used only
    /// when the two count the same number of characters.
    static func marks(on plate: CGImage, reader: CharacterReader) async throws -> [Mark]? {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let lines = try await request.perform(on: plate)
        // The number is the tallest line of text on a plate.
        guard let line = lines.max(by: { $0.boundingBox.cgRect.height < $1.boundingBox.cgRect.height }),
              line.boundingBox.cgRect.height > 0.28, let best = line.topCandidates(1).first, best.confidence >= 0.9,
              let text = USPlateValidator.normalize(best.string, config: .forModel), (4...8).contains(text.count),
              let reading = try await reader.read(plate), reading.characters.count == text.count else { return nil }
        // The reader's boxes must lie on the line the system read.
        let row = line.boundingBox.cgRect
        let band = CGRect(x: row.minX - 0.05, y: 1 - row.maxY - 0.08, width: row.width + 0.1, height: row.height + 0.16)
        guard reading.characters.allSatisfy({ band.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }) else { return nil }
        // Boxes that pile up, or one far wider than the rest, mean the reader boxed something other than single characters.
        let widths = reading.characters.map(\.box.width).sorted(), typical = widths[widths.count / 2]
        for (a, b) in zip(reading.characters, reading.characters.dropFirst()) where a.box.intersection(b.box).width > 0.3 * min(a.box.width, b.box.width) { return nil }
        guard reading.characters.allSatisfy({ $0.box.width < 1.7 * typical }) else { return nil }
        return zip(text, reading.characters).map { Mark(label: String($0), box: $1.box) }
    }

    static func worn(_ image: CGImage, using generator: inout SystemRandomNumberGenerator) -> (CGImage, CGRect)? {
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b, using: &generator) }
        func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &generator) < p }
        // A slightly different framing each time.
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let frame = CGRect(x: between(0, 0.05) * w, y: between(0, 0.06) * h, width: w * between(0.9, 0.95), height: h * between(0.88, 0.94)).integral
        guard let cut = image.cropping(to: frame) else { return nil }
        var picture = CIImage(cgImage: cut).transformed(by: CGAffineTransform(scaleX: size.width / frame.width, y: size.height / frame.height))
        let extent = CGRect(origin: .zero, size: size)
        if chance(0.8) {
            let scale = between(0.18, 0.8)
            picture = picture.transformed(by: CGAffineTransform(scaleX: scale, y: scale)).samplingLinear().transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        }
        if chance(0.5) { picture = picture.clampedToExtent().applyingGaussianBlur(sigma: Double(between(0.3, 2.0))).cropped(to: extent) }
        if chance(0.3) { picture = picture.clampedToExtent().applyingFilter("CIMotionBlur", parameters: ["inputRadius": between(2, 8), "inputAngle": between(0, .pi)]).cropped(to: extent) }
        picture = picture.applyingFilter("CIColorControls", parameters: ["inputBrightness": between(-0.2, 0.15), "inputContrast": between(0.65, 1.3), "inputSaturation": between(0.4, 1.3)])
        guard let result = context.createCGImage(picture, from: extent) else { return nil }
        return (result, CGRect(x: frame.minX / w, y: frame.minY / h, width: frame.width / w, height: frame.height / h))
    }

    /// Copies of each state's plates as the camera would deliver them: small, soft, off-colour, sometimes with a dealer's
    /// frame over the top and bottom edges, where the state's name is. One folder per state, for the state recognizer.
    public static func wearForLooks(from folders: URL, to output: URL, copies: Int) throws -> Int {
        try? FileManager.default.removeItem(at: output)
        var generator = SystemRandomNumberGenerator()
        var written = 0
        for state in try FileManager.default.contentsOfDirectory(atPath: folders.path).sorted() where state.count == 2 {
            let target = output.appendingPathComponent(state)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            for file in try FileManager.default.contentsOfDirectory(atPath: folders.appendingPathComponent(state).path).sorted() where file.hasSuffix(".jpg") {
                guard let plate = StillExperiment.load(folders.appendingPathComponent(state).appendingPathComponent(file)) else { continue }
                StillExperiment.write(plate, to: target.appendingPathComponent(file))
                for copy in 0..<copies {
                    guard let (picture, _) = worn(plate, using: &generator),
                          let ctx = CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                    let w = CGFloat(picture.width), h = CGFloat(picture.height)
                    // A slight turn and shear: flattening is never exact.
                    ctx.setFillColor(CGColor(gray: CGFloat.random(in: 0...1, using: &generator), alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                    ctx.translateBy(x: w / 2, y: h / 2)
                    ctx.rotate(by: CGFloat.random(in: -0.07...0.07, using: &generator))
                    let scale = CGFloat.random(in: 0.86...1.08, using: &generator)
                    ctx.scaleBy(x: scale, y: scale * CGFloat.random(in: 0.92...1.08, using: &generator))
                    ctx.translateBy(x: -w / 2 + CGFloat.random(in: -10...10, using: &generator), y: -h / 2 + CGFloat.random(in: -8...8, using: &generator))
                    ctx.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
                    if Double.random(in: 0..<1, using: &generator) < 0.35 {
                        ctx.setFillColor(CGColor(gray: CGFloat.random(in: 0...0.5, using: &generator), alpha: 1))
                        let top = h * CGFloat.random(in: 0.06...0.2, using: &generator), bottom = h * CGFloat.random(in: 0.06...0.2, using: &generator)
                        if Bool.random(using: &generator) { ctx.fill(CGRect(x: -20, y: h - top, width: w + 40, height: top + 20)) }
                        if Bool.random(using: &generator) { ctx.fill(CGRect(x: -20, y: -20, width: w + 40, height: bottom + 20)) }
                    }
                    if let result = ctx.makeImage() { StillExperiment.write(result, to: target.appendingPathComponent("\(file.dropLast(4))-w\(copy).jpg")); written += 1 }
                }
            }
        }
        return written
    }

    /// Writes a Create ML object-detection dataset: `copies` worn versions of every plate that could be labelled.
    public static func build(from folders: URL, to output: URL, copies: Int, reader: CharacterReader) async throws -> (plates: Int, labelled: Int, pictures: Int) {
        try? FileManager.default.removeItem(at: output)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var generator = SystemRandomNumberGenerator()
        var entries: [[String: Any]] = []
        var plates = 0, labelled = 0
        for state in try FileManager.default.contentsOfDirectory(atPath: folders.path).sorted() where state.count == 2 {
            for file in try FileManager.default.contentsOfDirectory(atPath: folders.appendingPathComponent(state).path).sorted() where file.hasSuffix(".jpg") {
                guard let plate = StillExperiment.load(folders.appendingPathComponent(state).appendingPathComponent(file)) else { continue }
                plates += 1
                guard let marks = try await marks(on: plate, reader: reader) else { continue }
                labelled += 1
                for copy in 0..<copies {
                    guard let (picture, frame) = worn(plate, using: &generator) else { continue }
                    let name = "\(state)-\(file.dropLast(4))-\(copy).jpg"
                    let destination = CGImageDestinationCreateWithURL(output.appendingPathComponent(name) as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
                    CGImageDestinationAddImage(destination, picture, [kCGImageDestinationLossyCompressionQuality: CGFloat.random(in: 0.4...0.9, using: &generator)] as CFDictionary)
                    CGImageDestinationFinalize(destination)
                    entries.append(["image": name, "annotations": marks.map { mark -> [String: Any] in
                        let x = (mark.box.midX - frame.minX) / frame.width, y = (mark.box.midY - frame.minY) / frame.height
                        return ["label": mark.label, "coordinates": ["x": x, "y": y, "width": mark.box.width / frame.width, "height": mark.box.height / frame.height]]
                    }])
                }
            }
        }
        try JSONSerialization.data(withJSONObject: entries).write(to: output.appendingPathComponent("annotations.json"))
        return (plates, labelled, entries.count)
    }
}
