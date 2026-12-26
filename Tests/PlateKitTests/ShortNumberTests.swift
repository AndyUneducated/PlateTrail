import Testing
@testable import PlateKit

/// Numbers of two and three characters, read since 2026-12-25: mostly plates of that length, sometimes the visible end of a longer one.
@Suite struct ShortNumberTests {
    @Test func twoCharactersAreTheEndOfALongerNumberOrThemselves() {
        #expect(PictureIdentity.samePlate("82", "3YFG582"))
        #expect(PictureIdentity.samePlate("3Y", "3YFG582"))
        #expect(!PictureIdentity.samePlate("FG", "3YFG582"))
        #expect(PictureIdentity.samePlate("7X", "7X"))
        #expect(!PictureIdentity.samePlate("7X", "7Y"))
        #expect(!PictureIdentity.samePlate("7X", "7XA"))
    }

    @Test func aCoveredPlateLeavesNoSecondRecord() {
        var plates = PartialPlates()
        #expect(plates.judge("3YFG582", at: 10) == .whole)
        #expect(plates.judge("82", at: 12) == .partOf("3YFG582"))
        #expect(plates.judge("582", at: 14) == .partOf("3YFG582"))
        #expect(plates.judge("JOE", at: 15) == .whole)
        #expect(plates.judge("82", at: 60) == .whole)
    }
}
