import CoreGraphics
import CoreImage
import Foundation

/// Reads a plate from pictures of it taken earlier, with no hurry.
///
/// While driving, a plate that cannot be confirmed in time is kept as a few pictures. This goes back over them:
/// each picture is read at two sizes, which must agree, and enough pictures must then agree with each other.
public struct StillPlateReader: Sendable {
    public struct Result: Sendable, Equatable {
        public let text: String
        public let confidence: Double
        /// How many of the pictures gave this text.
        public let agreeing: Int
    }

    private let recognizer: PlateTextRecognizer
    private let config: PlateConfig
    /// Pictures that must give the same text. One is enough only when the person asked for the relaxed mode.
    public let minimumAgreeing: Int
    /// The plate reader, when the app has it. Pictures are then read the way live frames are: a picture counts when the
    /// plate reader is sure of every character, and the system's recogniser is asked whether it reads the same.
    private let plateReader: OtherPlateReader?
    /// Of the agreeing pictures, how many the system's recogniser must have read the same way, and how many for a
    /// doubtful number (all digits, or with an I, O or Q; see `PlateVoter.isDoubtful`).
    public let minimumEndorsed: Int
    public let doubtfulEndorsed: Int
    /// Whether a sure picture is backed by another that reads the same but for one character put in place of another
    /// (`decide`). The default since 2026-12-20, evening; off for comparing with before.
    public var nearAgreement = true

    public init(config: PlateConfig = .forModel, minimumAgreeing: Int = 2, plateReader: OtherPlateReader? = nil,
                minimumEndorsed: Int = 0, doubtfulEndorsed: Int = 1) {
        self.config = config
        self.recognizer = PlateTextRecognizer(config: config)
        self.minimumAgreeing = max(1, minimumAgreeing)
        self.plateReader = plateReader
        self.minimumEndorsed = max(0, minimumEndorsed)
        self.doubtfulEndorsed = max(0, doubtfulEndorsed)
    }

    public func read(_ pictures: [CGImage]) async throws -> Result? {
        if let plateReader { return try await readWithPlateReader(pictures, plateReader) }
        var texts: [String] = []
        var confidences: [String: [Float]] = [:]
        for picture in pictures {
            guard let first = try await recognizer.read(Self.resized(picture, height: config.cropHeight)) else { continue }
            // The same picture at another size: text recognition rarely makes the same mistake twice.
            if let height = config.secondOpinionHeight {
                guard try await recognizer.read(Self.resized(picture, height: height))?.text == first.text else { continue }
            }
            texts.append(first.text)
            confidences[first.text, default: []].append(first.confidence)
        }
        return Self.decide(texts, confidences: confidences, endorsed: [:], minimumAgreeing: minimumAgreeing, minimumEndorsed: 0, doubtfulEndorsed: 0)
    }

    /// On driving footage the pictures read by the system's recogniser alone were wrong 13 times in 22: clearance
    /// signs ("15FT4IN"), street signs, a car's badge. The plate reader is rarely sure of those.
    private func readWithPlateReader(_ pictures: [CGImage], _ plateReader: OtherPlateReader) async throws -> Result? {
        var texts: [String] = []
        var confidences: [String: [Float]] = [:]
        var endorsed: [String: Int] = [:]
        var doubtful: [String] = []
        let sure = Float(config.secondReaderConfidence ?? 0.9)
        for picture in pictures {
            let crop = Self.resized(picture, height: config.cropHeight)
            guard let theirs = try await plateReader(crop), let text = USPlateValidator.normalize(theirs.text, config: config) else { continue }
            guard theirs.confidence >= sure else {
                if theirs.confidence >= Self.backingConfidence { doubtful.append(text) }
                continue
            }
            texts.append(text)
            confidences[text, default: []].append(theirs.confidence)
            let recognizer = self.recognizer
            let system = try await Turnstile.offLoopText.alone { try await recognizer.read(crop)?.text }
            if system == text { endorsed[text, default: 0] += 1 }
        }
        return Self.decide(texts, confidences: confidences, endorsed: endorsed, minimumAgreeing: minimumAgreeing,
                           minimumEndorsed: minimumEndorsed, doubtfulEndorsed: doubtfulEndorsed, lessSure: nearAgreement ? doubtful : [])
    }

    /// The least sure a picture's reading may be to back a sure one (`decide`).
    static let backingConfidence: Float = 0.5

    /// Whether `other` reads as `text` but for one character put in place of another: the same length, one place apart.
    /// Not a character more or less: of two such readings the surer can be the one that lost a character ("5KC200" for
    /// 5KC3200, on the phone, 2026-12-20).
    /// Whether `text` is `other` with one character left out.
    static func oneShorter(_ text: String, than other: String) -> Bool {
        guard other.count == text.count + 1 else { return false }
        let o = Array(other)
        return o.indices.contains { index in String(o[..<index] + o[(index + 1)...]) == text }
    }

    static func oneSwapApart(_ text: String, _ other: String) -> Bool {
        text.count == other.count && zip(text, other).filter { $0 != $1 }.count == 1
    }

    static func decide(_ texts: [String], confidences: [String: [Float]], endorsed: [String: Int], minimumAgreeing: Int,
                       minimumEndorsed: Int, doubtfulEndorsed: Int, lessSure: [String] = []) -> Result? {
        var counts = Dictionary(grouping: texts, by: { $0 }).mapValues(\.count)
        // A single sure picture is backed by a less sure one (0.5 or more) that reads the same but for one character put in
        // place of another, as two pictures agreeing: on the phone a plate read 862AWM1 at 1.00 and 862AMM1 at 0.72 was
        // left unread. Only when nothing else was read surely, for a number with a digit in it, and not in Steady: there it
        // recorded the ALL WAY sign under a stop sign on the fresh clips, its first wrong record in two. (2026-12-20, evening)
        if minimumEndorsed == 0, counts.count == 1, let only = counts.first, only.value == 1, only.key.contains(where: \.isNumber),
           lessSure.contains(where: { Self.oneSwapApart(only.key, $0) }) {
            counts[only.key] = 2
        }
        guard let best = counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return nil }
        // One sure picture is enough when the system's recogniser read the same number from it and no picture was sure of
        // another: two readers that agree, as frames are counted live. A plate passing close to another often leaves one
        // clean picture and one of both plates together. (2026-12-20)
        // Not in Steady (minimumEndorsed > 0): there it recorded 3 more of 134 plates and one thing that was no plate, over
        // the 2% red line.
        let endorsedAlone = minimumEndorsed == 0 && best.value == 1 && counts.count == 1 && endorsed[best.key, default: 0] >= 1
        guard best.value >= minimumAgreeing || endorsedAlone else { return nil }
        // A number read from pictures alone holds a digit: signs under stop signs ("ALL WAY") and street names read as
        // cleanly as plates. A plate of letters only is still recorded from the live frames. (2026-12-20, evening)
        guard best.key.contains(where: \.isNumber) else { return nil }
        // A less sure picture that reads the same number with one character more: the surer one may have lost it, as
        // 5KC200 for 5KC3200 on the phone. Neither is recorded. (2026-12-20, evening)
        guard !lessSure.contains(where: { Self.oneShorter(best.key, than: $0) }) else { return nil }
        // Two different texts each seen often enough means nobody knows which is right.
        guard counts.filter({ $0.key != best.key && $0.value >= minimumAgreeing }).isEmpty else { return nil }
        let needed = PlateVoter.isDoubtful(best.key) ? max(minimumEndorsed, doubtfulEndorsed) : minimumEndorsed
        guard endorsed[best.key, default: 0] >= needed else { return nil }
        let sure = confidences[best.key]!
        let recognizerConfidence = Double(sure.reduce(0, +)) / Double(sure.count)
        return Result(text: best.key, confidence: recognizerConfidence * Double(sure.count) / Double(texts.count), agreeing: best.value)
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func resized(_ image: CGImage, height: Int) -> CGImage {
        guard image.height != height, image.height > 0 else { return image }
        let scale = CGFloat(height) / CGFloat(image.height)
        let scaled = CIImage(cgImage: image).applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1.0])
        return context.createCGImage(scaled, from: scaled.extent.integral) ?? image
    }
}
