import CoreGraphics
import Testing
@testable import BenchCore

@Suite struct CCPDAnnotationTests {
    @Test func aFileNameGivesThePlate() throws {
        let a = try #require(CCPDExperiment.annotation(fromFileName: "00328544061303-90_90-385,537_502,572-496,575_392,574_389,537_493,538-0_0_23_32_15_33_30-99-9_ccpd_base_003023.jpg"))
        #expect(a.province == "皖" && a.serial == "AZ8R96" && a.kind == "base")
        #expect(a.box == CGRect(x: 385, y: 537, width: 117, height: 35))
        // Top-left first.
        #expect(a.corners[0] == CGPoint(x: 389, y: 537) && a.corners[2] == CGPoint(x: 496, y: 575))
    }

    @Test func aNewEnergyPlateHasEightCharacters() throws {
        let a = try #require(CCPDExperiment.annotation(fromFileName: "04-90_267-158,448_542,553-541,553_162,551_158,448_542,450-0_0_3_24_33_29_33_30-67-20_ccpd_green_000001.jpg"))
        #expect(a.province == "皖" && a.serial.count == 7 && a.kind == "green")
    }

    @Test(arguments: ["cat.jpg", "", "a-b-c.jpg", "1-2-1,1_2,2-1,1_2,2_3,3_4,4-99_0_1_2_3_4_5-1-1_ccpd_base_1.jpg"])
    func anythingElseIsNotAnAnnotation(name: String) {
        #expect(CCPDExperiment.annotation(fromFileName: name) == nil)
    }
}
