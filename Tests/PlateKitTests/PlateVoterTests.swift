import CoreGraphics
import RecognitionPipeline
import Testing
@testable import PlateKit

private let quad = Quad(rect: CGRect(x: 0.4, y: 0.5, width: 0.1, height: 0.05))
private func read(_ text: String, _ confidence: Float = 1) -> PlateRead { PlateRead(text: text, confidence: confidence, quad: quad) }

@Suite struct PlateVoterTests {
    @Test func settlesAfterFiveAgreeingReadings() {
        var voter = PlateVoter()
        for count in 1...4 {
            voter.add(read("7ABC123"))
            #expect(voter.result == nil)
            #expect(abs(voter.progress - Double(count) / 5) < 1e-9)
        }
        voter.add(read("7ABC123"))
        #expect(voter.result?.text == "7ABC123")
        #expect(voter.result?.confidence == 1)
        #expect(voter.progress == 1)
    }

    @Test func oneMisreadCharacterIsOutvoted() {
        var voter = PlateVoter()
        for text in ["WYK81Y", "WYKB1Y", "WYK81Y", "WYK81Y", "WYK81Y", "WYK81Y"] { voter.add(read(text)) }
        #expect(voter.result?.text == "WYK81Y")
        #expect((voter.result?.confidence ?? 0) < 1)
    }

    @Test func disagreementAtOnePositionBlocksTheResult() {
        var voter = PlateVoter()
        // B and 8 split three to three: nobody knows which it is, so nothing is recorded.
        for text in ["WYK81Y", "WYKB1Y", "WYK81Y", "WYKB1Y", "WYK81Y", "WYKB1Y"] { voter.add(read(text)) }
        #expect(voter.result == nil)
        #expect(voter.progress < 1)
    }

    @Test func aTruncatedReadingDoesNotCorruptTheVote() {
        var voter = PlateVoter()
        for text in ["7ABC123", "7ABC12", "7ABC123", "7ABC123", "7ABC123", "7ABC123"] { voter.add(read(text)) }
        #expect(voter.result?.text == "7ABC123")
    }

    @Test func readingsOfManyLengthsNeverSettle() {
        var voter = PlateVoter()
        for text in ["7ABC123", "7ABC12", "ABC123", "7ABC1", "7ABC123", "BC123", "7ABC12", "ABC12", "7ABC123", "7ABC"] { voter.add(read(text)) }
        #expect(voter.result == nil)
    }

    @Test func aBadStartIsEventuallyForgotten() {
        var voter = PlateVoter()
        for _ in 0..<10 { voter.add(read("XXXX999")) }
        for _ in 0..<PlateVoter.window { voter.add(read("7ABC123")) }
        #expect(voter.result?.text == "7ABC123")
    }

    @Test func lowRecognizerConfidenceLowersTheConfidence() {
        var voter = PlateVoter()
        for _ in 0..<5 { voter.add(read("7ABC123", 0.5)) }
        #expect(voter.result?.confidence == 0.5)
    }

    @Test func emptyVoterHasNoProgress() {
        #expect(PlateVoter().progress == 0 && PlateVoter().result == nil)
    }
}
