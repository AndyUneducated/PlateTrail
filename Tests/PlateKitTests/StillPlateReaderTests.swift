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
