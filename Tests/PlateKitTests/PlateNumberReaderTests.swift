import CoreGraphics
import RecognitionPipeline
import Synchronization
import Testing
import TestSupport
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
        #expect(PlateConfig.forModelLed.secondReader == .lead && PlateConfig.forModelLed.minimumEndorsedReadings == 0)
        #expect(PlateConfig.forModelLed.doubtfulEndorsedReadings == 1 && PlateConfig.forModelLed.agreeingReadings == 3)
        #expect(PlateConfig.forModelLed.unendorsedReadings == nil)
        #expect(PlateConfig.forModelLed.systemPadding == nil && PlateConfig.forModelLed.systemHeight == nil)
        #expect(PlateConfig.forModel.unendorsedReadings == 8 && PlateConfig.forModel.agreeingReadings == 4)
        #expect(PlateConfig.forModel.doubtfulEndorsedReadings == 3 && PlateConfig.forModel.systemPadding == 0.12)
        #expect(PlateConfig.forModelLed.minimumReadingWidth == 80 && PlateConfig.forModel.minimumReadingWidth == 100)
    }

    // MARK: - Sparing the system's recogniser

    private var plate: Region { Region(quad: Quad(rect: SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: 300).boundingBox), confidence: 1) }
    private func frame() -> Frame {
        Frame(pixelBuffer: SyntheticScene(items: [.init(kind: .plate(text: "7ABC123", stateName: nil), quad: SyntheticScene.frontal(center: CGPoint(x: 0.5, y: 0.55), pixelWidth: 300))]).render(), time: 0)
    }
    /// The Steady settings with a stand-in plate reader that always says "7ABC123" this surely.
    private func recognizer(sure confidence: Float) -> PlateTextRecognizer {
        PlateTextRecognizer(config: .forModel).with(other: { _ in ("7ABC123", confidence) }, as: .lead, minimumConfidence: 0.9)
    }
    private func earlier(endorsed: Int, then unendorsed: Int = 0) -> [PlateRead] {
        let quad = plate.quad
        return (0..<endorsed).map { _ in PlateRead(text: "7ABC123", confidence: 0.95, quad: quad) }
            + (0..<unendorsed).map { _ in PlateRead(text: "7ABC123", confidence: 0.95, quad: quad, endorsed: false) }
    }
    private func endorsed(_ attempt: Attempt<PlateRead>) -> Bool? {
        if case .read(let read) = attempt, read.text == "7ABC123" { return read.endorsed }
        return nil
    }

    @Test func theSystemsRecogniserIsAskedUntilItHasEndorsedEnough() async throws {
        let reader = recognizer(sure: 0.95)
        #expect(endorsed(try await reader.attempt(plate, in: frame(), after: [])) == true)
        #expect(endorsed(try await reader.attempt(plate, in: frame(), after: earlier(endorsed: 2))) == true)
    }

    @Test func onceItHasEndorsedEnoughItIsNotAskedAgain() async throws {
        // Unendorsed here means nobody asked: the picture is one the system's recogniser reads.
        #expect(endorsed(try await recognizer(sure: 0.95).attempt(plate, in: frame(), after: earlier(endorsed: 3))) == false)
    }

    @Test func endorsementsOfAnotherNumberDoNotSpareIt() async throws {
        let others = (0..<3).map { _ in PlateRead(text: "7ABC124", confidence: 0.95, quad: plate.quad) }
        #expect(endorsed(try await recognizer(sure: 0.95).attempt(plate, in: frame(), after: others)) == true)
    }

    @Test func aReadingThePlateReaderIsUnsureOfIsStillPutToTheSystems() async throws {
        #expect(endorsed(try await recognizer(sure: 0.5).attempt(plate, in: frame(), after: earlier(endorsed: 3))) == true)
    }

    @Test func anEndorsementAboutToLeaveTheVotersWindowDoesNotCount() async throws {
        // A full window whose three endorsements are its oldest readings: adding one more drops the first.
        let full = earlier(endorsed: 3, then: PlateVoter.window - 3)
        #expect(endorsed(try await recognizer(sure: 0.95).attempt(plate, in: frame(), after: full)) == true)
    }

    // MARK: - Asking the system's recogniser less about a plate it keeps failing on

    private func patient(_ patience: Int, every: Int = 4) -> PlateTextRecognizer {
        var config = PlateConfig.forModel
        config.systemPatience = patience
        config.systemRetryEvery = every
        return PlateTextRecognizer(config: config).with(other: { _ in ("7ABC123", 0.95) }, as: .lead, minimumConfidence: 0.9)
    }

    /// The picture is one the system's recogniser reads, so "not endorsed" here means it was not asked.
    @Test func afterSeveralUnendorsedReadingsRunningItIsLeftOut() async throws {
        #expect(endorsed(try await patient(4).attempt(plate, in: frame(), after: earlier(endorsed: 0, then: 3))) == true)
        #expect(endorsed(try await patient(4).attempt(plate, in: frame(), after: earlier(endorsed: 0, then: 4))) == false)
        #expect(endorsed(try await patient(4).attempt(plate, in: frame(), after: earlier(endorsed: 0, then: 6))) == false)
    }

    @Test func itIsTriedAgainEveryFewLooks() async throws {
        #expect(endorsed(try await patient(4).attempt(plate, in: frame(), after: earlier(endorsed: 0, then: 7))) == true)
        #expect(endorsed(try await patient(4).attempt(plate, in: frame(), after: earlier(endorsed: 0, then: 8))) == false)
        #expect(endorsed(try await patient(4).attempt(plate, in: frame(), after: earlier(endorsed: 0, then: 11))) == true)
    }

    @Test func anEndorsementStartsTheCountAgain() async throws {
        let mixed = earlier(endorsed: 0, then: 5) + earlier(endorsed: 1, then: 2)
        #expect(endorsed(try await patient(4).attempt(plate, in: frame(), after: mixed)) == true)
    }

    // MARK: - Where no endorsement is needed, none is asked for

    private func lenient(saying text: String) -> PlateTextRecognizer {
        var config = PlateConfig.forModel
        config.minimumEndorsedReadings = 0
        config.doubtfulEndorsedReadings = 1
        return PlateTextRecognizer(config: config).with(other: { _ in (text, 0.95) }, as: .lead, minimumConfidence: 0.9)
    }

    /// The picture is one the system's recogniser reads as 7ABC123, so an unendorsed 7ABC123 was never put to it.
    @Test func aNumberThatNeedsNoEndorsementIsNotPutToTheSystems() async throws {
        #expect(endorsed(try await lenient(saying: "7ABC123").attempt(plate, in: frame(), after: [])) == false)
    }

    /// A doubtful number still is, until it has the endorsement it needs. The stand-in reader calls the plate all digits
    /// and the system's recogniser reads 7ABC123, so being asked shows as a reading that is not endorsed and being
    /// spared would show the same; what differs is what the trace says happened.
    @Test func aDoubtfulNumberIsStillPutToTheSystems() async throws {
        let steps = Mutex<[String]>([])
        let moment = 4242.5
        PlateTrace.set { look in if look.time == moment, look.reader == "7572020" { steps.withLock { $0.append(look.step) } } }
        defer { PlateTrace.set(nil) }
        let scene = Frame(pixelBuffer: frame().pixelBuffer, time: moment)
        _ = try await lenient(saying: "7572020").attempt(plate, in: scene, after: [])
        let endorsedOnce = [PlateRead(text: "7572020", confidence: 0.95, quad: plate.quad)]
        _ = try await lenient(saying: "7572020").attempt(plate, in: scene, after: endorsedOnce)
        #expect(steps.withLock { $0 } == ["unendorsed", "spared"])
    }
}
