import CoreGraphics
import RecognitionPipeline
import Testing
import TestSupport
@testable import PlateKit

@Suite struct PlateFollowingTests {
    let quad = Quad(rect: CGRect(x: 0.3, y: 0.4, width: 0.3, height: 0.2))
    func frame(_ time: Double) -> Frame { Frame(pixelBuffer: VideoWriter.solid(width: 640, height: 360, gray: 120), time: time) }

    @Test func withoutModelsAPlateIsFollowedAndNeverSplit() async {
        let following = PlateFollowing(config: .forModel, reader: nil, verifier: nil)
        var shots = PlateSnapshots(firstSeen: 0)
        for index in 0..<5 { #expect(await following.see(quad, in: frame(Double(index) / 10), shots: &shots) == nil) }
        #expect(shots.frames == 5)
        #expect(!shots.isKnownPlate)
    }

    @Test func aPictureNobodyReadGivesWayToTheViewTheNumberCameFrom() {
        var following = PlateFollowing(config: .forModel, reader: nil, verifier: nil)
        let shots = PlateSnapshots(firstSeen: 0)
        #expect(following.listedPicture(of: shots, for: "7ABC123") == .givesWay)
        following.checksIdentity = false
        #expect(following.listedPicture(of: shots, for: "7ABC123") == .stays)
    }

    @Test func aSettledPlateIsNotReadAgainWithoutAReader() async {
        let following = PlateFollowing(config: .forModel, reader: nil, verifier: nil)
        var last: Double?
        #expect(await following.slid(quad, in: frame(3), from: "7ABC123", lastLook: &last) == nil)
        #expect(last == nil)
    }
}
