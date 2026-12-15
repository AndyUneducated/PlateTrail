import Foundation

/// Collects single-frame readings of one tracked thing until they agree.
public protocol Aggregator<Reading, Result>: Sendable {
    associatedtype Reading: Sendable
    associatedtype Result: Sendable
    init()
    mutating func add(_ reading: Reading)
    /// 0...1: how close the readings are to a settled result.
    var progress: Double { get }
    /// The settled result, once there is one.
    var result: Result? { get }
}

/// What the pipeline reports about one tracked thing in one frame.
public enum PipelineEvent<Result: Sendable>: Sendable {
    /// Seen, not settled yet. Drawn as a tightening outline.
    case locking(TrackID, Quad, progress: Double)
    /// Settled for the first time. Emitted once per distinct result.
    case confirmed(TrackID, Quad, Result)
    /// Settled earlier, by this track or by another one with the same result. Drawn as a quiet outline.
    case recorded(TrackID, Quad, Result)
    /// Gone from view.
    case lost(TrackID)
}

/// Detect, track, read, aggregate. Knows nothing about what is being recognized.
public actor Pipeline<Detector: RegionDetector, Recognizer: ContentRecognizer, Votes: Aggregator, Key: Hashable & Sendable>
where Votes.Reading == Recognizer.Content {
    private let detector: Detector
    private let recognizer: Recognizer
    private let key: @Sendable (Votes.Result) -> Key
    private var tracker: RegionTracker
    private var votes: [TrackID: Votes] = [:]
    private var settled: [TrackID: Votes.Result] = [:]
    private var seenKeys: Set<Key> = []
    /// Consecutive failed reads per track, and the frame count before the next attempt.
    private var misses: [TrackID: (count: Int, wait: Int)] = [:]
    /// At most this many unsettled regions are read per frame, largest first, to bound the work.
    public var maximumReadsPerFrame = 4

    /// - Parameter key: what makes two results the same thing, so the second sighting is not confirmed again.
    public init(detector: Detector, recognizer: Recognizer, votes: Votes.Type = Votes.self, tracker: RegionTracker = RegionTracker(),
                key: @escaping @Sendable (Votes.Result) -> Key) {
        self.detector = detector
        self.recognizer = recognizer
        self.tracker = tracker
        self.key = key
    }

    public func setMaximumReadsPerFrame(_ value: Int) {
        maximumReadsPerFrame = max(1, value)
    }

    /// Marks results as already known, for example when a trip resumes.
    public func markKnown(_ keys: some Sequence<Key>) {
        seenKeys.formUnion(keys)
    }

    public func process(_ frame: Frame) async throws -> [PipelineEvent<Votes.Result>] {
        let regions = try await detector.detect(in: frame)
        let (matched, lost) = tracker.update(with: regions, at: frame.time)
        var events: [PipelineEvent<Votes.Result>] = []
        var reads = 0

        for track in matched.sorted(by: { $0.quad.boundingBox.width > $1.quad.boundingBox.width }) {
            if let result = settled[track.id] {
                events.append(.recorded(track.id, track.quad, result))
                continue
            }
            var aggregate = votes[track.id] ?? Votes()
            // Something that keeps yielding nothing readable is probably not what we are looking for:
            // try it less and less often, so reading effort goes to the regions that pay off.
            let backoff = misses[track.id] ?? (0, 0)
            if backoff.wait > 0 {
                misses[track.id] = (backoff.count, backoff.wait - 1)
            } else if reads < maximumReadsPerFrame {
                reads += 1
                if let reading = try await recognizer.recognize(Region(quad: track.quad, confidence: track.confidence), in: frame) {
                    aggregate.add(reading)
                    misses[track.id] = nil
                } else {
                    let count = backoff.count + 1
                    misses[track.id] = (count, min(15, (1 << min(count, 4)) - 1))
                }
            }
            votes[track.id] = aggregate
            if let result = aggregate.result {
                settled[track.id] = result
                votes[track.id] = nil
                if seenKeys.insert(key(result)).inserted {
                    events.append(.confirmed(track.id, track.quad, result))
                } else {
                    events.append(.recorded(track.id, track.quad, result))
                }
            } else {
                events.append(.locking(track.id, track.quad, progress: aggregate.progress))
            }
        }
        for id in lost {
            votes[id] = nil
            settled[id] = nil
            misses[id] = nil
            events.append(.lost(id))
        }
        return events
    }

    /// Forgets every track and every known result.
    public func reset() {
        tracker.reset()
        votes.removeAll()
        settled.removeAll()
        misses.removeAll()
        seenKeys.removeAll()
    }
}
