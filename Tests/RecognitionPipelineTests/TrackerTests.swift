import CoreGraphics
import Testing
@testable import RecognitionPipeline

private func region(_ x: CGFloat, _ y: CGFloat, width: CGFloat = 0.1) -> Region {
    Region(quad: Quad(rect: CGRect(x: x, y: y, width: width, height: width / 2)), confidence: 1)
}

@Suite struct TrackerTests {
    @Test func aMovingRegionKeepsItsIdentity() {
        var tracker = RegionTracker()
        var ids: Set<TrackID> = []
        for step in 0..<20 {
            let (matched, lost) = tracker.update(with: [region(0.2 + CGFloat(step) * 0.01, 0.5)], at: Double(step) / 30)
            ids.formUnion(matched.map(\.id))
            #expect(lost.isEmpty)
        }
        #expect(ids.count == 1)
        #expect(tracker.tracks[0].hits == 20)
    }

    @Test func twoRegionsGetTwoIdentitiesAndKeepThem() {
        var tracker = RegionTracker()
        let first = tracker.update(with: [region(0.1, 0.5), region(0.7, 0.5)], at: 0).matched
        let second = tracker.update(with: [region(0.71, 0.5), region(0.11, 0.5)], at: 0.033).matched
        #expect(Set(first.map(\.id)).count == 2)
        let left = first.first { $0.quad.center.x < 0.5 }!.id
        #expect(second.first { $0.quad.center.x < 0.5 }!.id == left)
    }

    @Test func aBriefGapDoesNotLoseTheTrack() {
        var tracker = RegionTracker(patience: 0.4)
        let id = tracker.update(with: [region(0.3, 0.5)], at: 0).matched[0].id
        #expect(tracker.update(with: [], at: 0.2).lost.isEmpty)
        #expect(tracker.update(with: [region(0.31, 0.5)], at: 0.3).matched[0].id == id)
    }

    @Test func aLongGapLosesTheTrackAndANewOneStarts() {
        var tracker = RegionTracker(patience: 0.4)
        let id = tracker.update(with: [region(0.3, 0.5)], at: 0).matched[0].id
        #expect(tracker.update(with: [], at: 0.5).lost == [id])
        #expect(tracker.update(with: [region(0.3, 0.5)], at: 0.6).matched[0].id != id)
    }

    @Test func aRegionFarAwayIsADifferentThing() {
        var tracker = RegionTracker()
        let id = tracker.update(with: [region(0.1, 0.2)], at: 0).matched[0].id
        let matched = tracker.update(with: [region(0.8, 0.8)], at: 0.033).matched
        #expect(matched.count == 1 && matched[0].id != id)
    }

    @Test func fastSidewaysMotionWithoutOverlapStillMatches() {
        var tracker = RegionTracker()
        let id = tracker.update(with: [region(0.30, 0.5, width: 0.05)], at: 0).matched[0].id
        // Moved by half its width plus a bit: no overlap left, but well within reach.
        #expect(tracker.update(with: [region(0.328, 0.5, width: 0.05)], at: 0.033).matched[0].id == id)
    }

    /// A plate lost for a frame must not go on as the much larger one beside it.
    @Test func aNeighbourOfAnotherSizeDoesNotTakeOverATrack() {
        var tracker = RegionTracker(maximumCentreShift: 1.2)
        let first = tracker.update(with: [region(0.4, 0.5)], at: 0).matched[0].id
        let beside = tracker.update(with: [region(0.45, 0.62, width: 0.25)], at: 0.1).matched[0].id
        #expect(beside != first)
        #expect(tracker.update(with: [region(0.48, 0.5), region(0.45, 0.62, width: 0.25)], at: 0.2).matched.map(\.id).contains(first))
    }
}
