import CoreGraphics
import Testing
@testable import BenchCore

@Suite struct FalseFindTests {
    @Test func aMarkInsideALabelCountsAsThatPlate() {
        let label = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.1)
        #expect(FalseFindExperiment.overlap(label.insetBy(dx: 0.03, dy: 0.02), label) > 0.99)
        #expect(FalseFindExperiment.overlap(label.insetBy(dx: -0.05, dy: -0.03), label) > 0.99)
    }

    @Test func aMarkBesideALabelDoesNot() {
        let label = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.1)
        #expect(FalseFindExperiment.overlap(label.offsetBy(dx: 0.3, dy: 0), label) == 0)
        #expect(FalseFindExperiment.overlap(label.offsetBy(dx: 0.18, dy: 0), label) < 0.3)
    }

    @Test func theSummaryCountsOnlyReadMarksAsRecordable() {
        var result = FalseFindExperiment.Result()
        result.photographs = 2; result.labelled = 3; result.labelledFound = 2
        result.finds = [.init(file: "a", confidence: 0.9, width: 120, text: "RONPAUL"), .init(file: "b", confidence: 0.5, width: 80, text: nil)]
        let summary = FalseFindExperiment.summarize(result)
        #expect(summary.contains("not labelled as a plate: 2") && summary.contains("read as a plate number: 1"))
    }
}
