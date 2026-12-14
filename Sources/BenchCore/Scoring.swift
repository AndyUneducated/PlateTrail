import Foundation

/// One accepted single-frame reading.
public struct FrameRead: Codable, Sendable, Equatable {
    public var time: Double
    public var text: String
    public var confidence: Float

    public init(time: Double, text: String, confidence: Float) {
        self.time = time
        self.text = text
        self.confidence = confidence
    }
}

public struct Score: Codable, Sendable, Equatable {
    /// Plates annotated as clearly readable.
    public var clearTotal = 0
    /// Of those, read correctly in at least one frame while visible.
    public var clearReadOnce = 0
    /// Of those, read correctly often enough to count as a candidate, the closer stand-in for multi-frame voting.
    public var clearReadStable = 0
    /// Distinct texts that came up repeatedly within a short window.
    public var candidates = 0
    /// Candidates that match no annotated plate at all.
    public var wrongCandidates = 0

    public init() {}

    public var readRateOnce: Double { clearTotal == 0 ? 0 : Double(clearReadOnce) / Double(clearTotal) }
    public var readRateStable: Double { clearTotal == 0 ? 0 : Double(clearReadStable) / Double(clearTotal) }
    public var misrecordRate: Double { candidates == 0 ? 0 : Double(wrongCandidates) / Double(candidates) }

    public static func + (a: Score, b: Score) -> Score {
        var s = Score()
        s.clearTotal = a.clearTotal + b.clearTotal
        s.clearReadOnce = a.clearReadOnce + b.clearReadOnce
        s.clearReadStable = a.clearReadStable + b.clearReadStable
        s.candidates = a.candidates + b.candidates
        s.wrongCandidates = a.wrongCandidates + b.wrongCandidates
        return s
    }
}

public enum Scoring {
    /// Seconds a read may fall outside an annotated interval and still count.
    public static let timeTolerance = 1.0
    /// Length in seconds of the window in which repeated reads make a candidate.
    public static let window = 1.0

    /// Texts read at least `minFrames` times within some `window`-second span.
    public static func candidates(in reads: [FrameRead], minFrames: Int) -> Set<String> {
        var result: Set<String> = []
        for (text, group) in Dictionary(grouping: reads, by: \.text) {
            let times = group.map(\.time).sorted()
            if maxCount(times, within: window) >= minFrames { result.insert(text) }
        }
        return result
    }

    public static func score(reads: [FrameRead], truth: GroundTruth, minFrames: Int) -> Score {
        var score = Score()
        let known = Set(truth.plates.map(\.text))
        let found = candidates(in: reads, minFrames: minFrames)
        score.candidates = found.count
        score.wrongCandidates = found.subtracting(known).count

        for plate in truth.plates where plate.readability == .clear {
            score.clearTotal += 1
            let times = reads
                .filter { $0.text == plate.text && $0.time >= plate.start - timeTolerance && $0.time <= plate.end + timeTolerance }
                .map(\.time).sorted()
            if !times.isEmpty { score.clearReadOnce += 1 }
            if maxCount(times, within: window) >= minFrames { score.clearReadStable += 1 }
        }
        return score
    }

    private static func maxCount(_ sorted: [Double], within span: Double) -> Int {
        var best = 0, lower = 0
        for upper in sorted.indices {
            while sorted[upper] - sorted[lower] > span { lower += 1 }
            best = max(best, upper - lower + 1)
        }
        return best
    }
}
