import CoreGraphics
import Testing
@testable import PlateKit

@Suite struct CharacterReaderTests {
    private func mark(_ label: String, x: CGFloat, y: CGFloat = 0.3, width: CGFloat = 0.1, height: CGFloat = 0.4, confidence: Float = 0.9) -> CharacterReader.Character {
        .init(label: label, box: CGRect(x: x, y: y, width: width, height: height), confidence: confidence)
    }

    @Test func marksAreReadLeftToRightWhateverOrderTheyArrivedIn() {
        let reading = CharacterReader.assemble([mark("C", x: 0.5), mark("A", x: 0.1), mark("1", x: 0.7), mark("B", x: 0.3)])
        #expect(reading?.text == "ABC1")
    }

    @Test func twoMarksOnOneCharacterLeaveTheSurerOne() {
        let reading = CharacterReader.assemble([mark("8", x: 0.1, confidence: 0.8), mark("B", x: 0.11, confidence: 0.5), mark("2", x: 0.3), mark("4", x: 0.5)])
        #expect(reading?.text == "824")
    }

    @Test func smallWordsAboveTheNumberAreNotPartOfIt() {
        let small = mark("S", x: 0.2, y: 0.05, width: 0.03, height: 0.1)
        let reading = CharacterReader.assemble([small, mark("7", x: 0.1), mark("X", x: 0.3), mark("Q", x: 0.5), mark("9", x: 0.7)])
        #expect(reading?.text == "7XQ9")
    }

    @Test func theLeastCertainCharacterSetsTheConfidence() {
        let reading = CharacterReader.assemble([mark("A", x: 0.1), mark("B", x: 0.3, confidence: 0.4), mark("C", x: 0.5)])
        #expect(reading?.confidence == 0.4)
    }

    @Test func aMarkStretchedAcrossTwoCharactersIsDropped() {
        let across = mark("0", x: 0.24, width: 0.12, confidence: 0.5)
        let reading = CharacterReader.assemble([mark("3", x: 0.1), mark("0", x: 0.2), mark("3", x: 0.3), across, mark("7", x: 0.4)])
        #expect(reading?.text == "3037")
    }

    @Test func aLoneMarkIsNotANumber() {
        #expect(CharacterReader.assemble([mark("A", x: 0.1)]) == nil)
    }
}
