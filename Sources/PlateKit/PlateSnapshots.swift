import CoreGraphics
import Foundation
import RecognitionPipeline

/// When a plate that is not settled yet goes into the trip as a picture, and which pictures of it are kept to be read
/// later. Shared by the app and the test bench, so that what is measured is what runs.
///
/// A plate flies into the list as soon as it is known to be a plate, not when its number is known: the number fills
/// in afterwards, from the live frames if they settle it, or from the kept pictures once the plate has gone.
public struct PictureRules: Sendable, Equatable {
    /// Pictures are kept from this width in pixels. Below it nobody can read a plate.
    public var minimumWidth: Double
    /// A kept picture must be this much wider than the last one, so the few kept span the plate's approach.
    public var growth: Double = 1.12
    /// At most this many pictures, the widest.
    public var keep: Int = 4
    /// Frames a region must have been followed before it can count as a plate: a mark that flickers for a frame is not one.
    public var minimumFrames: Int
    /// How sure the verifier must be that the region is a plate.
    public var minimumPlateConfidence: Float
    /// The verifier is asked at most this many times about one region, a few frames apart.
    public var verifierTries: Int = 3
    /// Seconds before a plate still not known to be a plate is saved anyway, if plate-like text can be made out.
    /// The rule before 2026-12-20, kept for when there is no verifier.
    public var patience: Double = 2
    /// With a plate reader: the plate reader must make out at least this many characters on a kept picture, the least
    /// sure of them at least `minimumTextConfidence`, before the region counts as a plate. 0 switches it off.
    ///
    /// The verifier alone let through guardrails, road signs, banners and stickers: of 48 wide regions it passed that were
    /// never read on driving footage, 24 were not plates. None of those 24 gave five characters at 0.3; of the 24 real but
    /// blurred plates, 9 did, the nine nearest to readable. (2026-12-20)
    public var minimumTextLength: Int = 5
    public var minimumTextConfidence: Float = 0.3
    /// And the text must hold a digit. Street names and shop signs ("LEASING", "Lakeside") read as plate-like as plates
    /// do, and flew in on the phone; a plate of letters only still goes into the list once its number is read.
    /// (2026-12-20, evening)
    public var textNeedsDigit = true

    public init(minimumWidth: Double, minimumFrames: Int, minimumPlateConfidence: Float) {
        self.minimumWidth = minimumWidth
        self.minimumFrames = minimumFrames
        self.minimumPlateConfidence = minimumPlateConfidence
    }

    /// "As many as possible" and Steady.
    public static let standard = PictureRules(minimumWidth: 60, minimumFrames: 3, minimumPlateConfidence: 0.7)
}

/// The pictures kept of one plate that is not settled yet, and what is known about whether it is a plate.
public struct PlateSnapshots: Sendable {
    /// A picture's reading by the plate reader: a plate number (see `USPlateValidator`) and how sure the reader was.
    public typealias Reading = (text: String, confidence: Float)

    public private(set) var pictures: [(width: Double, image: CGImage, reading: Reading?)] = []
    public private(set) var frames = 0
    /// The verifier's highest confidence so far, nil until asked.
    public private(set) var plateConfidence: Float?
    public private(set) var verifierAsked = 0
    public let firstSeen: TimeInterval
    /// When the plate was first known to be a plate.
    public private(set) var knownAt: TimeInterval?
    /// Whether the verifier has passed it, and whether plate-like text has been made out on a kept picture.
    public private(set) var verified = false
    public private(set) var textSeen = false
    /// Pictures kept so far, counting those since let go for wider ones, and how many of them the plate reader has seen.
    public private(set) var picturesKept = 0
    public private(set) var textChecked = 0
    /// The plate these pictures are of: the first reading of one of them sure enough to say (`PictureIdentity`).
    public private(set) var identity: String?
    /// The picture that went into the list when the plate became known, and what it read as.
    public private(set) var listed: (image: CGImage, reading: Reading?)?

    public init(firstSeen: TimeInterval) { self.firstSeen = firstSeen }

    /// Notes one more frame of the plate. Returns whether this frame's view was kept as a picture.
    public mutating func see(_ quad: Quad, in frame: Frame, rules: PictureRules, config: PlateConfig) -> Bool {
        frames += 1
        let size = frame.size
        let width = Double(quad.boundingBox.width * size.width)
        let box = quad.boundingBox
        // A plate cut off by the picture's edge reads as part of its number.
        let whole = box.minX > 0.006 && box.minY > 0.006 && box.maxX < 0.994 && box.maxY < 0.994
        guard whole, width >= rules.minimumWidth, config.aspectRatioRange.contains(Double(quad.aspectRatio(imageSize: size))),
              width > (pictures.last?.width ?? 0) * rules.growth,
              let crop = PerspectiveCropper.crop(quad, from: frame.pixelBuffer, outputHeight: 160) else { return false }
        pictures.append((width, crop, nil))
        picturesKept += 1
        if pictures.count > rules.keep { pictures.removeFirst() }
        return true
    }

    /// Whether the verifier should be asked about this frame's view of the plate.
    public func shouldAsk(_ rules: PictureRules) -> Bool {
        !verified && knownAt == nil && !pictures.isEmpty && frames >= rules.minimumFrames && verifierAsked < rules.verifierTries
            && (plateConfidence == nil || frames % 3 == 0)
    }

    public mutating func noteVerifier(_ confidence: Float, at time: TimeInterval, rules: PictureRules, textNeeded: Bool = false) {
        verifierAsked += 1
        plateConfidence = max(plateConfidence ?? 0, confidence)
        if confidence >= rules.minimumPlateConfidence { verified = true }
        settle(at: time, rules: rules, textNeeded: textNeeded)
    }

    /// The newest kept picture, when the plate reader has not seen it yet. Every kept picture is read once: what it reads
    /// as says whether the plate is still the same one (`noteText`), and whether a number belongs with it (`agreement`).
    public func pictureForTextCheck(_ rules: PictureRules) -> CGImage? {
        guard textChecked < picturesKept else { return nil }
        return pictures.last?.image
    }

    /// What the plate reader made of the newest kept picture. Returns true when it is surely another plate than the earlier
    /// pictures: the region has slid onto a neighbour. The caller then splits the newest picture off (`splitOffNewest`).
    ///
    /// For counting as a plate, the text must also pass for a plate number (`USPlateValidator`): a phone number on a truck,
    /// ONE WAY and EXIT ONLY read as cleanly as plates do, and were a quarter of what still flew in and was never read. (2026-12-20)
    @discardableResult
    public mutating func noteText(_ reading: (text: String, confidence: Float)?, at time: TimeInterval, rules: PictureRules, config: PlateConfig) -> Bool {
        textChecked = picturesKept
        lastLook = time
        let normalized = reading.flatMap { r in USPlateValidator.normalize(r.text, config: config).map { (text: $0, confidence: r.confidence) } }
        if !pictures.isEmpty { pictures[pictures.count - 1].reading = normalized }
        if let normalized, normalized.confidence >= PictureIdentity.sureConfidence {
            if let identity, !PictureIdentity.samePlate(identity, normalized.text) { return true }
            if identity == nil { identity = normalized.text }
        }
        if let normalized, Self.platelike(normalized, rules) { textSeen = true }
        settle(at: time, rules: rules, textNeeded: true)
        return false
    }

    /// Takes the newest picture away as the first of a new plate's, after `noteText` found it shows another plate.
    /// What is left are the pictures of the plate that was followed until now.
    public mutating func splitOffNewest(at time: TimeInterval, rules: PictureRules) -> PlateSnapshots {
        guard let newest = pictures.popLast() else { return PlateSnapshots(firstSeen: time) }
        return Self.starting(at: time, with: newest, rules: rules)
    }

    /// A new plate's pictures, beginning with one view of it and what it read as.
    public static func starting(at time: TimeInterval, with picture: (width: Double, image: CGImage, reading: Reading?), rules: PictureRules) -> PlateSnapshots {
        var fresh = PlateSnapshots(firstSeen: time)
        fresh.pictures = [picture]
        fresh.frames = 1
        fresh.picturesKept = 1
        fresh.textChecked = 1
        fresh.lastLook = time
        if let reading = picture.reading {
            if reading.confidence >= PictureIdentity.sureConfidence { fresh.identity = reading.text }
            if platelike(reading, rules) { fresh.textSeen = true }
        }
        return fresh
    }

    /// Whether a reading counts as plate-like text for flying in (`PictureRules.minimumTextLength` and the rest).
    static func platelike(_ reading: Reading, _ rules: PictureRules) -> Bool {
        reading.confidence >= rules.minimumTextConfidence && reading.text.count >= rules.minimumTextLength
            && (!rules.textNeedsDigit || reading.text.contains(where: \.isNumber))
    }

    /// A new plate known so far only by a reading of the region, not kept as a picture: a view taken while the region
    /// slid can show halves of two plates. Its pictures are kept from the next frames, as for any plate.
    public static func starting(at time: TimeInterval, identity: String) -> PlateSnapshots {
        var fresh = PlateSnapshots(firstSeen: time)
        fresh.identity = identity
        fresh.lastLook = time
        return fresh
    }

    /// When the plate was last read to check it is still the same one.
    public private(set) var lastLook: TimeInterval?

    /// Whether it is time to read the plate again (`PictureIdentity.lookInterval`).
    public func lookDue(at time: TimeInterval) -> Bool {
        lastLook.map { time - $0 >= PictureIdentity.lookInterval } ?? true
    }

    /// What the plate reader made of the plate's region in this frame, a view not kept as a picture. Returns true when it
    /// is surely another plate than the one followed until now.
    @discardableResult
    public mutating func noteLook(_ reading: (text: String, confidence: Float)?, at time: TimeInterval, config: PlateConfig) -> Bool {
        lastLook = time
        guard let reading, reading.confidence >= PictureIdentity.sureConfidence,
              let text = USPlateValidator.normalize(reading.text, config: config) else { return false }
        if let identity { return !PictureIdentity.samePlate(identity, text) }
        identity = text
        return false
    }

    /// How a number stands against these pictures: whether one reads as it, or one reads surely as another plate.
    public func agreement(with text: String) -> PictureAgreement {
        var readings = pictures.compactMap(\.reading)
        if let reading = listed?.reading { readings.append(reading) }
        return Self.agreement(of: readings, with: text)
    }

    /// The same, for the listed picture alone: whether the picture in the list shows the plate with this number.
    public func listedAgreement(with text: String) -> PictureAgreement {
        Self.agreement(of: listed?.reading.map { [$0] } ?? [], with: text)
    }

    /// The newest kept picture that reads as this number: what the list should show for it, when the listed picture
    /// cannot be shown to be that plate (its first pictures may be of a neighbour, read too poorly to tell).
    public func picture(showing text: String) -> CGImage? {
        pictures.last { $0.reading.map { $0.confidence >= 0.5 && PictureIdentity.samePlate($0.text, text) } ?? false }?.image
    }

    static func agreement(of readings: [Reading], with text: String) -> PictureAgreement {
        if readings.contains(where: { $0.confidence >= 0.5 && PictureIdentity.samePlate($0.text, text) }) { return .agrees }
        if readings.contains(where: { $0.confidence >= PictureIdentity.sureConfidence }) { return .differs }
        return .unknown
    }

    private mutating func settle(at time: TimeInterval, rules: PictureRules, textNeeded: Bool) {
        guard knownAt == nil, verified else { return }
        if !textNeeded || rules.minimumTextLength == 0 || textSeen {
            knownAt = time
            if let newest = pictures.last { listed = (newest.image, newest.reading) }
        }
    }

    public var isKnownPlate: Bool { knownAt != nil }
    public var images: [CGImage] { pictures.map(\.image) }
    /// The sure readings of the kept pictures, most sure first.
    public var sureReadings: [Reading] {
        pictures.compactMap(\.reading).filter { $0.confidence >= PictureIdentity.sureConfidence }.sorted { $0.confidence > $1.confidence }
    }
}
