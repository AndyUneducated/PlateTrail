import CoreGraphics
import RecognitionPipeline
/// Every tunable threshold of the plate profile in one place.
public struct PlateConfig: Sendable, Codable, Equatable {
    /// Accepted width / height of a detected region, after measuring in pixels.
    public var aspectRatioRange: ClosedRange<Double>
    /// Regions smaller than this many pixels are too small to read reliably.
    public var minimumRegionPixelArea: Double
    /// The main text line must be at least this fraction of the region's height.
    public var minimumTextHeightRatio: Double
    /// The main text line may be at most this fraction of the region's height. Characters on a US plate are
    /// about 42% of its height; text that fills its panel edge to edge is lettering on something else.
    public var maximumTextHeightRatio: Double
    /// The main text line must span at least this fraction of the region's width.
    /// A plate number fills its plate; a stray word inside some larger panel does not.
    public var minimumTextWidthRatio: Double
    /// The main text line may sit at most this far (as a fraction of the width) from either side edge.
    public var maximumTextSideMargin: Double
    /// Accepted number of characters after separators are removed.
    public var lengthRange: ClosedRange<Int>
    /// Height in pixels of the rectified crop handed to text recognition.
    public var cropHeight: Int
    /// Minimum confidence of the text recognizer for a single-frame read.
    public var minimumTextConfidence: Float
    /// When set, every crop is read a second time at this height and the two readings must be identical.
    /// Text recognition makes confident mistakes (8 for B, 0 for O); it rarely makes the same one at two sizes.
    public var secondOpinionHeight: Int?
    /// The second reading looks at the region grown by this fraction on every side. If the detector drew its box
    /// a little tight and cut a character off, the wider look reads one more character and the two readings differ.
    public var secondOpinionPadding: Double?
    /// When set, the region is read a third time with this fraction trimmed off its left and right. A plate's own
    /// border or frame, read as a stray "1" or "I" at one end, falls outside the trimmed crop and the readings differ.
    public var trimmedOpinionInset: Double?
    /// When true, the wider and the trimmed readings take turns from frame to frame instead of both running on every
    /// frame. Each frame then costs two readings instead of three, and over the frames needed to confirm a plate
    /// both checks are still applied several times.
    public var alternateOpinions: Bool?
    /// A region closer than this to the frame's edge (as a fraction of the frame) may be a plate that is only
    /// partly in view, whose visible part would read as a shorter, wrong number. Such regions are not read.
    public var frameEdgeMargin: Double?
    /// When true, the second reading uses the fast recognizer, a different model, at `cropHeight`.
    public var secondOpinionFast: Bool?
    /// When true, the wider reading is judged by limits that allow for the room it adds around the plate. Without this
    /// a number read correctly from the wider crop can be thrown out for sitting too far from the crop's sides.
    public var wideOpinionAllowsForPadding: Bool?
    /// When true, a wider reading that finds no number does not veto the frame; one that finds a different number still does.
    public var wideOpinionMayAbstain: Bool?
    /// A region narrower than this many pixels of the frame is not read yet. A small plate reads cleanly and wrongly,
    /// the same way frame after frame (T as 1, V as Y), so voting cannot catch it; waiting until it is larger can.
    public var minimumReadingWidth: Double?
    /// When true, a reading that is a word of the road (EXIT, CAUTION, "22ND", "W 123RD ST") is not a plate number.
    /// See `RoadWords`.
    public var refusesRoadWords: Bool?
    /// A plate is recorded only while at least this share of the frames in which it passed for a plate gave a reading
    /// (the rest are frames whose readings disagreed). A plate the reader misreads steadily disagrees with itself in
    /// most frames; one it reads right, in few. Nil for no such rule, which is what the app does: at the phone's frame rate
    /// a plate has too few frames for the share to mean much.
    public var minimumCleanShare: Double?
    /// Whether a frame whose readings disagree makes the plate wait before it is looked at again, like a region with
    /// nothing in it. Nil for yes, which is what the app does.
    public var waitsAfterNearMisses: Bool?
    /// The longest a region that keeps failing is left alone, in frames. Nil for the pipeline's 15.
    public var maximumWait: Int?
    /// What the plate reader (`PlateNumberReader`) is used for, when the app has one. Nil for not at all: the frame is
    /// then read three times by the system's recogniser, as before.
    public var secondReader: OtherReaderRole?
    /// The least the plate reader must give every character for its reading to count. Nil for no limit.
    public var secondReaderConfidence: Double?
    /// With the plate reader leading (`secondReader == .lead`), how many of a plate's agreeing readings must also have
    /// been read the same by the system's recogniser. Nil for none.
    public var minimumEndorsedReadings: Int?
    /// With the plate reader leading, how many of the system recogniser's offers for the line may endorse a number.
    /// Nil or 1: only its first.
    /// With the plate reader leading, a plate without its endorsements still settles once this many readings say exactly
    /// the same and nearly nothing else was read (`PlateVoter.unendorsedReadings`). Nil: never.
    public var unendorsedReadings: Int?
    /// How many agreeing frames settle a plate, for trials. Nil: what the caller chooses (five).
    public var agreeingReadings: Int?
    /// How many endorsed readings a doubtful number needs (`PlateVoter.isDoubtful`): all digits, or with an I, O or Q. Nil: no such rule.
    public var doubtfulEndorsedReadings: Int?
    /// With the plate reader leading: once this many readings in a row went unendorsed, the system's recogniser is
    /// asked only on every `systemRetryEvery`th look at that plate. It is the slowest step, and a plate it has
    /// failed on several times running is usually one it cannot read at all. Nil: asked on every look.
    public var systemPatience: Int?
    /// See `systemPatience`. Nil for every fourth.
    public var systemRetryEvery: Int?
    public var systemCandidates: Int?
    /// With the plate reader leading, the system's recogniser is shown the plate with this much of its width and height
    /// added on every side, and (when given) at this height in pixels. Nil: the same tight picture the plate reader gets.
    public var systemPadding: Double?
    public var systemHeight: Int?
    /// With both readers at work, the plate reader goes first because it is ten times cheaper, and the system's
    /// recogniser is asked only when the plate reader gives every character at least this. Guard rails, signs and
    /// plates too blurred to read mostly fall below it, so they cost one cheap reading instead of an expensive one.
    /// Nil for the system's recogniser first, as it was.
    public var secondReaderFloor: Double?
    /// At most this many plates are read in one frame; the others take their turn in the next. Nil for the pipeline's 8.
    public var maximumReadsPerFrame: Int?
    /// A detection continues a plate already being followed when their centres are within this many plate-widths
    /// (or their boxes overlap). Nil for the tracker's own 0.6. For trials at low frame rates, where a plate moves
    /// further between frames.
    public var trackCentreShift: Double?
    /// A plate that goes unseen for this many seconds is forgotten, and its readings with it. Nil for 0.4.
    public var trackPatience: Double?

    /// The tracker these settings ask for.
    public var tracker: RegionTracker {
        RegionTracker(maximumCentreShift: trackCentreShift.map { CGFloat($0) } ?? 0.6, patience: trackPatience ?? 0.4)
    }
    /// Minimum confidence of the rectangle detector.
    public var minimumRectangleConfidence: Float
    /// How far, in degrees, a rectangle's corners may be from square.
    public var quadratureToleranceDegrees: Float

    public init(
        aspectRatioRange: ClosedRange<Double>,
        minimumRegionPixelArea: Double,
        minimumTextHeightRatio: Double,
        maximumTextHeightRatio: Double,
        minimumTextWidthRatio: Double,
        maximumTextSideMargin: Double,
        lengthRange: ClosedRange<Int>,
        cropHeight: Int,
        minimumTextConfidence: Float,
        minimumRectangleConfidence: Float = 0.4,
        quadratureToleranceDegrees: Float = 25
    ) {
        self.minimumRectangleConfidence = minimumRectangleConfidence
        self.quadratureToleranceDegrees = quadratureToleranceDegrees
        self.aspectRatioRange = aspectRatioRange
        self.minimumRegionPixelArea = minimumRegionPixelArea
        self.minimumTextHeightRatio = minimumTextHeightRatio
        self.maximumTextHeightRatio = maximumTextHeightRatio
        self.minimumTextWidthRatio = minimumTextWidthRatio
        self.maximumTextSideMargin = maximumTextSideMargin
        self.lengthRange = lengthRange
        self.cropHeight = cropHeight
        self.minimumTextConfidence = minimumTextConfidence
    }

    /// For reading inside regions found by the trained detector, calibrated on photographs of real plates.
    /// The detector vouches for "this is a plate", so the shape checks the rectangle detector depends on are relaxed.
    public static let forModel: PlateConfig = {
        var config = PlateConfig.initial
        // A whole plate is about 2:1, and a 4:1 road sign is kept out by the upper limit. The lower limit was 1.3 until
        // it was measured: a dealer's frame with lettering above and below makes the detector's box nearly square
        // (1.09 to 1.26 on six of 112 plates), and of 253 holders with no number only five lie between 1.05 and 1.3.
        config.aspectRatioRange = 1.05...3.0
        config.minimumTextHeightRatio = 0.2
        config.maximumTextHeightRatio = 1.01
        config.cropHeight = 240
        config.secondOpinionHeight = 400
        config.secondOpinionPadding = 0.12
        config.trimmedOpinionInset = 0.06
        // Measured on 71 plates: taking turns records 64 correctly instead of 61, with 2 wrong instead of 3, and costs less.
        config.alternateOpinions = true
        // Without this the wider reading threw out numbers it had read correctly, for sitting too far from its sides.
        config.wideOpinionAllowsForPadding = true
        config.frameEdgeMargin = 0.006
        // Real 4K driving footage, every record checked against the picture: the nine plates at least 107 pixels wide
        // were all recorded correctly; of the four between 68 and 80, three were wrong and one could not be made out.
        config.minimumReadingWidth = 100
        // Fourteen driving clips from seven cities: of 53 records, seven were an exit sign, a street sign or a word
        // painted on a truck.
        config.refusesRoadWords = true
        // 25 driving clips at about 15 frames a second, every record checked against its picture: three readings by the
        // system's recogniser recorded 28 plates and none wrongly; the system's first reading agreeing with the plate
        // reader's, and plates followed across twice the distance between frames, 48 and none wrongly.
        // Later, same clips: the plate reader leading (a frame counts when it is sure of every character) with the
        // system's recogniser having read the same number on three of the frames: 70 right and 2 wrong, where both
        // readers agreeing on every frame gave 47 and 1. The second wrong one is a California O read as Q, on a plate
        // where the picture does not settle it either. On 112 photographed plates, 93 right and none wrong for 84.
        config.secondReader = .lead
        config.secondReaderConfidence = 0.9
        config.minimumEndorsedReadings = 3
        config.trackCentreShift = 1.2
        // The night of 2026-12-18, with answer sheets for all 25 clips (134 plates a person can read). Every look was
        // logged: where the plate reader was sure, the system's recogniser offered nothing at all on half the looks,
        // so its three endorsements cannot be the only way in. Four things changed together, each tried in a whole run:
        // it is shown the plate with room around it; four agreeing frames settle a plate instead of five; eight
        // readings that all say the same settle one that never gets its endorsements; and a number that is all digits
        // or holds an I, O or Q is believed only with the endorsements. With twelve such readings, 71 of the 134
        // recorded where there were 57, and 2 wrong records in 88 judged, as before. Eight was chosen as the phone
        // runs in traffic, ten frames a second, where twelve is more than a second: 62 for 56, the same 2 wrong.
        config.systemPadding = 0.12
        // 300 pixels high, not 400: on the phone each call to the system's recogniser took 80 ms with the larger
        // picture where the tight one had taken 53, and as the phone runs the smaller one records as many (64 for 62).
        config.systemHeight = 300
        config.agreeingReadings = 4
        config.unendorsedReadings = 8
        config.doubtfulEndorsedReadings = 3
        return config
    }()

    /// "Most plates" when the plate reader is in the app: three frames on which the plate reader is sure of every
    /// character and reads the same settle a plate. The system's recogniser is asked only about doubtful numbers
    /// (all digits, or with an I, O or Q), which need it to have read the same once.
    /// 25 driving clips at about 15 frames a second, 134 plates a person can read: 88 recorded where one endorsement
    /// for every number gave 68, with 5 wrong records in 129 judged (3.9%) where there were 3 in 86.
    /// The mode's red line is one wrong record in ten.
    public static let forModelLed: PlateConfig = {
        var config = PlateConfig.forModel
        config.minimumEndorsedReadings = 0
        config.agreeingReadings = 3
        config.unendorsedReadings = nil
        config.doubtfulEndorsedReadings = 1
        // Read from 80 pixels wide, where Steady waits for 100. As the phone runs in traffic that records 83 of the
        // 134 for 78, with 5 wrong records in 113 judged for 4 in 92. For Steady the same change bought three plates
        // for one wrong record and was left out.
        config.minimumReadingWidth = 80
        // As measured: in this mode the system's recogniser saw the tight crop on the few looks it is asked about.
        config.systemPadding = nil
        config.systemHeight = nil
        return config
    }()

    /// The quicker, less careful way of reading inside the trained detector's regions: each region is read once
    /// instead of three times. Plates are confirmed sooner and more of them are, and more of them are wrong.
    public static let forModelRelaxed: PlateConfig = {
        var config = PlateConfig.forModel
        // Not measured with the plate reader or the looser following yet: left as it was.
        config.secondReader = nil
        config.secondReaderConfidence = nil
        config.minimumEndorsedReadings = nil
        config.trackCentreShift = nil
        // "Most plates" reads small plates too, and takes the misreadings that come with them.
        config.minimumReadingWidth = nil
        config.secondOpinionHeight = nil
        config.secondOpinionPadding = nil
        config.trimmedOpinionInset = nil
        return config
    }()

    public static let initial = PlateConfig(
        aspectRatioRange: 1.6...2.4,
        minimumRegionPixelArea: 1200,
        minimumTextHeightRatio: 0.30,
        maximumTextHeightRatio: 0.72,
        minimumTextWidthRatio: 0.45,
        maximumTextSideMargin: 0.30,
        // Two characters and up: personalised plates can be as short as that (a three-letter plate went unrecorded
        // while this was four). Shorter text beside the road gets in more easily; not measured, by the user's choice.
        lengthRange: 2...8,
        cropHeight: 160,
        minimumTextConfidence: 0.3
    )
}
