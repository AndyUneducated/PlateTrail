import Foundation

import CoreGraphics
import RecognitionPipeline
import Vision

/// One single-frame reading of a plate.
public struct PlateRead: Sendable, Equatable {
    public let text: String
    public let confidence: Float
    public let quad: Quad
    /// False when only the plate reader stands behind this reading: the system's recogniser read something else or
    /// nothing. Such readings count towards a plate only once enough endorsed ones say the same.
    public let endorsed: Bool

    public init(text: String, confidence: Float, quad: Quad, endorsed: Bool = true) {
        self.text = text
        self.confidence = confidence
        self.quad = quad
        self.endorsed = endorsed
    }
}

/// Any other reader of a flattened plate, for trying one against the system's: the number as it reads it, and how
/// sure it is of its least certain character.
public typealias OtherPlateReader = @Sendable (CGImage) async throws -> (text: String, confidence: Float)?

/// What another reader is used for.
public enum OtherReaderRole: String, Sendable, Codable {
    /// Its reading is the reading, when it is sure enough. The system's text recognition is not asked.
    case instead
    /// The system's first reading counts only when the other reader reads the same number. The frame's second and
    /// third readings by the system are not taken.
    case agree
    /// The other reader's reading counts when it is sure enough, and is marked as endorsed when the system's
    /// recogniser reads the same number. How many endorsed readings a plate needs is the voter's business.
    case lead
}

/// Reads the main line of text inside a plate-shaped region.
public struct PlateTextRecognizer: ContentRecognizer {
    public typealias Content = PlateRead
    private let config: PlateConfig
    /// A second, independently trained reader. When present, a reading counts only if it reads the same number.
    private let characters: CharacterReader?
    private let verifier: PlateVerifier?
    private var other: OtherPlateReader?
    private var otherRole = OtherReaderRole.agree
    private var otherMinimumConfidence: Float = 0

    /// The same recognizer with the plate reader put to work as the settings say, or unchanged when they name no role.
    public func reading(with reader: PlateNumberReader?) -> PlateTextRecognizer {
        guard let reader, let role = config.secondReader else { return self }
        return with(other: { try await reader.read($0) }, as: role, minimumConfidence: Float(config.secondReaderConfidence ?? 0))
    }

    /// The same recognizer with another reader put to work beside or in place of the system's. For trials.
    public func with(other: @escaping OtherPlateReader, as role: OtherReaderRole, minimumConfidence: Float) -> PlateTextRecognizer {
        var copy = self
        copy.other = other
        copy.otherRole = role
        copy.otherMinimumConfidence = minimumConfidence
        return copy
    }

    /// - Parameters:
    ///   - characters: when given, a reading counts only if this second reader reads the same number.
    ///   - verifier: when given, a region that reads as a plate number is also asked "is this a plate at all?".
    public init(config: PlateConfig = .initial, agreeingWith characters: CharacterReader? = nil, verifiedBy verifier: PlateVerifier? = nil) {
        self.config = config
        self.characters = characters
        self.verifier = verifier
    }

    public func isReadable(_ region: Region, in frame: Frame) -> Bool {
        config.minimumReadingWidth.map { Double(region.quad.boundingBox.width * frame.size.width) >= $0 } ?? true
    }

    public func recognize(_ region: Region, in frame: Frame) async throws -> PlateRead? {
        if case .read(let read) = try await attempt(region, in: frame) { return read }
        return nil
    }

    /// A region whose first reading passes for a plate number, and which the verifier takes for a plate, is a plate:
    /// if the further readings then disagree, that is a near miss and not "nothing here".
    public func attempt(_ region: Region, in frame: Frame) async throws -> Attempt<PlateRead> {
        try await attempt(region, in: frame, after: [])
    }

    /// As `attempt`. When the plate reader leads and the system's recogniser has already endorsed this number in as
    /// many earlier frames as a plate needs, the system's recogniser is not asked again: its answer could no longer
    /// change what is recorded, and it is by far the slowest step.
    public func attempt(_ region: Region, in frame: Frame, after earlier: [PlateRead]) async throws -> Attempt<PlateRead> {
        let size = frame.size
        guard config.aspectRatioRange.contains(Double(region.quad.aspectRatio(imageSize: size))) else { return .nothing }
        // Too small to read yet costs nothing to find out, and the plate is growing: it must not be made to wait.
        guard isReadable(region, in: frame) else { return .notYet }
        if let margin = config.frameEdgeMargin {
            let box = region.quad.boundingBox
            guard box.minX >= margin, box.minY >= margin, box.maxX <= 1 - margin, box.maxY <= 1 - margin else { return .nothing }
        }
        let flattening = StallRecorder.enter("flatten")
        let flat = PerspectiveCropper.crop(region.quad, from: frame.pixelBuffer, outputHeight: config.cropHeight)
        StallRecorder.leave("flatten", flattening)
        guard let crop = flat else { return .nothing }
        if let other, otherRole == .lead {
            if let verifier {
                guard let look = PlateVerifier.cutOut(region.quad, from: frame.pixelBuffer), try await verifier.isPlate(look) else {
                    PlateTrace.note(.init(time: frame.time, quad: region.quad, step: "verifier", reader: nil, readerConfidence: nil, system: [], systemAccepted: []))
                    return .nothing
                }
            }
            let box = PlateTrace.isOn ? PlateTrace.SlotBox() : nil
            func trace(_ step: String, reader: (text: String, confidence: Float)? = nil, system: SystemReading? = nil) {
                PlateTrace.note({
                    var look = PlateTrace.Look(time: frame.time, quad: region.quad, step: step, reader: reader?.text, readerConfidence: reader?.confidence,
                                               system: system?.offered ?? [], systemAccepted: system?.accepted.map(\.text) ?? [])
                    if let slots = box?.slots {
                        let top = slots.map { row in row.indices.sorted { row[$0] > row[$1] }.prefix(3) }
                        look.slotCharacters = top.map { String($0.map { PlateNumberReader.alphabet[$0] }) }
                        look.slotProbabilities = zip(slots, top).map { row, best in best.map { row[$0] } }
                    }
                    return look
                }())
            }
            let answer = try await PlateTrace.$box.withValue(box) { try await other(crop) }
            guard let theirs = answer, let text = USPlateValidator.normalize(theirs.text, config: config) else { trace("no reading", reader: answer); return .nothing }
            // Only a reading that would count either way is spared the question, and the oldest reading is left out
            // because the voter drops it once this one is added.
            // A number that needs no endorsement at all is never put to the system's recogniser while the plate reader is sure of it.
            if let asked = config.minimumEndorsedReadings, theirs.confidence >= otherMinimumConfidence,
               earlier.suffix(PlateVoter.window - 1).count(where: { $0.endorsed && $0.text == text })
                >= (config.doubtfulEndorsedReadings.map { PlateVoter.isDoubtful(text) ? max($0, asked) : asked } ?? asked) {
                StallRecorder.leave("system text, spared", StallRecorder.enter("system text, spared"))
                trace("spared", reader: (text, theirs.confidence))
                return .read(PlateRead(text: text, confidence: theirs.confidence, quad: region.quad, endorsed: false))
            }
            // A plate the system's recogniser has failed on several times running is left to the plate reader, and the
            // system's is tried again only now and then: the plate may have come close enough for it since.
            if let patience = config.systemPatience, patience > 0, theirs.confidence >= otherMinimumConfidence {
                let run = earlier.reversed().prefix { !$0.endorsed }.count
                if run >= patience, (run - patience) % max(1, config.systemRetryEvery ?? 4) != max(1, config.systemRetryEvery ?? 4) - 1 {
                    StallRecorder.leave("system text, left out", StallRecorder.enter("system text, left out"))
                    trace("left out", reader: (text, theirs.confidence))
                    return .read(PlateRead(text: text, confidence: theirs.confidence, quad: region.quad, endorsed: false))
                }
            }
            // The system's recogniser endorses the number when it is among the first few it offers for the line.
            let offers = max(1, config.systemCandidates ?? 1)
            // General text recognition wants room around a line; the plate reader wants none.
            var systemCrop = crop, systemLimits = config
            if let padding = config.systemPadding {
                guard let roomy = PerspectiveCropper.crop(region.quad.scaled(width: 1 + 2 * padding, height: 1 + 2 * padding).clampedToImage, from: frame.pixelBuffer,
                                                          outputHeight: config.systemHeight ?? config.cropHeight) else { return .nearly }
                let grow = 1 + 2 * padding
                systemCrop = roomy
                systemLimits.minimumTextHeightRatio = config.minimumTextHeightRatio / grow
                systemLimits.minimumTextWidthRatio = config.minimumTextWidthRatio / grow
                systemLimits.maximumTextSideMargin = (config.maximumTextSideMargin + padding) / grow
            }
            let system = try await readCandidates(systemCrop, count: PlateTrace.isOn ? max(offers, 5) : offers, limits: systemLimits)
            if let same = system.accepted.first(where: { $0.rank < offers && $0.text == text }) {
                trace("endorsed", reader: (text, theirs.confidence), system: system)
                return .read(PlateRead(text: text, confidence: min(same.confidence, theirs.confidence), quad: region.quad))
            }
            guard theirs.confidence >= otherMinimumConfidence else { trace("unsure", reader: (text, theirs.confidence), system: system); return .nearly }
            trace("unendorsed", reader: (text, theirs.confidence), system: system)
            return .read(PlateRead(text: text, confidence: theirs.confidence, quad: region.quad, endorsed: false))
        }
        if let other, otherRole == .instead {
            // The other reader always offers something, so what keeps a guard rail out is the verifier, asked first.
            if let verifier {
                guard let look = PlateVerifier.cutOut(region.quad, from: frame.pixelBuffer), try await verifier.isPlate(look) else { return .nothing }
            }
            guard let theirs = try await other(crop), let text = USPlateValidator.normalize(theirs.text, config: config) else { return .nothing }
            guard theirs.confidence >= otherMinimumConfidence else { return .nearly }
            return .read(PlateRead(text: text, confidence: theirs.confidence, quad: region.quad))
        }
        // The cheap reader first, when the settings say so: what it is unsure of is not worth the expensive one's time.
        var theirs: (text: String, confidence: Float)?
        if let other, let floor = config.secondReaderFloor {
            guard let early = try await other(crop), early.confidence >= Float(floor), USPlateValidator.normalize(early.text, config: config) != nil else { return .nothing }
            theirs = early
        }
        guard let first = try await read(crop) else { return .nothing }
        // Asked only once the text passes for a plate number, so most frames never pay for it.
        if let verifier {
            guard let look = PlateVerifier.cutOut(region.quad, from: frame.pixelBuffer),
                  try await verifier.isPlate(look) else { return .nothing }
        }
        if let other {
            if theirs == nil { theirs = try await other(crop) }
            guard let theirs, theirs.confidence >= otherMinimumConfidence,
                  USPlateValidator.normalize(theirs.text, config: config) == first.text else { return .nearly }
            return .read(PlateRead(text: first.text, confidence: min(first.confidence, theirs.confidence), quad: region.quad))
        }
        // The further readings are independent of each other, so they run at the same time.
        let buffer = frame.pixelBuffer
        // Padding and trimming follow the plate's own edges, so a tilted plate is treated like a level one.
        let wide: Quad? = config.secondOpinionHeight.map { _ in
            guard let padding = config.secondOpinionPadding else { return region.quad }
            return region.quad.scaled(width: 1 + 2 * padding, height: 1 + 2 * padding).clampedToImage
        }
        let trimmed: Quad? = config.trimmedOpinionInset.map { region.quad.scaled(width: 1 - 2 * $0, height: 1) }
        // Taking turns: which of the two extra readings this frame gets depends on when the frame was taken,
        // so across consecutive frames a plate gets both.
        var useWide = wide != nil, useTrimmed = trimmed != nil
        if config.alternateOpinions == true, useWide, useTrimmed {
            // Scrambled, not simply odd and even: a steady frame rate could otherwise land on the same turn every time.
            let turn = (UInt64(max(0, frame.time) * 10_000) &* 0x9E37_79B9_7F4A_7C15) >> 63 == 0
            useWide = turn
            useTrimmed = !turn
        }
        let wideCrop = useWide ? wide.flatMap { quad in config.secondOpinionHeight.flatMap { PerspectiveCropper.crop(quad, from: buffer, outputHeight: $0) } } : nil
        let trimmedCrop = useTrimmed ? trimmed.flatMap { PerspectiveCropper.crop($0, from: buffer, outputHeight: config.cropHeight) } : nil
        if useWide, wideCrop == nil { return .nearly }
        if useTrimmed, trimmedCrop == nil { return .nearly }
        var wideConfig = config
        if config.wideOpinionAllowsForPadding == true, let padding = config.secondOpinionPadding {
            // The wider crop is 1 + 2p times the plate each way: the same text is that much smaller and further from the sides.
            let grow = 1 + 2 * padding
            wideConfig.minimumTextHeightRatio = config.minimumTextHeightRatio / grow
            wideConfig.minimumTextWidthRatio = config.minimumTextWidthRatio / grow
            wideConfig.maximumTextSideMargin = (config.maximumTextSideMargin + padding) / grow
        }
        let limits = wideConfig
        async let wideText = wideCrop.asyncMap { try await self.read($0, limits: limits)?.text }
        async let trimmedText = trimmedCrop.asyncMap { try await self.read($0)?.text }
        let (second, third) = try await (wideText, trimmedText)
        if useWide, second != first.text, !(second == nil && config.wideOpinionMayAbstain == true) { return .nearly }
        if useTrimmed, third != first.text { return .nearly }
        if config.secondOpinionFast == true {
            guard try await read(crop, level: .fast)?.text == first.text else { return .nearly }
        }
        if let characters {
            // The two readers make different mistakes; O and 0 are one shape on a plate, so they count as one.
            guard let tight = PerspectiveCropper.crop(region.quad.scaled(width: 1.08, height: 1.08).clampedToImage, from: buffer, outputHeight: 208),
                  let other = try await characters.read(tight),
                  other.text.replacingOccurrences(of: "O", with: "0") == first.text.replacingOccurrences(of: "O", with: "0") else { return .nearly }
        }
        return .read(PlateRead(text: first.text, confidence: first.confidence, quad: region.quad))
    }

    /// The state named on the plate in this region, read from the smaller print around the number.
    /// The print is small: this only works when the plate is large in the picture.
    public func state(of region: Region, in frame: Frame) async throws -> USState? {
        // A taller crop than for the number, because the state's name is a fraction of the number's height.
        guard let crop = PerspectiveCropper.crop(region.quad.scaled(width: 1.08, height: 1.12).clampedToImage, from: frame.pixelBuffer, outputHeight: 420) else { return nil }
        return try await state(in: crop)
    }

    /// The state named in an already rectified picture of a plate.
    public func state(in crop: CGImage) async throws -> USState? {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeightFraction = 0.04
        let asked = request
        let lines = try await Turnstile.offLoopText.alone { try await asked.perform(on: crop).compactMap { $0.topCandidates(1).first?.string } }
        return StateNameMatcher.state(inLines: lines)
    }

    /// Everything text recognition sees in a rectified crop, for diagnosis: text, height, width and left edge as fractions of the crop.
    public func describe(_ region: Region, in frame: Frame) async throws -> [String] {
        guard let crop = PerspectiveCropper.crop(region.quad, from: frame.pixelBuffer, outputHeight: config.cropHeight) else { return ["no crop"] }
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        return try await request.perform(on: crop).map {
            String(format: "'%@' h=%.2f w=%.2f x=%.2f c=%.2f", $0.topCandidates(1).first?.string ?? "", $0.boundingBox.height, $0.boundingBox.width, $0.boundingBox.origin.x, $0.topCandidates(1).first?.confidence ?? 0)
        }
    }

    /// Where `recognize` stops for this region, in words, and the tallest line text recognition saw. For diagnosis only:
    /// it follows the same steps as `recognize` and must be kept in step with it.
    public func explain(_ region: Region, in frame: Frame) async throws -> (step: String, tallest: String?) {
        let size = frame.size
        guard config.aspectRatioRange.contains(Double(region.quad.aspectRatio(imageSize: size))) else { return ("shape", nil) }
        if let narrowest = config.minimumReadingWidth, Double(region.quad.boundingBox.width * size.width) < narrowest { return ("narrow", nil) }
        if let margin = config.frameEdgeMargin {
            let box = region.quad.boundingBox
            guard box.minX >= margin, box.minY >= margin, box.maxX <= 1 - margin, box.maxY <= 1 - margin else { return ("edge of frame", nil) }
        }
        guard let crop = PerspectiveCropper.crop(region.quad, from: frame.pixelBuffer, outputHeight: config.cropHeight) else { return ("no crop", nil) }
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = [Locale.Language(identifier: "en-US")]
        request.minimumTextHeightFraction = Float(config.minimumTextHeightRatio) * 0.5
        let observations = try await request.perform(on: crop)
        guard let main = observations.max(by: { $0.boundingBox.height < $1.boundingBox.height }), let candidate = main.topCandidates(1).first else { return ("no text", nil) }
        let raw = candidate.string
        if Double(main.boundingBox.height) < config.minimumTextHeightRatio { return ("text too short", raw) }
        if Double(main.boundingBox.height) > config.maximumTextHeightRatio { return ("text too tall", raw) }
        if Double(main.boundingBox.width) < config.minimumTextWidthRatio { return ("text too narrow", raw) }
        if Double(main.boundingBox.origin.x) > config.maximumTextSideMargin || Double(1 - main.boundingBox.origin.x - main.boundingBox.width) > config.maximumTextSideMargin { return ("text off centre", raw) }
        if candidate.confidence < config.minimumTextConfidence { return ("text unsure", raw) }
        guard let first = USPlateValidator.normalize(raw, config: config) else { return ("not a number", raw) }
        if let verifier {
            guard let look = PlateVerifier.cutOut(region.quad, from: frame.pixelBuffer), try await verifier.isPlate(look) else { return ("verifier", raw) }
        }
        guard let read = try await recognize(region, in: frame) else { return ("readings disagree", raw) }
        _ = first
        return ("read " + read.text, raw)
    }

    /// Reads an already rectified plate image.
    public func read(_ crop: CGImage, level: RecognizeTextRequest.RecognitionLevel = .accurate) async throws -> (text: String, confidence: Float)? {
        try await read(crop, level: level, limits: config)
    }

    /// As `read`, judged by the limits given: the wider second reading has its own.
    func read(_ crop: CGImage, level: RecognizeTextRequest.RecognitionLevel = .accurate, limits config: PlateConfig) async throws -> (text: String, confidence: Float)? {
        // Only the recogniser's first offer is a reading; a later one that passes is not.
        let system = try await readCandidates(crop, count: 1, level: level, limits: config)
        return system.firstPasses ? system.accepted.first.map { ($0.text, $0.confidence) } : nil
    }

    /// What the system's recogniser offers for the plate's main line.
    struct SystemReading {
        /// Its offers as written, most likely first.
        var offered: [String] = []
        /// Those that pass for a plate number, normalised, in the same order.
        var accepted: [(text: String, confidence: Float, rank: Int)] = []
        /// Whether the first offer is among the accepted.
        var firstPasses = false
    }

    /// The first `count` things the system's recogniser offers for the tallest line of a rectified plate.
    func readCandidates(_ crop: CGImage, count: Int, level: RecognizeTextRequest.RecognitionLevel = .accurate, limits config: PlateConfig) async throws -> SystemReading {
        var request = RecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = false
        request.recognitionLanguages = [Locale.Language(identifier: "en-US")]
        request.minimumTextHeightFraction = Float(config.minimumTextHeightRatio) * 0.5

        let recognising = StallRecorder.enter("system text")
        defer { StallRecorder.leave("system text", recognising) }
        let observations = try await request.perform(on: crop)
        // The plate number is the tallest line. State names and slogans are much smaller.
        guard let main = observations.max(by: { $0.boundingBox.height < $1.boundingBox.height }) else { return SystemReading() }
        let candidates = main.topCandidates(max(1, count))
        var reading = SystemReading(offered: candidates.map(\.string))
        guard Double(main.boundingBox.height) >= config.minimumTextHeightRatio,
              Double(main.boundingBox.height) <= config.maximumTextHeightRatio,
              Double(main.boundingBox.width) >= config.minimumTextWidthRatio,
              Double(main.boundingBox.origin.x) <= config.maximumTextSideMargin,
              Double(1 - main.boundingBox.origin.x - main.boundingBox.width) <= config.maximumTextSideMargin
        else { return reading }
        for (index, candidate) in candidates.enumerated() where candidate.confidence >= config.minimumTextConfidence {
            guard let text = USPlateValidator.normalize(candidate.string, config: config), !reading.accepted.contains(where: { $0.text == text }) else { continue }
            reading.accepted.append((text, candidate.confidence, index))
            if index == 0 { reading.firstPasses = true }
        }
        return reading
    }
}

private extension Optional where Wrapped: Sendable {
    /// Like `flatMap`, for a transform that awaits.
    func asyncMap<T: Sendable>(_ transform: @Sendable (Wrapped) async throws -> T?) async rethrows -> T? {
        guard let value = self else { return nil }
        return try await transform(value)
    }
}
