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
    /// The readings still being counted, oldest first, for a recognizer that can use them. None by default.
    var readings: [Reading] { get }
}

public extension Aggregator {
    var readings: [Reading] { [] }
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
    /// Consecutive failed reads per track, and when the next attempt is due.
    private var misses: [TrackID: (count: Int, until: TimeInterval)] = [:]
    /// At most this many unsettled regions are read per frame, largest first, to bound the work. They are read at the same time.
    public var maximumReadsPerFrame = 8
    /// A near miss (it passed for what we are looking for, and this frame's reading did not count) makes a region
    /// wait like any other failure. On by default: on driving footage, looking again at once recorded a third more
    /// plates and six wrong ones where there had been none. The regions that near-miss most are the ones misread.
    public var waitsAfterNearMisses = true
    /// The longest a region that keeps failing is left alone, in tenths of a second. The wait doubles with each failure up
    /// to this. (In frames until 2026-12-25: half a second on a quick phone and two on a hot one. A tenth is one frame at
    /// the ten a second the settings were measured at.)
    public var maximumWait = 15
    /// The frame in which each track was last read, so that turns can be taken.
    private var lastLook: [TrackID: Int] = [:]
    private var frameNumber = 0
    /// Good readings and near misses per track since it was first read.
    private var looks: [TrackID: (good: Int, poor: Int)] = [:]
    /// A track settles only while at least this share of its looks (good readings and near misses) were good readings.
    /// 0 switches the rule off.
    public var minimumCleanShare = 0.0
    /// Told of every look at every track, for measurement.
    private var observer: (@Sendable (TrackID, TimeInterval, Quad, Attempt<Recognizer.Content>) -> Void)?
    private let makeVotes: @Sendable () -> Votes

    /// What the last frame cost.
    public struct Stats: Sendable, Equatable {
        public var regions = 0
        public var reads = 0
        public var detectMilliseconds = 0.0
        public var readMilliseconds = 0.0
    }
    public private(set) var lastStats = Stats()

    /// - Parameter key: what makes two results the same thing, so the second sighting is not confirmed again.
    public init(detector: Detector, recognizer: Recognizer, votes: Votes.Type = Votes.self, tracker: RegionTracker = RegionTracker(),
                makeVotes: @escaping @Sendable () -> Votes = { Votes() },
                key: @escaping @Sendable (Votes.Result) -> Key) {
        self.makeVotes = makeVotes
        self.detector = detector
        self.recognizer = recognizer
        self.tracker = tracker
        self.key = key
    }

    /// Lets a key be confirmed again: for when whoever was told of it could not keep it.
    public func forget(_ key: Key) {
        seenKeys.remove(key)
        for id in Array(settled.keys) where settled[id].map(self.key) == key { settled[id] = nil }
    }

    /// Starts a track over as a new object: what it read so far, and what it settled as, are dropped. For a track that
    /// has slid from one plate onto another; otherwise it would go on being reported as the plate it settled as.
    public func restart(_ id: TrackID) {
        votes[id] = nil
        settled[id] = nil
        misses[id] = nil
        looks[id] = nil
        lastLook[id] = nil
    }

    public func setMinimumCleanShare(_ value: Double) {
        minimumCleanShare = value
    }

    public func setObserver(_ observer: (@Sendable (TrackID, TimeInterval, Quad, Attempt<Recognizer.Content>) -> Void)?) {
        self.observer = observer
    }

    public func setWaitsAfterNearMisses(_ value: Bool) {
        waitsAfterNearMisses = value
    }

    public func setMaximumWait(_ value: Int) {
        maximumWait = max(0, value)
    }

    public func setMaximumReadsPerFrame(_ value: Int) {
        maximumReadsPerFrame = max(1, value)
    }

    /// Marks results as already known, for example when a trip resumes.
    public func markKnown(_ keys: some Sequence<Key>) {
        seenKeys.formUnion(keys)
    }

    public func process(_ frame: Frame) async throws -> [PipelineEvent<Votes.Result>] {
        let clock = ContinuousClock()
        let started = clock.now
        let finding = StallRecorder.enter("find")
        let regions: [Region]
        do {
            regions = try await detector.detect(in: frame)
            StallRecorder.leave("find", finding)
        } catch {
            StallRecorder.leave("find", finding)
            throw error
        }
        let detected = clock.now
        let (matched, lost) = tracker.update(with: regions, at: frame.time)
        let ordered = matched.sorted { $0.quad.boundingBox.width > $1.quad.boundingBox.width }

        // Decide what to read this frame. Something that keeps yielding nothing readable is probably not what
        // we are looking for: it is tried less and less often, so reading effort goes to the regions that pay off.
        var due: [Track] = []
        for track in ordered where settled[track.id] == nil {
            // Half a frame's grace: a frame that comes a hair early is still the frame that was waited for.
            if let miss = misses[track.id], frame.time < miss.until - 0.05 { continue }
            // One still too small to read must not take a turn from one that can be read.
            if recognizer.isReadable(Region(quad: track.quad, confidence: track.confidence), in: frame) { due.append(track) }
        }
        // When more are due than one frame can read, the ones that have waited longest go first, and among those the
        // largest. Largest first alone would read the same few every frame and never reach the rest.
        frameNumber += 1
        var toRead = due
        if due.count > maximumReadsPerFrame {
            toRead = Array(due.enumerated().sorted { a, b in
                let la = lastLook[a.element.id] ?? 0, lb = lastLook[b.element.id] ?? 0
                return la != lb ? la < lb : a.offset < b.offset
            }.prefix(maximumReadsPerFrame).map(\.element))
        }
        for track in toRead { lastLook[track.id] = frameNumber }

        // Read them all at once.
        let recognizer = self.recognizer
        var readings: [TrackID: Attempt<Recognizer.Content>] = [:]
        let reading = StallRecorder.enter("read all")
        defer { StallRecorder.leave("read all", reading) }
        try await withThrowingTaskGroup(of: (TrackID, Attempt<Recognizer.Content>).self) { group in
            for track in toRead {
                let earlier = votes[track.id]?.readings ?? []
                group.addTask {
                    (track.id, try await recognizer.attempt(Region(quad: track.quad, confidence: track.confidence), in: frame, after: earlier))
                }
            }
            for try await (id, reading) in group { readings[id] = reading }
        }
        lastStats = Stats(regions: regions.count, reads: toRead.count,
                          detectMilliseconds: Self.milliseconds(detected - started), readMilliseconds: Self.milliseconds(clock.now - detected))

        var events: [PipelineEvent<Votes.Result>] = []
        for track in ordered {
            if let result = settled[track.id] {
                events.append(.recorded(track.id, track.quad, result))
                continue
            }
            var aggregate = votes[track.id] ?? makeVotes()
            if let attempted = readings[track.id] {
                switch attempted {
                case .read(let reading):
                    aggregate.add(reading)
                    misses[track.id] = nil
                    looks[track.id, default: (0, 0)].good += 1
                case .notYet:
                    misses[track.id] = nil
                case .nearly where !waitsAfterNearMisses:
                    // Looked at again in the very next frame.
                    misses[track.id] = nil
                    looks[track.id, default: (0, 0)].poor += 1
                case .nearly, .nothing:
                    if case .nearly = attempted { looks[track.id, default: (0, 0)].poor += 1 }
                    let count = (misses[track.id]?.count ?? 0) + 1
                    // The next frame is always one frame away, so a wait of n tenths ends n + 1 tenths from now.
                    misses[track.id] = (count, frame.time + Double(min(maximumWait, (1 << min(count, 4)) - 1) + 1) * 0.1)
                }
            }
            votes[track.id] = aggregate
            if let attempted = readings[track.id] { observer?(track.id, frame.time, track.quad, attempted) }
            let tally = looks[track.id] ?? (0, 0)
            // A plate that reads cleanly in few of its frames is one the reader is guessing at.
            let clean = tally.good + tally.poor == 0 || Double(tally.good) / Double(tally.good + tally.poor) >= minimumCleanShare
            if clean, let result = aggregate.result {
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
            looks[id] = nil
            lastLook[id] = nil
            events.append(.lost(id))
        }
        return events
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
    }

    /// Forgets every track and every known result.
    public func reset() {
        tracker.reset()
        votes.removeAll()
        settled.removeAll()
        misses.removeAll()
        looks.removeAll()
        lastLook.removeAll()
        seenKeys.removeAll()
    }
}
