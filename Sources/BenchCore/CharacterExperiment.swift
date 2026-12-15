import CoreGraphics
import Foundation
import PlateKit
import RecognitionPipeline

/// Sets the plate character reader against the system's text recognition on the same crops: each labelled photograph is
/// scaled so its plate has a chosen width, the plate is cut out at its true place, and both read it.
public enum CharacterExperiment {
    public struct Trial: Codable, Sendable {
        public var file: String, truth: String
        public var plateWidth: Int
        /// What the system's recognition recorded after the plate rules, if anything.
        public var system: String?
        /// What the character reader made of it, if anything.
        public var characters: String?
        public var charactersConfidence: Float
    }

    /// The letter O and the digit 0 are one shape on most plates; for scoring they are one character.
    public static func fold(_ text: String) -> String { text.replacingOccurrences(of: "O", with: "0") }

    public static func run(directory: URL, truth: [StillExperiment.Truth], plateWidths: [Int], config: PlateConfig, reader: CharacterReader) async throws -> [Trial] {
        let recognizer = PlateTextRecognizer(config: config)
        var trials: [Trial] = []
        for item in truth {
            guard let image = StillExperiment.load(directory.appendingPathComponent(item.file)) else { continue }
            let nativePlateWidth = item.width / StillExperiment.textToPlateWidth
            for target in plateWidths where Double(target) <= nativePlateWidth {
                let (buffer, textRect) = StillExperiment.compose(image, scale: Double(target) / nativePlateWidth,
                                                                 text: CGRect(x: item.x, y: item.y, width: item.width, height: item.height))
                let frame = Frame(pixelBuffer: buffer, time: 0)
                let plateRect = textRect.insetBy(dx: -textRect.width * 0.2, dy: -textRect.height * 0.9)
                guard plateRect.minX >= 0, plateRect.minY >= 0, plateRect.maxX <= 1, plateRect.maxY <= 1 else { continue }
                let region = Region(quad: Quad(rect: plateRect), confidence: 1)
                var trial = Trial(file: item.file, truth: item.text, plateWidth: target, system: nil, characters: nil, charactersConfidence: 0)
                trial.system = try await recognizer.recognize(region, in: frame)?.text
                // The reader is given what the app would give it: the plate itself, flattened, with a small margin.
                // A plate is about twice as wide as tall and its number spans about four fifths of it.
                let frameAspect = StillExperiment.frameSize.width / StillExperiment.frameSize.height
                let plateWidth = textRect.width / StillExperiment.textToPlateWidth * 1.08
                let tight = CGRect(x: textRect.midX - plateWidth / 2, y: textRect.midY - plateWidth * frameAspect / 4, width: plateWidth, height: plateWidth * frameAspect / 2)
                    .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                if let crop = PerspectiveCropper.crop(Quad(rect: tight), from: buffer, outputHeight: 208), let reading = try await reader.read(crop) {
                    trial.characters = reading.text
                    trial.charactersConfidence = reading.confidence
                    if let dump = ProcessInfo.processInfo.environment["CHARS_DUMP"], target == 160 {
                        // The crop as the reader saw it, with its marks drawn on.
                        let w = crop.width, h = crop.height
                        if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                            ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
                            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)); ctx.setLineWidth(1)
                            for c in reading.characters {
                                ctx.stroke(CGRect(x: c.box.minX * CGFloat(w), y: (1 - c.box.maxY) * CGFloat(h), width: c.box.width * CGFloat(w), height: c.box.height * CGFloat(h)))
                            }
                            if let marked = ctx.makeImage() { StillExperiment.write(marked, to: URL(fileURLWithPath: dump).appendingPathComponent("\(item.file.dropLast(4))-\(reading.text).jpg")) }
                        }
                    }
                }
                trials.append(trial)
            }
        }
        return trials
    }

    public static func summarize(_ trials: [Trial], minimumConfidence: Float = 0) -> String {
        var lines = ["width  plates | system: right wrong none | characters: right wrong none | both agree: right wrong | either right"]
        func row(_ name: String, _ group: [Trial]) {
            func right(_ text: String?, _ t: Trial) -> Bool { text.map { fold($0) == fold(t.truth) } ?? false }
            let chars: [String?] = group.map { $0.charactersConfidence >= minimumConfidence ? $0.characters : nil }
            let systemRight = group.filter { right($0.system, $0) }.count
            let systemNone = group.filter { $0.system == nil }.count
            let charsRight = zip(group, chars).filter { right($1, $0) }.count
            let charsNone = chars.filter { $0 == nil }.count
            let agree = zip(group, chars).filter { t, c in t.system != nil && c != nil && fold(t.system!) == fold(c!) }
            let agreeRight = agree.filter { right($0.0.system, $0.0) }.count
            let either = zip(group, chars).filter { right($0.system, $0) || right($1, $0) }.count
            lines.append(String(format: "%5@ %7d | %13d %5d %4d | %17d %5d %4d | %17d %5d | %6d", name as NSString, group.count,
                                systemRight, group.count - systemRight - systemNone, systemNone,
                                charsRight, group.count - charsRight - charsNone, charsNone, agreeRight, agree.count - agreeRight, either))
        }
        for width in Set(trials.map(\.plateWidth)).sorted() { row(String(width), trials.filter { $0.plateWidth == width }) }
        row("all", trials)
        return lines.joined(separator: "\n")
    }
}
