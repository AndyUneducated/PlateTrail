import Foundation
import Testing
@testable import PlateKit

@Suite struct SessionProfileTests {
    /// What each mode comes to. A change here is a change to what trips record: re-measure before editing the figures.
    @Test func modesAreAsMeasured() {
        let steady = SessionProfile.steady, most = SessionProfile.most
        #expect(steady.agreeingPictures == 2 && steady.endorsedPictures == 1)
        #expect(most.agreeingPictures == 2 && most.endorsedPictures == 0)
        #expect(steady.reading == .forModel && most.reading == .forModelLed)
        #expect(!SessionProfile.confirmedOnly.collectsPictures)
        for profile in SessionProfile.all {
            #expect(profile.detectorConfidence == 0.35 && profile.verifierConfidence == 0.7 && profile.readsPerFrame == 8)
            #expect(profile.search == SessionProfile.Search())
            #expect(SessionProfile.named(profile.name) == profile)
        }
    }

    @Test func survivesJSON() throws {
        for profile in SessionProfile.all {
            #expect(try JSONDecoder().decode(SessionProfile.self, from: JSONEncoder().encode(profile)) == profile)
        }
    }

    @Test func pictureReaderFollowsTheProfile() {
        let reader = SessionProfile.steady.pictureReader(nil)
        #expect(reader.minimumAgreeing == 2 && reader.minimumEndorsed == 1)
        #expect(SessionProfile.most.pictureReader(nil).minimumEndorsed == 0)
    }

    @Test func fingerprintFollowsTheContents() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("weights"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("weights/w.bin")
        try Data([1, 2, 3]).write(to: file)
        let first = ModelFingerprint.of(folder)
        #expect(first?.count == 8 && ModelFingerprint.of(folder) == first)
        try Data([1, 2, 4]).write(to: file)
        #expect(ModelFingerprint.of(folder) != first)
        #expect(ModelFingerprint.of(folder.appendingPathComponent("none")) == nil)
    }
}
