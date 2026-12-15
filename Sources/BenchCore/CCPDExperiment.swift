import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import PlateKit
import RecognitionPipeline
import Vision

/// Measures how the present pipeline copes with plates from mainland China, using the CCPD photographs,
/// whose file names carry the plate's position and its text. A measurement only: nothing in the app changes.
public enum CCPDExperiment {
    static let provinces = ["皖", "沪", "津", "渝", "冀", "晋", "蒙", "辽", "吉", "黑", "苏", "浙", "京", "闽", "赣", "鲁", "豫", "鄂", "湘", "粤", "桂", "琼", "川", "贵", "云", "藏", "陕", "甘", "青", "宁", "新", "警", "学", "O"]
    static let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZO")
    static let characters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ0123456789O")

    public struct Annotation: Sendable {
        public var file: String
        /// "base", "tilt", "blur" and so on.
        public var kind: String
        public var box: CGRect
        /// Corners in pixels: top-left, top-right, bottom-right, bottom-left.
        public var corners: [CGPoint]
        public var province: String
        /// The letters and digits after the province character.
        public var serial: String
    }

    /// Reads a CCPD file name: area-tilt-box-corners-characters-brightness-blur.
    public static func annotation(fromFileName name: String) -> Annotation? {
        let fields = name.split(separator: "-")
        guard fields.count >= 7 else { return nil }
        func points(_ text: Substring) -> [CGPoint] {
            text.split(separator: "_").compactMap { pair in
                let xy = pair.split(separator: ",").compactMap { Double($0) }
                return xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil
            }
        }
        let box = points(fields[2]), corners = points(fields[3])
        let indexes = fields[4].split(separator: "_").compactMap { Int($0) }
        guard box.count == 2, corners.count == 4, indexes.count >= 7,
              provinces.indices.contains(indexes[0]), letters.indices.contains(indexes[1]),
              indexes[2...].allSatisfy({ characters.indices.contains($0) }) else { return nil }
        // The file lists corners starting at the bottom-right and going clockwise.
        let ordered = [corners[2], corners[3], corners[0], corners[1]]
        let kind = name.split(separator: "_").drop { $0 != "ccpd" }.dropFirst().first.map(String.init) ?? "?"
        return Annotation(file: name, kind: kind,
                          box: CGRect(x: box[0].x, y: box[0].y, width: box[1].x - box[0].x, height: box[1].y - box[0].y),
                          corners: ordered, province: provinces[indexes[0]],
                          serial: String(letters[indexes[1]]) + String(indexes[2...].map { characters[$0] }))
    }

    public struct Outcome: Codable, Sendable {
        public var file: String
        public var kind: String
        public var plateWidth: Int
        /// The detector put a box on the plate.
        public var found: Bool
        /// With the plate's true corners given: the letters and digits were all read right.
        public var serialGivenCorners: Bool
        /// With the plate's true corners given: the province character was read right.
        public var provinceGivenCorners: Bool
        /// With the detector's own region: the letters and digits were all read right.
        public var serialFromDetector: Bool
        public var provinceFromDetector: Bool
    }

    public static func run(directory: URL, detector: any RegionDetector, limit: Int) async throws -> [Outcome] {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.prefix(limit)
        var outcomes: [Outcome] = []
        for file in files {
            guard let truth = annotation(fromFileName: file.lastPathComponent), let image = StillExperiment.load(file) else { continue }
            let size = CGSize(width: image.width, height: image.height)
            let frame = Frame(pixelBuffer: buffer(from: image), time: 0)
            func normalized(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / size.width, y: p.y / size.height) }
            let quad = Quad(topLeft: normalized(truth.corners[0]), topRight: normalized(truth.corners[1]),
                            bottomRight: normalized(truth.corners[2]), bottomLeft: normalized(truth.corners[3]))
            var outcome = Outcome(file: truth.file, kind: truth.kind, plateWidth: Int(truth.box.width), found: false,
                                  serialGivenCorners: false, provinceGivenCorners: false, serialFromDetector: false, provinceFromDetector: false)
            let given = try await read(quad.scaled(width: 1.06, height: 1.12).clampedToImage, in: frame)
            outcome.serialGivenCorners = given.serial == truth.serial || given.serial.hasSuffix(truth.serial)
            outcome.provinceGivenCorners = given.province == truth.province

            let truthBox = Quad(rect: CGRect(x: truth.box.minX / size.width, y: truth.box.minY / size.height, width: truth.box.width / size.width, height: truth.box.height / size.height))
            for region in try await detector.detect(in: frame) where region.quad.boundingBoxIoU(truthBox) > 0.4 || region.quad.contains(Quad(rect: CGRect(origin: truthBox.center, size: .zero))) {
                outcome.found = true
                let seen = try await read(region.quad, in: frame)
                if seen.serial == truth.serial || seen.serial.hasSuffix(truth.serial) { outcome.serialFromDetector = true }
                if seen.province == truth.province { outcome.provinceFromDetector = true }
            }
            outcomes.append(outcome)
        }
        return outcomes
    }

    /// Reads a plate region twice: as English for the letters and digits, and as Chinese for the province character.
    /// Asking for both languages at once makes the letters and digits worse, so they are read separately.
    static func read(_ quad: Quad, in frame: Frame) async throws -> (province: String?, serial: String) {
        guard let crop = PerspectiveCropper.crop(quad, from: frame.pixelBuffer, outputHeight: 200) else { return (nil, "") }
        func text(_ languages: [String]) async throws -> String {
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = languages.map { Locale.Language(identifier: $0) }
            return try await request.perform(on: crop)
                .sorted { $0.boundingBox.origin.x < $1.boundingBox.origin.x }
                .compactMap { $0.topCandidates(1).first?.string }.joined()
        }
        let chinese = try await text(["zh-Hans", "en-US"])
        let english = ProcessInfo.processInfo.environment["CCPD_ONE_PASS"] != nil ? chinese : try await text(["en-US"])
        let province = chinese.unicodeScalars.first { (0x4E00...0x9FFF).contains($0.value) }.map { String($0) }
        var serial = String(english.uppercased().unicodeScalars.filter { ("A"..."Z").contains($0) || ("0"..."9").contains($0) })
        // Read as English, the province character often comes out as a stray letter or digit in front; a mainland serial is six or seven long.
        if ProcessInfo.processInfo.environment["CCPD_ONE_PASS"] == nil, serial.count > 7 { serial = String(serial.suffix(7)) }
        return (province, serial)
    }

    static func buffer(from image: CGImage) -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &buffer)
        CIContext().render(CIImage(cgImage: image), to: buffer!)
        return buffer!
    }

    public static func summarize(_ outcomes: [Outcome]) -> String {
        func pct(_ items: [Outcome], _ test: (Outcome) -> Bool) -> String {
            items.isEmpty ? "   -  " : String(format: "%5.1f%%", 100 * Double(items.filter(test).count) / Double(items.count))
        }
        var lines = ["kind        photos  found   serial(true corners)  province(true corners)  serial(detector)  province(detector)"]
        func row(_ name: String, _ items: [Outcome]) -> String {
            name.padding(toLength: 11, withPad: " ", startingAt: 0) + String(format: "%6d  ", items.count)
                + "\(pct(items, \.found))        \(pct(items, \.serialGivenCorners))                \(pct(items, \.provinceGivenCorners))            \(pct(items, \.serialFromDetector))             \(pct(items, \.provinceFromDetector))"
        }
        for (kind, items) in Dictionary(grouping: outcomes, by: \.kind).sorted(by: { $0.value.count > $1.value.count }) { lines.append(row(kind, items)) }
        lines.append(row("ALL", outcomes))
        return lines.joined(separator: "\n")
    }
}
