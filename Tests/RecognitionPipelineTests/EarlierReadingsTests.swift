import CoreGraphics
import Foundation
import Testing
import TestSupport
@testable import RecognitionPipeline

private struct OneRegion: RegionDetector {
    func detect(in frame: Frame) async throws -> [Region] {
        [Region(quad: Quad(rect: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.1)), confidence: 1)]
    }
}

/// Reads how many readings it was told of.
private struct CountingRecognizer: ContentRecognizer {
    func recognize(_ region: Region, in frame: Frame) async throws -> Int? { 0 }
    func attempt(_ region: Region, in frame: Frame, after earlier: [Int]) async throws -> Attempt<Int> { .read(earlier.count) }
}

private struct Keeper: Aggregator {
    var readings: [Int] = []
    mutating func add(_ reading: Int) { readings.append(reading) }
    var progress: Double { 0 }
    var result: [Int]? { readings.count >= 4 ? readings : nil }
}

@Suite struct EarlierReadingsTests {
    @Test func theRecognizerIsToldWhatEarlierFramesReadOfTheSameThing() async throws {
        let pipeline = Pipeline(detector: OneRegion(), recognizer: CountingRecognizer(), votes: Keeper.self, key: { $0 })
        var settled: [Int]?
        for index in 0..<4 {
            let frame = Frame(pixelBuffer: VideoWriter.solid(width: 640, height: 360, gray: 20), time: Double(index) / 30)
            for case .confirmed(_, _, let result) in try await pipeline.process(frame) { settled = result }
        }
        #expect(settled == [0, 1, 2, 3])
    }
}
