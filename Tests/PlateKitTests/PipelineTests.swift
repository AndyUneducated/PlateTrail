import CoreGraphics
import Foundation
import RecognitionPipeline
import Testing
import TestSupport
@testable import PlateKit

/// Reports whatever regions the script lists for the frame's time.
private struct ScriptedDetector: RegionDetector {
    let script: @Sendable (Double) -> [Region]
    func detect(in frame: Frame) async throws -> [Region] { script(frame.time) }
}

/// Reads a plate according to where the region is: left half one plate, right half another.
private struct ScriptedRecognizer: ContentRecognizer {
    let read: @Sendable (Region, Double) -> String?
    func recognize(_ region: Region, in frame: Frame) async throws -> PlateRead? {
        read(region, frame.time).map { PlateRead(text: $0, confidence: 1, quad: region.quad) }
    }
}

/// A plate that reads on every fourth frame; the other frames are near misses or nothing, as told.
private struct FlickeringRecognizer: ContentRecognizer {
    let between: Attempt<PlateRead>
    let looks: Counter
    func recognize(_ region: Region, in frame: Frame) async throws -> PlateRead? {
        if case .read(let read) = try await attempt(region, in: frame) { return read }
        return nil
    }
    func attempt(_ region: Region, in frame: Frame) async throws -> Attempt<PlateRead> {
        looks.increment()
        return Int((frame.time * 30).rounded()) % 4 == 0 ? .read(PlateRead(text: "7ABC123", confidence: 1, quad: region.quad)) : between
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

private func region(_ x: CGFloat) -> Region { Region(quad: Quad(rect: CGRect(x: x, y: 0.5, width: 0.1, height: 0.05)), confidence: 1) }
private func frame(_ index: Int) -> Frame { Frame(pixelBuffer: VideoWriter.solid(width: 64, height: 36, gray: 0), time: Double(index) / 30) }

private typealias PlatePipeline = Pipeline<ScriptedDetector, ScriptedRecognizer, PlateVoter, String>

/// Can read only what stands at the left edge, and counts its looks.
private struct OneReadable: ContentRecognizer {
    let looks: Counter
    func isReadable(_ region: Region, in frame: Frame) -> Bool { region.quad.boundingBox.minX < 0.04 }
    func recognize(_ region: Region, in frame: Frame) async throws -> PlateRead? { nil }
    func attempt(_ region: Region, in frame: Frame, after earlier: [PlateRead]) async throws -> Attempt<PlateRead> { looks.increment(); return .notYet }
}

@Suite struct PipelineTests {
    @Test func locksThenConfirmsOnceThenStaysRecorded() async throws {
        let pipeline = PlatePipeline(detector: ScriptedDetector { _ in [region(0.2)] },
                                     recognizer: ScriptedRecognizer { _, _ in "7ABC123" }, key: \.text)
        var kinds: [String] = []
        for index in 0..<8 {
            for event in try await pipeline.process(frame(index)) {
                switch event {
                case let .locking(_, _, progress): kinds.append("L\(Int(progress * 5))")
                case let .confirmed(_, _, plate): kinds.append("C:\(plate.text)")
                case .recorded: kinds.append("R")
                case .lost: kinds.append("X")
                }
            }
        }
        #expect(kinds == ["L1", "L2", "L3", "L4", "C:7ABC123", "R", "R", "R"])
    }

    @Test func thePlateLeavingAndComingBackIsNotConfirmedTwice() async throws {
        let pipeline = PlatePipeline(detector: ScriptedDetector { time in (time < 0.3 || time > 1.5) ? [region(0.2)] : [] },
                                     recognizer: ScriptedRecognizer { _, _ in "7ABC123" }, key: \.text)
        var confirmed = 0, lost = 0, recorded = 0
        for index in 0..<70 {
            for event in try await pipeline.process(frame(index)) {
                if case .confirmed = event { confirmed += 1 }
                if case .lost = event { lost += 1 }
                if case .recorded = event { recorded += 1 }
            }
        }
        #expect(confirmed == 1)
        #expect(lost == 1)
        #expect(recorded > 10)
    }

    /// Three poor frames between every good one. Made to wait after each, the plate never gets its five readings;
    /// looked at again at once, it settles. The app waits: see `Pipeline.waitsAfterNearMisses` for why.
    @Test func aNearMissMakesAPlateWaitUnlessToldOtherwise() async throws {
        func confirmations(waiting: Bool) async throws -> (confirmed: Int, looks: Int) {
            let looks = Counter()
            let pipeline = Pipeline<ScriptedDetector, FlickeringRecognizer, PlateVoter, String>(
                detector: ScriptedDetector { _ in [region(0.2)] }, recognizer: FlickeringRecognizer(between: .nearly, looks: looks), key: \.text)
            await pipeline.setWaitsAfterNearMisses(waiting)
            var confirmed = 0
            for index in 0..<30 {
                for case .confirmed in try await pipeline.process(frame(index)) { confirmed += 1 }
            }
            return (confirmed, looks.value)
        }
        let waiting = try await confirmations(waiting: true), eager = try await confirmations(waiting: false)
        #expect(waiting.confirmed == 0)
        #expect(eager.confirmed == 1)
        #expect(waiting.looks < eager.looks)
    }

    /// A plate still too small to read is not made to wait: it is growing, and finding that out cost nothing.
    @Test func aPlateTooSmallToReadYetIsLookedAtEveryFrame() async throws {
        let looks = Counter()
        let pipeline = Pipeline<ScriptedDetector, FlickeringRecognizer, PlateVoter, String>(
            detector: ScriptedDetector { _ in [region(0.2)] }, recognizer: FlickeringRecognizer(between: .notYet, looks: looks), key: \.text)
        var confirmed = 0
        for index in 0..<30 {
            for case .confirmed in try await pipeline.process(frame(index)) { confirmed += 1 }
        }
        #expect(confirmed == 1)
    }

    /// With the share rule on, a plate whose looks are mostly near misses does not settle however many readings it has.
    @Test func aPlateThatMostlyNearMissesCanBeHeldBack() async throws {
        let pipeline = Pipeline<ScriptedDetector, FlickeringRecognizer, PlateVoter, String>(
            detector: ScriptedDetector { _ in [region(0.2)] }, recognizer: FlickeringRecognizer(between: .nearly, looks: Counter()), key: \.text)
        await pipeline.setWaitsAfterNearMisses(false)
        await pipeline.setMinimumCleanShare(0.7)
        var confirmed = 0
        for index in 0..<60 {
            for case .confirmed in try await pipeline.process(frame(index)) { confirmed += 1 }
        }
        #expect(confirmed == 0)
    }

    /// The share rule counts near misses whether or not they make a plate wait.
    @Test func theShareRuleHoldsWithWaitingOnToo() async throws {
        let pipeline = Pipeline<ScriptedDetector, FlickeringRecognizer, PlateVoter, String>(
            detector: ScriptedDetector { _ in [region(0.2)] }, recognizer: FlickeringRecognizer(between: .nearly, looks: Counter()), key: \.text)
        await pipeline.setMaximumWait(0)
        await pipeline.setMinimumCleanShare(0.7)
        var confirmed = 0
        for index in 0..<200 {
            for case .confirmed in try await pipeline.process(frame(index)) { confirmed += 1 }
        }
        #expect(confirmed == 0)
    }

    /// Twelve plates too far off to read, wider in the list than none: they must not take turns from the one that can be read.
    @Test func plateTooSmallToReadTakesNoTurn() async throws {
        let looks = Counter()
        let pipeline = Pipeline<ScriptedDetector, OneReadable, PlateVoter, String>(
            detector: ScriptedDetector { _ in (0..<12).map { region(CGFloat($0) * 0.08) } }, recognizer: OneReadable(looks: looks), key: \.text)
        await pipeline.setMaximumReadsPerFrame(2)
        for index in 0..<4 { _ = try await pipeline.process(frame(index)) }
        #expect(looks.value == 4)
    }

    @Test func twoPlatesAreConfirmedSeparately() async throws {
        let pipeline = PlatePipeline(detector: ScriptedDetector { _ in [region(0.1), region(0.7)] },
                                     recognizer: ScriptedRecognizer { region, _ in region.quad.center.x < 0.5 ? "AAA1111" : "BBB2222" }, key: \.text)
        var texts: [String] = []
        for index in 0..<10 {
            for case let .confirmed(_, _, plate) in try await pipeline.process(frame(index)) { texts.append(plate.text) }
        }
        #expect(texts.sorted() == ["AAA1111", "BBB2222"])
    }

    @Test func anUnreadableRegionNeverConfirmsAndIsReportedLost() async throws {
        let pipeline = PlatePipeline(detector: ScriptedDetector { time in time < 0.5 ? [region(0.2)] : [] },
                                     recognizer: ScriptedRecognizer { _, _ in nil }, key: \.text)
        var sawLost = false
        for index in 0..<40 {
            for event in try await pipeline.process(frame(index)) {
                if case .confirmed = event { Issue.record("confirmed something that was never read") }
                if case let .locking(_, _, progress) = event { #expect(progress == 0) }
                if case .lost = event { sawLost = true }
            }
        }
        #expect(sawLost)
    }

    @Test func aRegionThatNeverReadsIsTriedLessAndLessOften() async throws {
        let attempts = Counter()
        let pipeline = PlatePipeline(detector: ScriptedDetector { _ in [region(0.2)] },
                                     recognizer: ScriptedRecognizer { _, _ in attempts.increment(); return nil }, key: \.text)
        // Every third frame, ten a second: waits are in time, not in frames.
        for index in 0..<60 { _ = try await pipeline.process(frame(index * 3)) }
        // 60 frames, but far fewer than 60 reads.
        #expect(attempts.value >= 5 && attempts.value <= 12)
    }

    @Test func backingOffEndsAsSoonAsSomethingIsRead() async throws {
        let pipeline = PlatePipeline(detector: ScriptedDetector { _ in [region(0.2)] },
                                     recognizer: ScriptedRecognizer { _, time in time < 0.5 ? nil : "7ABC123" }, key: \.text)
        var confirmedAt: Double?
        for index in 0..<90 {
            for case .confirmed in try await pipeline.process(frame(index)) where confirmedAt == nil { confirmedAt = Double(index) / 30 }
        }
        // Readable from 0.5 s; even after backing off it is confirmed within the next second.
        #expect((confirmedAt ?? 9) < 1.5)
    }

    @Test func knownPlatesAreNotConfirmedAgain() async throws {
        let pipeline = PlatePipeline(detector: ScriptedDetector { _ in [region(0.2)] },
                                     recognizer: ScriptedRecognizer { _, _ in "7ABC123" }, key: \.text)
        await pipeline.markKnown(["7ABC123"])
        for index in 0..<10 {
            for event in try await pipeline.process(frame(index)) {
                if case .confirmed = event { Issue.record("a plate already in the trip was confirmed again") }
            }
        }
    }

    @Test func flickeringReadingsDoNotConfirm() async throws {
        let pipeline = PlatePipeline(detector: ScriptedDetector { _ in [region(0.2)] },
                                     recognizer: ScriptedRecognizer { _, time in Int((time * 30).rounded()) % 2 == 0 ? "WYK81Y" : "WYKB1Y" }, key: \.text)
        for index in 0..<40 {
            for event in try await pipeline.process(frame(index)) {
                if case .confirmed = event { Issue.record("confirmed a plate the frames disagreed on") }
            }
        }
    }
}
