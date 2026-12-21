import CoreGraphics
import RecognitionPipeline
import Testing
import TestSupport
@testable import PlateKit

@Suite struct StillPlateReaderTests {
    /// A rectified picture of a plate, as the app would have saved it. `blur` makes it harder to read.
    func picture(_ text: String, width: CGFloat = 300, blur: Double = 0) -> CGImage {
        let plate = SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: width)
        let buffer = SyntheticScene(items: [.init(kind: .plate(text: text, stateName: "NEVADA"), quad: plate)], blurRadius: blur).render()
        return PerspectiveCropper.crop(plate, from: buffer, outputHeight: 160)!
    }

    @Test func picturesThatAgreeGiveThePlate() async throws {
        let result = try await StillPlateReader().read([picture("7ABC123"), picture("7ABC123", width: 260), picture("7ABC123", width: 220)])
        #expect(result?.text == "7ABC123")
        #expect(result?.agreeing == 3)
        #expect((result?.confidence ?? 0) > 0.9)
    }

    @Test func onePictureIsNotEnoughUnlessRelaxed() async throws {
        #expect(try await StillPlateReader().read([picture("7ABC123")]) == nil)
        #expect(try await StillPlateReader(config: .forModelRelaxed, minimumAgreeing: 1).read([picture("7ABC123")])?.text == "7ABC123")
    }

    @Test func unreadablePicturesGiveNothing() async throws {
        #expect(try await StillPlateReader().read([picture("7ABC123", width: 300, blur: 14), picture("7ABC123", width: 300, blur: 14)]) == nil)
        #expect(try await StillPlateReader().read([]) == nil)
    }

    @Test func picturesOfTwoDifferentPlatesGiveNothing() async throws {
        let mixed = [picture("7ABC123"), picture("7ABC123", width: 260), picture("KLM4821"), picture("KLM4821", width: 260)]
        #expect(try await StillPlateReader().read(mixed) == nil)
    }

    @Test func aFewBadPicturesAmongGoodOnesDoNotMatter() async throws {
        let result = try await StillPlateReader().read([picture("KLM4821", blur: 14), picture("KLM4821"), picture("KLM4821", width: 250), picture("KLM4821", blur: 14)])
        #expect(result?.text == "KLM4821")
        #expect(result?.agreeing == 2)
    }

    @Test func relaxedSettingsReadEachRegionOnce() {
        #expect(PlateConfig.forModelRelaxed.secondOpinionHeight == nil && PlateConfig.forModelRelaxed.trimmedOpinionInset == nil)
        #expect(PlateConfig.forModel.secondOpinionHeight != nil && PlateConfig.forModel.trimmedOpinionInset != nil)
    }
}

@Suite struct StillPlateReaderWithPlateReaderTests {
    let base = StillPlateReaderTests()

    /// A stand-in plate reader that reads every picture as `text`, this surely.
    func reader(_ text: String, _ confidence: Float) -> OtherPlateReader { { _ in (text, confidence) } }

    @Test func aSurePlateReaderReadsOnePictureInTheRelaxedMode() async throws {
        let still = StillPlateReader(config: .forModelLed, minimumAgreeing: 1, plateReader: reader("7ABC123", 0.97), doubtfulEndorsed: 1)
        #expect(try await still.read([base.picture("7ABC123")])?.text == "7ABC123")
    }

    @Test func anUnsurePlateReaderGivesNothing() async throws {
        let still = StillPlateReader(config: .forModelLed, minimumAgreeing: 1, plateReader: reader("7ABC123", 0.6))
        #expect(try await still.read([base.picture("7ABC123")]) == nil)
    }

    /// The picture shows 7ABC123, so the system's recogniser cannot endorse a doubtful reading of something else.
    @Test func aDoubtfulNumberNeedsTheSystemsRecogniserToAgree() async throws {
        let digits = StillPlateReader(config: .forModelLed, minimumAgreeing: 1, plateReader: reader("2319814", 0.97), doubtfulEndorsed: 1)
        #expect(try await digits.read([base.picture("7ABC123")]) == nil)
        let endorsed = StillPlateReader(config: .forModelLed, minimumAgreeing: 1, plateReader: reader("7ABC123", 0.97), doubtfulEndorsed: 1)
        #expect(try await endorsed.read([base.picture("7ABC123")])?.text == "7ABC123")
    }

    @Test func clearanceSignsAreNotPlates() {
        for sign in ["15FT4IN", "14FT9IN", "15FT1IN", "15FT4I", "T3IN", "15FT", "15FT4N", "15FT41N", "PARK", "MUST"] { #expect(RoadWords.contains(sign), "\(sign)") }
        for plate in ["7ABC123", "8FT1234", "TIN123", "3IN4567", "6FIW089"] { #expect(!RoadWords.contains(plate), "\(plate)") }
    }
}

@Suite struct StillPlateReaderDecisionTests {
    @Test func oneSurePictureTheSystemAgreesWithIsEnough() {
        let result = StillPlateReader.decide(["7ABC123"], confidences: ["7ABC123": [0.99]], endorsed: ["7ABC123": 1],
                                             minimumAgreeing: 2, minimumEndorsed: 0, doubtfulEndorsed: 1)
        #expect(result?.text == "7ABC123")
        // Steady asks for an endorsement anyway, and keeps two agreeing pictures.
        #expect(StillPlateReader.decide(["7ABC123"], confidences: ["7ABC123": [0.99]], endorsed: ["7ABC123": 1],
                                        minimumAgreeing: 2, minimumEndorsed: 1, doubtfulEndorsed: 1) == nil)
    }

    @Test func oneSurePictureAloneIsNotEnough() {
        #expect(StillPlateReader.decide(["7ABC123"], confidences: ["7ABC123": [0.99]], endorsed: [:],
                                        minimumAgreeing: 2, minimumEndorsed: 0, doubtfulEndorsed: 1) == nil)
    }

    @Test func aSurePictureIsBackedByOneThatReadsOneCharacterDifferently() {
        // On the phone: 862AWM1 at 1.00 and 862AMM1 at 0.72, and the system's recogniser read neither.
        let result = StillPlateReader.decide(["862AWM1"], confidences: ["862AWM1": [1.0]], endorsed: [:],
                                             minimumAgreeing: 2, minimumEndorsed: 0, doubtfulEndorsed: 1, lessSure: ["862AMM1"])
        #expect(result?.text == "862AWM1" && result?.agreeing == 2)
        // Not in Steady, even with the system's recogniser agreeing; and not for words.
        #expect(StillPlateReader.decide(["862AWM1"], confidences: ["862AWM1": [1.0]], endorsed: ["862AWM1": 1],
                                        minimumAgreeing: 2, minimumEndorsed: 1, doubtfulEndorsed: 1, lessSure: ["862AMM1"]) == nil)
        #expect(StillPlateReader.decide(["ALLWAY"], confidences: ["ALLWAY": [1.0]], endorsed: [:],
                                        minimumAgreeing: 2, minimumEndorsed: 0, doubtfulEndorsed: 1, lessSure: ["ALIWAY"]) == nil)
        // A character more or less does not back it, nor does another plate.
        #expect(StillPlateReader.decide(["862AWM1"], confidences: ["862AWM1": [1.0]], endorsed: [:],
                                        minimumAgreeing: 2, minimumEndorsed: 0, doubtfulEndorsed: 1, lessSure: ["862AWM", "KLM4821"]) == nil)
    }

    @Test func wordsAreNotReadFromPictures() {
        #expect(StillPlateReader.decide(["ALLWAY", "ALLWAY"], confidences: ["ALLWAY": [1.0, 0.98]], endorsed: ["ALLWAY": 2],
                                        minimumAgreeing: 2, minimumEndorsed: 1, doubtfulEndorsed: 1) == nil)
    }

    @Test func aSurePictureOneCharacterShortOfALessSureOneIsNotRead() {
        // On the phone: 5KC200 at 0.97 and 5KC3200 at 0.67; the plate is 5KC3200.
        #expect(StillPlateReader.decide(["5KC200"], confidences: ["5KC200": [0.97]], endorsed: ["5KC200": 1],
                                        minimumAgreeing: 2, minimumEndorsed: 0, doubtfulEndorsed: 1, lessSure: ["5KC3200"]) == nil)
        #expect(StillPlateReader.decide(["5KC200"], confidences: ["5KC200": [0.97]], endorsed: ["5KC200": 1],
                                        minimumAgreeing: 2, minimumEndorsed: 0, doubtfulEndorsed: 1)?.text == "5KC200", "as before without it")
    }

    @Test func oneEndorsedPictureIsNotEnoughWhenAnotherWasSureOfSomethingElse() {
        #expect(StillPlateReader.decide(["7ABC123", "7ABC128"], confidences: ["7ABC123": [0.99], "7ABC128": [0.95]], endorsed: ["7ABC123": 1],
                                        minimumAgreeing: 2, minimumEndorsed: 0, doubtfulEndorsed: 1) == nil)
    }
}
