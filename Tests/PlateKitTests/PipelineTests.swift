import CoreGraphics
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

private func region(_ x: CGFloat) -> Region { Region(quad: Quad(rect: CGRect(x: x, y: 0.5, width: 0.1, height: 0.05)), confidence: 1) }
private func frame(_ index: Int) -> Frame { Frame(pixelBuffer: VideoWriter.solid(width: 64, height: 36, gray: 0), time: Double(index) / 30) }

private typealias PlatePipeline = Pipeline<ScriptedDetector, ScriptedRecognizer, PlateVoter, String>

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
