import CoreGraphics
import RecognitionPipeline
import Testing
import TestSupport
@testable import PlateKit

@Suite struct StateNameMatcherTests {
    @Test func thereAreFiftyStatesAndTheDistrict() {
        #expect(USState.all.count == 51)
        #expect(Set(USState.all.map(\.code)).count == 51)
    }

    @Test(arguments: [
        ("CALIFORNIA", "CA"), ("California", "CA"), ("• NEW YORK", "NY"), ("New Jersey •", "NJ"), ("** TEXAS", "TX"), ("19 ILLINOIS 56", "IL"),
        ("OHIO-1934", "OH"), ("WEST VIRGINIA", "WV"), ("VIRGINIA", "VA"), ("ARKANSAS", "AR"), ("KANSAS", "KS"), ("NORTH CAROLINA", "NC"),
        ("SOUTH DAKOTA", "SD"), ("WASHINGTON", "WA"), ("DISTRICT OF COLUMBIA", "DC"), ("WASHINGTON, DC", "DC"), ("Washington D.C.", "DC"),
        // Small print, read a letter or two wrong, as seen on real plates.
        ("CALIFORNIN", "CA"), ("CALIFORNlA", "CA"), ("NEW JERSE", "NJ"), ("MASSACHUSETS", "MA"), ("PENNSYLVANlA", "PA"),
        // Slogans that only one state uses.
        ("SUNSHINE STATE", "FL"), ("GARDEN STATE", "NJ"), ("LAND OF LINCOLN", "IL"), ("dmv.ca.gov", "CA"), ("Famous Potatoes", "ID"),
        ("LIVE FREE OR DIE", "NH"), ("AMERICA'S DAIRYLAND", "WI"), ("10,000 lakes", "MN"),
    ])
    func namesTheState(line: String, code: String) {
        #expect(StateNameMatcher.state(in: line)?.code == code)
    }

    @Test(arguments: ["7ABC123", "HISTORIC", "", "TX", "OHI0", "UTAK", "IOWB", "MAINF", "KLM4821", "CARROLL SHELBY MOTORS", "EXIT 25", "DEALER", "NEW", "STATE", "USA"])
    func doesNotInventAState(line: String) {
        #expect(StateNameMatcher.state(in: line) == nil)
    }

    @Test func linesMustAgree() {
        #expect(StateNameMatcher.state(inLines: ["7ABC123", "CALIFORNIA", "dmv.ca.gov"])?.code == "CA")
        #expect(StateNameMatcher.state(inLines: ["TEXAS", "FLORIDA"]) == nil)
        #expect(StateNameMatcher.state(inLines: ["7ABC123", "ZZZ"]) == nil)
        #expect(StateNameMatcher.state(inLines: []) == nil)
    }

    @Test func editDistanceIsRight() {
        #expect(StateNameMatcher.editDistance("KITTEN", "SITTING") == 3)
        #expect(StateNameMatcher.editDistance("TEXAS", "TEXAS") == 0)
        #expect(StateNameMatcher.editDistance("", "ABC") == 3)
        #expect(StateNameMatcher.editDistance("ABC", "") == 3)
    }
}

@Suite struct StateReadingTests {
    func scene(_ state: String?, width: CGFloat) -> (Frame, Region) {
        let plate = SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: width)
        let frame = Frame(pixelBuffer: SyntheticScene(items: [.init(kind: .plate(text: "7ABC123", stateName: state), quad: plate)]).render(), time: 0)
        return (frame, Region(quad: plate, confidence: 1))
    }

    @Test(arguments: [("CALIFORNIA", "CA"), ("TEXAS", "TX"), ("NEW YORK", "NY"), ("FLORIDA", "FL")])
    func readsTheStatePrintedOnALargePlate(name: String, code: String) async throws {
        let (frame, region) = scene(name, width: 420)
        #expect(try await PlateTextRecognizer(config: .forModel).state(of: region, in: frame)?.code == code)
    }

    @Test func aPlateWithNoStatePrintedHasNoState() async throws {
        let (frame, region) = scene(nil, width: 420)
        #expect(try await PlateTextRecognizer(config: .forModel).state(of: region, in: frame) == nil)
    }
}

@Suite struct SplitStateNameTests {
    @Test func westAndVirginiaOnSeparateLinesIsWestVirginia() {
        #expect(StateNameMatcher.state(inLines: ["WEST", "VIRGINIA", "4AB 123"])?.code == "WV")
        #expect(StateNameMatcher.state(inLines: ["VIRGINIA", "4AB 123"])?.code == "VA")
    }
}
