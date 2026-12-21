import CoreGraphics
import RecognitionPipeline
import Testing
import TestSupport
@testable import PlateKit

@Suite struct PictureIdentityTests {
    @Test func readingsAFewCharactersApartAreTheSamePlate() {
        #expect(PictureIdentity.samePlate("UFX6693", "UFX669"))   // a character dropped
        #expect(PictureIdentity.samePlate("136BBRQ", "136BBR"))
        #expect(PictureIdentity.samePlate("8BJ2625", "BBJ2626"))  // two mistaken, seven characters
        #expect(PictureIdentity.samePlate("ABC23", "7ABC234"))    // one end of the other: half hidden
        #expect(!PictureIdentity.samePlate("4990ZC", "TK252NWG"))
        #expect(!PictureIdentity.samePlate("59306EL", "UFX6693"))
        #expect(!PictureIdentity.samePlate("ABC12", "ABD13"), "short numbers: one character only")
    }

    @Test func aSettledPlateHasSlidOnlyOnASureReadingOfAnotherPlate() {
        #expect(PictureIdentity.slid(("TKV5737", 0.95), from: "CHV562", config: .forModelLed))
        #expect(!PictureIdentity.slid(("TKV5737", 0.6), from: "CHV562", config: .forModelLed), "not sure enough")
        #expect(!PictureIdentity.slid(("CHV562", 0.99), from: "CHV562", config: .forModelLed))
        #expect(!PictureIdentity.slid(("HV56", 0.99), from: "CHV562", config: .forModelLed), "part of the same plate")
        #expect(!PictureIdentity.slid(nil, from: "CHV562", config: .forModelLed))
    }

    @Test func picturesJoinAPlateOnlyWhenTheyAllSayTheSameSurely() {
        #expect(PictureMerging.key([("CSJ325", 1.0), ("CSJ325", 0.97)]) == "CSJ325")
        #expect(PictureMerging.key([("CSJ325", 0.85)]) == nil, "not sure enough to join")
        #expect(PictureMerging.key([("CSJ325", 1.0), ("LBY173", 0.95)]) == nil, "two plates in one record")
        #expect(PictureMerging.key([("CSJ325", 1.0), ("XXX", 0.3)]) == "CSJ325")
        // Joining a plate already recorded with exactly that number asks less: 9UFY525 at 0.83, on the phone.
        #expect(PictureMerging.key([("9UFY525", 0.83)]) == nil)
        #expect(PictureMerging.recordedKey([("9UFY525", 0.83)]) == "9UFY525")
        #expect(PictureMerging.recordedKey([("9UFY525", 0.7)]) == nil)
    }

    @Test func textWithoutADigitDoesNotMakeARegionAPlate() {
        let rules = PictureRules.standard
        #expect(!PlateSnapshots.platelike(("LEASING", 0.9), rules))
        #expect(!PlateSnapshots.platelike(("LAKESIDE", 0.9), rules))
        #expect(PlateSnapshots.platelike(("8NNH248", 0.9), rules))
        var old = rules
        old.textNeedsDigit = false
        #expect(PlateSnapshots.platelike(("LEASING", 0.9), old))
    }
}

@Suite struct PlateSnapshotsIdentityTests {
    func frame(_ text: String = "7ABC123", width: CGFloat, time: Double = 0) -> (Frame, Quad) {
        let quad = SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: width)
        let buffer = SyntheticScene(items: [.init(kind: .plate(text: text, stateName: nil), quad: quad)]).render()
        return (Frame(pixelBuffer: buffer, time: time), quad)
    }

    @Test func everyKeptPictureIsReadEvenOnceThePlateIsKnown() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        for (index, width) in [100.0, 130, 160].enumerated() {
            let (f, q) = frame(width: width, time: Double(index))
            _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
            #expect(shots.pictureForTextCheck(rules) != nil)
            shots.noteText(("7ABC123", 0.95), at: Double(index), rules: rules, config: .forModelLed)
            #expect(shots.pictureForTextCheck(rules) == nil)
            if index == 0 { shots.noteVerifier(0.9, at: 0, rules: rules, textNeeded: true) }
        }
        #expect(shots.isKnownPlate)
        #expect(shots.pictures.allSatisfy { $0.reading?.text == "7ABC123" })
    }

    @Test func aPictureOfAnotherPlateSplitsTheRegionsPicturesInTwo() throws {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        var (f, q) = frame(width: 100)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        let r1 = shots.noteText(("7ABC123", 0.96), at: 0, rules: rules, config: .forModelLed)

        #expect(!r1)
        (f, q) = frame("KLM4821", width: 130, time: 1)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        let r2 = shots.noteText(("KLM4821", 0.99), at: 1, rules: rules, config: .forModelLed)

        #expect(r2, "a neighbour, read surely")
        let fresh = shots.splitOffNewest(at: 1, rules: rules)
        #expect(shots.pictures.count == 1 && shots.identity == "7ABC123")
        #expect(fresh.pictures.count == 1 && fresh.identity == "KLM4821" && fresh.firstSeen == 1)
    }

    @Test func aDoubtfulReadingOfAnotherNumberDoesNotSplit() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        var (f, q) = frame(width: 100)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        shots.noteText(("7ABC123", 0.96), at: 0, rules: rules, config: .forModelLed)
        (f, q) = frame(width: 130, time: 1)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        let r3 = shots.noteText(("KLM4821", 0.6), at: 1, rules: rules, config: .forModelLed)

        #expect(!r3)
    }

    @Test func betweenPicturesThePlateIsLookedAtAgainEveryFewTenths() {
        var shots = PlateSnapshots(firstSeen: 0)
        #expect(shots.lookDue(at: 0))
        let r4 = shots.noteLook(("7ABC123", 0.95), at: 0, config: .forModelLed)

        #expect(!r4)
        #expect(!shots.lookDue(at: 0.2))
        #expect(shots.lookDue(at: 0.4))
        let r5 = shots.noteLook(("7ABC12", 0.95), at: 0.4, config: .forModelLed)

        #expect(!r5, "the same plate, a character short")
        let r6 = shots.noteLook(("KLM4821", 0.95), at: 0.8, config: .forModelLed)

        #expect(r6)
    }

    @Test func aNumberReadFromThePicturesIsShownWithAPictureThatReadsAsIt() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        var (f, q) = frame("KLM4821", width: 100)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        shots.noteText(("KLM48Z1", 0.4), at: 0, rules: rules, config: .forModelLed)   // too poor to tell plates apart
        shots.noteVerifier(0.9, at: 0, rules: rules, textNeeded: false)
        (f, q) = frame(width: 130, time: 1)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        shots.noteText(("7ABC123", 0.97), at: 1, rules: rules, config: .forModelLed)
        #expect(shots.listedAgreement(with: "7ABC123") != .agrees)
        #expect(shots.picture(showing: "7ABC123") === shots.pictures.last?.image)
        #expect(shots.picture(showing: "PQR9876") == nil)
    }

    @Test func aNumberAgreesDiffersOrCannotBeToldFromThePictures() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        let (f, q) = frame(width: 100)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        #expect(shots.agreement(with: "7ABC123") == .unknown)
        shots.noteText(("7ABC123", 0.96), at: 0, rules: rules, config: .forModelLed)
        shots.noteVerifier(0.9, at: 0, rules: rules, textNeeded: true)
        #expect(shots.agreement(with: "7ABC123") == .agrees)
        #expect(shots.agreement(with: "7ABC12") == .agrees)
        #expect(shots.agreement(with: "KLM4821") == .differs)
        #expect(shots.listed != nil && shots.listedAgreement(with: "KLM4821") == .differs)
    }
}
