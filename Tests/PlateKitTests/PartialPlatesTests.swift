import Testing
@testable import PlateKit

@Suite struct PartialPlatesTests {
    @Test func aNumberOnItsOwnIsWhole() {
        var plates = PartialPlates()
        #expect(plates.judge("7ABC123", at: 0) == .whole)
        #expect(plates.judge("8XYZ456", at: 1) == .whole)
    }

    @Test func theVisibleEndOfAPlateGivesWayOnceThePlateIsSeenWhole() {
        var plates = PartialPlates()
        #expect(plates.judge("G582", at: 3) == .whole)
        #expect(plates.judge("3YFG582", at: 5) == .completes(["G582"]))
        // It was replaced, so it is not offered again.
        #expect(plates.judge("3YFG582X", at: 6) == .completes(["3YFG582"]))
    }

    @Test func aPlateGoingOutOfViewIsNotANewPlate() {
        var plates = PartialPlates()
        #expect(plates.judge("WPY7444", at: 2) == .whole)
        #expect(plates.judge("PY7444", at: 4) == .partOf("WPY7444"))
        #expect(plates.judge("WPY74", at: 6) == .partOf("WPY7444"))
    }

    @Test func piecesAreEndsNotMiddlesAndNotTooShort() {
        #expect(PartialPlates.isPiece("G582", of: "3YFG582"))
        #expect(PartialPlates.isPiece("3YFG", of: "3YFG582"))
        #expect(!PartialPlates.isPiece("YFG5", of: "3YFG582"))
        #expect(PartialPlates.isPiece("82", of: "3YFG582"))
        #expect(!PartialPlates.isPiece("2", of: "3YFG582"))
        #expect(PartialPlates.isPiece("582", of: "13YFG582"))
        #expect(!PartialPlates.isPiece("3YFG582", of: "3YFG582"))
    }

    @Test func numbersFarApartInTimeAreDifferentPlates() {
        var plates = PartialPlates()
        #expect(plates.judge("G582", at: 0) == .whole)
        #expect(plates.judge("3YFG582", at: PartialPlates.window + 1) == .whole)
    }

    @Test func severalPiecesGiveWayTogether() {
        var plates = PartialPlates()
        _ = plates.judge("G582", at: 0)
        _ = plates.judge("3YFG", at: 1)
        #expect(plates.judge("3YFG582", at: 2) == .completes(["G582", "3YFG"]))
    }

    @Test func resetForgetsEverything() {
        var plates = PartialPlates()
        _ = plates.judge("G582", at: 0)
        plates.reset()
        #expect(plates.judge("3YFG582", at: 1) == .whole)
    }
}
