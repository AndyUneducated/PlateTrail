import CoreGraphics
import RecognitionPipeline
import Testing
import TestSupport
@testable import PlateKit

@Suite struct PlateSnapshotsTests {
    /// A frame of 3840 by 2160 with one plate `width` pixels wide in the middle.
    func frame(width: CGFloat, time: Double = 0) -> (Frame, Quad) {
        let quad = SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: width)
        let buffer = SyntheticScene(items: [.init(kind: .plate(text: "7ABC123", stateName: nil), quad: quad)]).render()
        return (Frame(pixelBuffer: buffer, time: time), quad)
    }

    @Test func picturesAreKeptFromSixtyPixelsAndOnlyWhenTheyGrow() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        for width in [50.0, 64, 66, 80, 120, 125, 200, 260, 300] {
            let (f, q) = frame(width: width)
            _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        }
        // 50 is too small; 66 and 125 grew too little over the one before; four are kept, the widest.
        #expect(shots.pictures.map { Int($0.width.rounded()) } == [120, 200, 260, 300])
        #expect(shots.frames == 9)
    }

    @Test func theVerifierIsAskedOnlyOnceTheRegionHasBeenFollowedAFewFrames() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        let (f, q) = frame(width: 150)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        #expect(!shots.shouldAsk(rules), "one frame is not enough")
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        #expect(shots.shouldAsk(rules))
    }

    @Test func aRegionTheVerifierDoubtsIsAskedAgainAFewTimesThenLeftAlone() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        let (f, q) = frame(width: 150)
        var asked = 0
        for index in 0..<30 {
            _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
            if shots.shouldAsk(rules) { shots.noteVerifier(0.4, at: Double(index), rules: rules); asked += 1 }
        }
        #expect(asked == rules.verifierTries)
        #expect(!shots.isKnownPlate)
    }

    @Test func aPlateIsKnownFromTheFirstConfidentAnswer() {
        var shots = PlateSnapshots(firstSeen: 1)
        let rules = PictureRules.standard
        let (f, q) = frame(width: 150)
        for _ in 0..<3 { _ = shots.see(q, in: f, rules: rules, config: .forModelLed) }
        shots.noteVerifier(0.92, at: 1.3, rules: rules)
        #expect(shots.isKnownPlate && shots.knownAt == 1.3)
        #expect(!shots.shouldAsk(rules), "a known plate is not asked about again")
    }

    @Test func aPlateCutOffByTheEdgeIsNotKept() {
        var shots = PlateSnapshots(firstSeen: 0)
        let quad = Quad(rect: CGRect(x: 0.0, y: 0.5, width: 0.05, height: 0.025))
        let (f, _) = frame(width: 200)
        _ = shots.see(quad, in: f, rules: .standard, config: .forModelLed)
        #expect(shots.pictures.isEmpty)
    }

    @Test func withAPlateReaderTheVerifierAloneIsNotEnough() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        let (f, q) = frame(width: 150)
        for _ in 0..<3 { _ = shots.see(q, in: f, rules: rules, config: .forModelLed) }
        shots.noteVerifier(0.95, at: 0.3, rules: rules, textNeeded: true)
        #expect(!shots.isKnownPlate, "a guardrail can pass the verifier")
        #expect(!shots.shouldAsk(rules), "the verifier has said yes; it is not asked again")
        #expect(shots.pictureForTextCheck(rules) != nil)
        shots.noteText(("12", 0.9), at: 0.4, rules: rules, config: .forModelLed)
        #expect(!shots.isKnownPlate, "two characters are not a plate")
        #expect(shots.pictureForTextCheck(rules) == nil, "the same picture is not read twice")
        let (g, r) = frame(width: 200)
        _ = shots.see(r, in: g, rules: rules, config: .forModelLed)
        shots.noteText(("7ABC123", 0.35), at: 0.6, rules: rules, config: .forModelLed)
        #expect(shots.isKnownPlate && shots.knownAt == 0.6)
    }

    @Test func textMadeOutFirstCountsOnceTheVerifierAgrees() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        let (f, q) = frame(width: 150)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        shots.noteText(("7ABC123", 0.8), at: 0.1, rules: rules, config: .forModelLed)
        #expect(!shots.isKnownPlate)
        shots.noteVerifier(0.9, at: 0.3, rules: rules, textNeeded: true)
        #expect(shots.knownAt == 0.3)
    }

    @Test func faintTextIsNotEnough() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        let (f, q) = frame(width: 150)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        shots.noteVerifier(0.99, at: 0.1, rules: rules, textNeeded: true)
        shots.noteText(("HHH1111", 0.27), at: 0.2, rules: rules, config: .forModelLed)
        #expect(!shots.isKnownPlate)
    }

    @Test func withoutAPlateReaderTheVerifierDecides() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        let (f, q) = frame(width: 150)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        shots.noteVerifier(0.8, at: 0.2, rules: rules, textNeeded: false)
        #expect(shots.knownAt == 0.2)
    }

    @Test func theTextCheckGoesOnPastTheFourPicturesKept() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        for (index, width) in [64.0, 74, 86, 98, 112].enumerated() {
            let (f, q) = frame(width: width)
            _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
            #expect(shots.pictureForTextCheck(rules) != nil, "picture \(index + 1) is checked")
            shots.noteText(("7A", 0.9), at: Double(index), rules: rules, config: .forModelLed)
        }
        #expect(shots.pictures.count == rules.keep)
    }

    @Test func signTextThatIsNoPlateNumberDoesNotCount() {
        var shots = PlateSnapshots(firstSeen: 0)
        let rules = PictureRules.standard
        let (f, q) = frame(width: 150)
        _ = shots.see(q, in: f, rules: rules, config: .forModelLed)
        shots.noteVerifier(0.95, at: 0.1, rules: rules, textNeeded: true)
        shots.noteText(("7207057855", 0.9), at: 0.2, rules: rules, config: .forModelLed)
        #expect(!shots.isKnownPlate, "a phone number is too long for a plate")
    }
}
