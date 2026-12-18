import Testing
@testable import PlateKit

@Suite struct PlateNumberReaderTests {
    /// One slot's probabilities with `character` the most likely at `probability`.
    private func slot(_ character: Character, _ probability: Float) -> [Float] {
        var row = [Float](repeating: (1 - probability) / 36, count: PlateNumberReader.alphabet.count)
        row[PlateNumberReader.alphabet.firstIndex(of: character)!] = probability
        return row
    }

    @Test func readsTheSlotsLeftToRightAndDropsPadding() {
        let slots = "7ABC123___".map { slot($0, 0.99) }
        #expect(PlateNumberReader.decode(slots)?.text == "7ABC123")
    }

    @Test func theLeastCertainCharacterIsTheConfidence() throws {
        var slots = "AXW3377___".map { slot($0, 0.98) }
        slots[2] = slot("W", 0.41)
        let read = try #require(PlateNumberReader.decode(slots))
        #expect(read.text == "AXW3377")
        #expect(abs(read.confidence - 0.41) < 0.001)
    }

    @Test func paddingDoesNotLowerTheConfidence() throws {
        var slots = "ABC123____".map { slot($0, 0.97) }
        slots[9] = slot("_", 0.2)
        #expect(abs(try #require(PlateNumberReader.decode(slots)).confidence - 0.97) < 0.001)
    }

    @Test func allPaddingIsNothing() {
        #expect(PlateNumberReader.decode((0..<10).map { _ in slot("_", 0.9) }) == nil)
    }

    @Test func thePlateReaderLeadsAndTheSystemsMustEndorseIt() {
        #expect(PlateConfig.forModel.secondReader == .lead && PlateConfig.forModel.minimumEndorsedReadings == 3)
        #expect(PlateConfig.forModel.secondReaderConfidence == 0.9)
        #expect(PlateConfig.forModelRelaxed.minimumEndorsedReadings == nil)
        #expect(PlateConfig.forModel.trackCentreShift == 1.2)
        #expect(PlateConfig.forModelRelaxed.secondReader == nil)
        #expect(PlateConfig.forModelLed.secondReader == .lead && PlateConfig.forModelLed.minimumEndorsedReadings == 1)
        #expect(PlateConfig.forModelLed.minimumReadingWidth == PlateConfig.forModel.minimumReadingWidth)
    }
}
