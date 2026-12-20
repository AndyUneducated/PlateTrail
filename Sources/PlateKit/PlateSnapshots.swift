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
    public private(set) var pictures: [(width: Double, image: CGImage)] = []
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
    /// Pictures kept so far, counting those since let go for wider ones, and how many of them the text check has seen.
    public private(set) var picturesKept = 0
    public private(set) var textChecked = 0

    public init(firstSeen: TimeInterval) { self.firstSeen = firstSeen }

    /// Notes one more frame of the plate. Returns the picture to keep, if this frame's view is worth keeping.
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
        pictures.append((width, crop))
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

    /// The newest kept picture, when it has not been given to the plate reader yet and the text check still matters.
    public func pictureForTextCheck(_ rules: PictureRules) -> CGImage? {
        guard rules.minimumTextLength > 0, !textSeen, knownAt == nil, textChecked < picturesKept else { return nil }
        return pictures.last?.image
    }

    /// What the plate reader made of the newest kept picture.
    /// The text must also pass for a plate number (`USPlateValidator`): a phone number on a truck, ONE WAY and EXIT ONLY
    /// read as cleanly as plates do, and were a quarter of what still flew in and was never read. (2026-12-20)
    public mutating func noteText(_ reading: (text: String, confidence: Float)?, at time: TimeInterval, rules: PictureRules, config: PlateConfig) {
        textChecked = picturesKept
        if let reading, reading.confidence >= rules.minimumTextConfidence,
           let text = USPlateValidator.normalize(reading.text, config: config), text.count >= rules.minimumTextLength { textSeen = true }
        settle(at: time, rules: rules, textNeeded: true)
    }

    private mutating func settle(at time: TimeInterval, rules: PictureRules, textNeeded: Bool) {
        guard knownAt == nil, verified else { return }
        if !textNeeded || rules.minimumTextLength == 0 || textSeen { knownAt = time }
    }

    public var isKnownPlate: Bool { knownAt != nil }
    public var images: [CGImage] { pictures.map(\.image) }
}
