import CoreGraphics
import RecognitionPipeline
import Testing
import TestSupport
@testable import PlateKit

/// Runs detection then reading on one synthetic frame, the way the M0 prototype does.
func reads(in scene: SyntheticScene, config: PlateConfig = .initial) async throws -> [PlateRead] {
    let frame = Frame(pixelBuffer: scene.render(), time: 0)
    let recognizer = PlateTextRecognizer(config: config)
    var result: [PlateRead] = []
    for region in try await RectangleRegionDetector(config: config).detect(in: frame) {
        if let read = try await recognizer.recognize(region, in: frame) { result.append(read) }
    }
    return result
}

@Suite struct PrototypeTests {
    let center = CGPoint(x: 0.5, y: 0.55)

    @Test(arguments: ["7ABC123", "KLM4821", "8XYZ905", "ILUVNY"])
    func readsFrontalPlate(text: String) async throws {
        let scene = SyntheticScene(items: [.init(kind: .plate(text: text, stateName: nil), quad: SyntheticScene.frontal(center: center, pixelWidth: 240))])
        let texts = Set(try await reads(in: scene).map(\.text))
        #expect(texts == [text])
    }

    @Test func readsMainNumberNotStateName() async throws {
        let scene = SyntheticScene(items: [.init(kind: .plate(text: "7ABC123", stateName: "CALIFORNIA"), quad: SyntheticScene.frontal(center: center, pixelWidth: 280))])
        #expect(Set(try await reads(in: scene).map(\.text)) == ["7ABC123"])
    }

    @Test func readsPlateSeenFromTheSide() async throws {
        let quad = SyntheticScene.skewed(SyntheticScene.frontal(center: center, pixelWidth: 300), foreshortening: 0.25)
        let scene = SyntheticScene(items: [.init(kind: .plate(text: "7ABC123", stateName: nil), quad: quad)])
        #expect(Set(try await reads(in: scene).map(\.text)) == ["7ABC123"])
    }

    @Test func wideRoadSignYieldsNothing() async throws {
        let scene = SyntheticScene(items: [.init(kind: .sign(lines: ["EXIT 25"]), quad: SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.25), pixelWidth: 480, aspect: 4))])
        #expect(try await reads(in: scene).isEmpty)
    }

    @Test func plateShapedSignWithSmallTextYieldsNothing() async throws {
        let scene = SyntheticScene(items: [.init(kind: .sign(lines: ["NEXT", "EXIT 4", "2 MI"]), quad: SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.25), pixelWidth: 320, aspect: 2))])
        #expect(try await reads(in: scene).isEmpty)
    }

    @Test func textPaintedOnVehicleYieldsNothing() async throws {
        let scene = SyntheticScene(items: [.init(kind: .bodyText("SWIFT TRANSPORT 80012"), quad: SyntheticScene.frontal(center: center, pixelWidth: 700, aspect: 6))])
        #expect(try await reads(in: scene).isEmpty)
    }

    @Test func plateHalfOutsideFrameDoesNotCrash() async throws {
        let scene = SyntheticScene(items: [.init(kind: .plate(text: "7ABC123", stateName: nil), quad: SyntheticScene.frontal(center: CGPoint(x: 1.0, y: 0.55), pixelWidth: 240))])
        #expect(try await reads(in: scene).isEmpty)
    }

    @Test func cropperRejectsQuadOutsideImage() {
        let buffer = SyntheticScene(items: []).render()
        #expect(PerspectiveCropper.crop(Quad(rect: CGRect(x: 0.9, y: 0.5, width: 0.2, height: 0.1)), from: buffer, outputHeight: 160) == nil)
    }

    @Test func plateAmongDistractorsIsTheOnlyRead() async throws {
        let scene = SyntheticScene(items: [
            .init(kind: .sign(lines: ["EXIT 25"]), quad: SyntheticScene.frontal(center: CGPoint(x: 0.25, y: 0.2), pixelWidth: 420, aspect: 4)),
            .init(kind: .sign(lines: ["NEXT", "EXIT 4", "2 MI"]), quad: SyntheticScene.frontal(center: CGPoint(x: 0.75, y: 0.2), pixelWidth: 300, aspect: 2)),
            .init(kind: .plate(text: "KLM4821", stateName: "TEXAS"), quad: SyntheticScene.frontal(center: center, pixelWidth: 260)),
        ])
        #expect(Set(try await reads(in: scene).map(\.text)) == ["KLM4821"])
    }
}


@Suite struct SecondOpinionTests {
    @Test func aClearPlateStillReadsWhenTwoReadingsMustAgree() async throws {
        var config = PlateConfig.initial
        config.secondOpinionHeight = 400
        let scene = SyntheticScene(items: [.init(kind: .plate(text: "7ABC123", stateName: "CALIFORNIA"), quad: SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: 260))])
        #expect(Set(try await reads(in: scene, config: config).map(\.text)) == ["7ABC123"])
    }

    @Test func modelSettingsAskForASecondOpinion() {
        #expect(PlateConfig.forModel.secondOpinionHeight != nil)
        #expect(PlateConfig.forModel.secondOpinionHeight != PlateConfig.forModel.cropHeight)
        #expect(PlateConfig.initial.secondOpinionHeight == nil)
    }
}

@Suite struct PartialPlateTests {
    let size = CGSize(width: 1920, height: 1080)

    func frame() -> Frame {
        Frame(pixelBuffer: SyntheticScene(items: [.init(kind: .plate(text: "7ABC123", stateName: nil), quad: SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: 300))]).render(), time: 0)
    }
    var plate: CGRect { SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: 300).boundingBox }

    @Test func aBoxThatCutsOffACharacterIsNotReadAsAShorterPlate() async throws {
        let recognizer = PlateTextRecognizer(config: .forModel)
        // The detector drew its box short on the right: the last character or two fall outside it.
        var tight = plate
        tight.size.width *= 0.74
        let read = try await recognizer.recognize(Region(quad: Quad(rect: tight), confidence: 1), in: frame())
        #expect(read == nil || read?.text == "7ABC123", "read \(read?.text ?? "nothing") from a box that cut the plate short")
    }

    @Test func theWholePlateStillReadsWithModelSettings() async throws {
        let recognizer = PlateTextRecognizer(config: .forModel)
        let read = try await recognizer.recognize(Region(quad: Quad(rect: plate), confidence: 1), in: frame())
        #expect(read?.text == "7ABC123")
    }

    @Test func aPlateNarrowerThanTheSettingIsLeftForLater() async throws {
        var config = PlateConfig.forModel
        let width = Double(plate.width) * Double(frame().size.width)
        config.minimumReadingWidth = width + 10
        #expect(try await PlateTextRecognizer(config: config).recognize(Region(quad: Quad(rect: plate), confidence: 1), in: frame()) == nil)
        config.minimumReadingWidth = width - 10
        #expect(try await PlateTextRecognizer(config: config).recognize(Region(quad: Quad(rect: plate), confidence: 1), in: frame())?.text == "7ABC123")
    }

    @Test func aRegionAtTheFrameEdgeIsNotRead() async throws {
        let scene = SyntheticScene(items: [.init(kind: .plate(text: "7ABC123", stateName: nil), quad: SyntheticScene.frontal(center: CGPoint(x: 0.08, y: 0.55), pixelWidth: 300))])
        let recognizer = PlateTextRecognizer(config: .forModel)
        let atEdge = CGRect(x: 0.001, y: 0.55 - 0.07, width: 0.15, height: 0.14)
        let read = try await recognizer.recognize(Region(quad: Quad(rect: atEdge), confidence: 1), in: Frame(pixelBuffer: scene.render(), time: 0))
        #expect(read == nil)
    }

    @Test func aRoadSignShapedRegionIsNotReadWithModelSettings() async throws {
        let quad = SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.3), pixelWidth: 480, aspect: 4)
        let scene = SyntheticScene(items: [.init(kind: .sign(lines: ["EXIT 25"]), quad: quad)])
        let read = try await PlateTextRecognizer(config: .forModel).recognize(Region(quad: quad, confidence: 1), in: Frame(pixelBuffer: scene.render(), time: 0))
        #expect(read == nil)
    }
}
