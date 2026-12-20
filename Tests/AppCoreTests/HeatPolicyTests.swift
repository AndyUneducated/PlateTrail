import Foundation
import Testing
@testable import AppCore

@Suite struct HeatPolicyTests {
    @Test func aCoolPhoneRunsAsConfigured() {
        var cool = HeatPolicy.normal
        cool.readsPerFrame = 6
        #expect(HeatPolicy.forState(.nominal, normal: cool) == cool)
        #expect(HeatPolicy.forState(.fair, normal: cool) == cool)
        #expect(!cool.sparing && cool.pauseMilliseconds == 0)
    }

    @Test func aHotPhoneSearchesLessButKeepsFramesComing() {
        var cool = HeatPolicy.normal
        cool.readsPerFrame = 6
        let hot = HeatPolicy.forState(.serious, normal: cool)
        #expect(hot.runBudget < HeatPolicy.normal.runBudget)
        #expect(hot.followedBetween < HeatPolicy.normal.followedBetween)
        #expect(hot.readsPerFrame == 6, "reading is cheap; Steady needs its frames")
        #expect(hot.pauseMilliseconds == 0, "no pause: frames a second are plates recorded")
        #expect(hot.sparing)
    }

    @Test func onlyCriticalHeatPauses() {
        let critical = HeatPolicy.forState(.critical)
        #expect(critical.pauseMilliseconds == 120)
        #expect(critical.readsPerFrame == 1)
        #expect(critical.runBudget <= HeatPolicy.hot.runBudget)
    }
}
