import Foundation
import Testing
@testable import BenchCore

@Suite struct ScoringTests {
    let truth = GroundTruth(video: "v", condition: "day-highway", plates: [
        .init(text: "7ABC123", start: 10, end: 15, readability: .clear),
        .init(text: "KLM4821", start: 20, end: 25, readability: .clear),
        .init(text: "DOUBT77", start: 30, end: 32, readability: .doubtful),
        .init(text: "FAR0000", start: 40, end: 42, readability: .unreadable),
    ])

    func reads(_ text: String, _ times: [Double]) -> [FrameRead] {
        times.map { FrameRead(time: $0, text: text, confidence: 1) }
    }

    @Test func singleMatchCountsAsReadOnceButNotStable() {
        let s = Scoring.score(reads: reads("7ABC123", [12]), truth: truth, minFrames: 3)
        #expect(s.clearTotal == 2)
        #expect(s.clearReadOnce == 1)
        #expect(s.clearReadStable == 0)
        #expect(s.candidates == 0)
    }

    @Test func repeatedMatchIsStable() {
        let s = Scoring.score(reads: reads("7ABC123", [12, 12.1, 12.2]), truth: truth, minFrames: 3)
        #expect(s.clearReadStable == 1)
        #expect(s.candidates == 1)
        #expect(s.wrongCandidates == 0)
    }

    @Test func matchOutsideIntervalAndToleranceDoesNotCount() {
        let s = Scoring.score(reads: reads("7ABC123", [17, 17.1, 17.2]), truth: truth, minFrames: 3)
        #expect(s.clearReadOnce == 0)
        #expect(Scoring.score(reads: reads("7ABC123", [15.9]), truth: truth, minFrames: 3).clearReadOnce == 1)
    }

    @Test func doubtfulAndUnreadablePlatesAreNeitherCountedNorWrong() {
        let s = Scoring.score(reads: reads("DOUBT77", [30, 30.1, 30.2]) + reads("FAR0000", [40, 40.1, 40.2]), truth: truth, minFrames: 3)
        #expect(s.clearTotal == 2)
        #expect(s.candidates == 2)
        #expect(s.wrongCandidates == 0)
    }

    @Test func repeatedUnknownTextIsAWrongCandidate() {
        let s = Scoring.score(reads: reads("EXIT25", [5, 5.1, 5.2]) + reads("ONCE1", [6]), truth: truth, minFrames: 3)
        #expect(s.candidates == 1)
        #expect(s.wrongCandidates == 1)
        #expect(s.misrecordRate == 1)
    }

    @Test func readsSpreadOverTimeAreNotACandidate() {
        #expect(Scoring.candidates(in: reads("EXIT25", [1, 5, 9]), minFrames: 3).isEmpty)
    }

    @Test func ratesAreZeroWithNothingToScore() {
        let s = Score()
        #expect(s.readRateOnce == 0 && s.readRateStable == 0 && s.misrecordRate == 0)
    }

    @Test func summaryNeverContainsPlateText() {
        var score = Score(); score.clearTotal = 4; score.clearReadOnce = 3; score.clearReadStable = 2
        let result = RunResult(video: "a.mp4", detector: "rectangle-v1", stride: 3, reads: reads("7ABC123", [1]), framesProcessed: 10, regionsPerFrame: 1, msPerFrame: 20, frameWidth: 1920, frameHeight: 1080)
        let text = Report.summarize([BenchOutput(result: result, condition: "day-highway", score: score)])
        #expect(!text.contains("7ABC123"))
        #expect(text.contains("day-highway"))
        #expect(text.contains("75.0%"))
    }
}

@Suite struct GroundTruthTests {
    func file(_ json: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("truth-\(UUID().uuidString).json")
        try Data(json.utf8).write(to: url)
        return url
    }

    @Test func loadsValidFile() throws {
        let url = try file(#"{"video":"a.mp4","condition":"night","plates":[{"text":"7ABC123","start":1,"end":2,"readability":"clear"}]}"#)
        let truth = try GroundTruth.load(url)
        #expect(truth.plates.count == 1 && truth.condition == "night")
    }

    @Test(arguments: [
        #"{"video":"a.mp4","plates":[]}"#,
        #"{"video":"a.mp4","condition":"night","plates":[{"text":"X1","start":1,"end":2,"readability":"maybe"}]}"#,
        #"{"video":"a.mp4","condition":"night","plates":[{"text":"X1","start":5,"end":2,"readability":"clear"}]}"#,
        "not json",
    ])
    func rejectsBadFileNamingIt(json: String) throws {
        let url = try file(json)
        #expect {
            _ = try GroundTruth.load(url)
        } throws: { error in
            (error as? GroundTruth.LoadFailure)?.file == url.lastPathComponent
        }
    }

    @Test func missingFileIsReported() {
        #expect(throws: GroundTruth.LoadFailure.self) {
            _ = try GroundTruth.load(URL(fileURLWithPath: "/nonexistent/truth.json"))
        }
    }
}
