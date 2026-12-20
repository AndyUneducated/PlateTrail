import AppCore
import CoreGraphics
import CoreImage
import CoreML
import Foundation
import ImageIO
import Observation
import PlateKit
import PlateStore
import RecognitionPipeline
import UIKit
import UniformTypeIdentifiers

/// One plate outline on screen.
struct OverlayItem: Identifiable, Equatable {
    enum Phase: Equatable {
        /// Not settled yet; 0...1.
        case locking(Double)
        /// Already in the trip.
        case recorded
    }
    let id: TrackID
    var quad: Quad
    var phase: Phase
}

/// A just-recorded plate on its way from the camera picture to the list: its number, or its picture when the number is not known yet.
struct Flight: Identifiable {
    let id = UUID()
    let text: String
    let image: CGImage?
    let quad: Quad
}

/// One entry in the short list of latest plates.
enum TrayItem: Identifiable, Equatable {
    case text(String)
    /// A plate kept as a picture until its number is read.
    case picture(id: UUID, image: CGImage)

    var id: String {
        switch self {
        case let .text(text): "t-" + text
        case let .picture(id, _): "p-" + id.uuidString
        }
    }

    static func == (a: TrayItem, b: TrayItem) -> Bool { a.id == b.id }
}

/// What is remembered about a plate that is being watched but is not confirmed yet.
private struct Watch {
    var snapshots: PlateSnapshots
    var lastQuad: Quad
    /// Set once the plate has been saved as a picture.
    var pictureID: UUID?
    /// Without a verifier: whether one quick look found plate-like text. Nil until checked.
    var looksLikeAPlate: Bool?
    var firstSeen: TimeInterval { snapshots.firstSeen }
}

/// Runs recognition for one trip: feeds frames through the pipeline, records what is confirmed and publishes what to draw.
@Observable
final class RecognitionSession {
    enum State: Equatable { case idle, starting, running, failed(String) }

    private(set) var state: State = .idle
    private(set) var overlays: [OverlayItem] = []
    private(set) var flights: [Flight] = []
    /// Newest first.
    private(set) var recent: [TrayItem] = []
    private(set) var plateCount = 0
    /// Plates recorded in this trip that were also recorded on an earlier drive.
    private(set) var metBefore: Set<String> = []
    /// Plates kept as pictures whose number has not been read yet. Not counted in `plateCount`.
    private(set) var pictureCount = 0
    @ObservationIgnored private var watches: [TrackID: Watch] = [:]
    @ObservationIgnored private var partials = PartialPlates()
    /// Recorded plates whose state is still being looked for: votes so far, and whether a look is in progress.
    @ObservationIgnored private var stateSearch: [TrackID: (text: String, votes: [String: Int], lastTry: TimeInterval, busy: Bool)] = [:]
    @ObservationIgnored private var mode: RecognitionMode = .steady
    /// The verifier and the plate reader, kept for reading pictures and deciding which regions go into the list as pictures.
    @ObservationIgnored private var verifier: PlateKit.PlateVerifier?
    @ObservationIgnored private var plateReader: PlateKit.PlateNumberReader?
    @ObservationIgnored private let pictureRules = PictureRules.standard
    /// The trip's debug log, when debug logs are on.
    @ObservationIgnored private var tripLog: TripLog?
    @ObservationIgnored private var readingConfig: PlateConfig = .forModel
    private(set) var startedAt: Date?
    private(set) var frameSize = CGSize(width: 16, height: 9)
    /// Set only when frames come from a file; the camera has its own preview layer.
    private(set) var previewImage: CGImage?
    private(set) var cameraSession: AVCaptureSessionBox?
    private(set) var thermalThrottled = false
    /// The trained plate detector could not be loaded and the basic rectangle detector is standing in for it.
    /// Far fewer plates are found that way, so the screen says so instead of leaving a quiet trip unexplained.
    private(set) var basicDetection = false
    private(set) var tooDark = false
    private(set) var lensSmudged = false
    private(set) var detectorName = ""

    /// Smoothed cost of recent frames, shown when the performance display is on.
    struct Performance: Equatable {
        var framesPerSecond = 0.0
        var detectMilliseconds = 0.0
        var readMilliseconds = 0.0
        var regions = 0
        var reads = 0
    }
    private(set) var performance = Performance()
    @ObservationIgnored private var lastFrameInstant: ContinuousClock.Instant?
    @ObservationIgnored private var smoothedFrameSeconds = 0.0

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var tripID: UUID?
    /// Tracks whose plate has already been counted in the store, so a plate met again is counted once per meeting.
    @ObservationIgnored private var counted: Set<TrackID> = []
    @ObservationIgnored private var stateTries: [TrackID: Int] = [:]
    @ObservationIgnored private var pipelineForget: ((String) async -> Void)?
    /// Old pictures are read one at a time, so a burst of them cannot crowd out the live picture.
    @ObservationIgnored private var stillReads: Task<Void, Never>?
    @ObservationIgnored private var smoothers: [TrackID: QuadSmoother] = [:]
    /// What each outline currently shows; eased toward the true progress so it glides instead of jumping.
    @ObservationIgnored private var shownProgress: [TrackID: Double] = [:]
    @ObservationIgnored private let store: PlateStore
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let location: LocationProvider
    @ObservationIgnored private let feedback: Feedback
    @ObservationIgnored private var camera: CameraSource?
    @ObservationIgnored private let imageContext = CIContext()

    init(store: PlateStore, settings: AppSettings, location: LocationProvider, feedback: Feedback) {
        self.store = store
        self.settings = settings
        self.location = location
        self.feedback = feedback
    }

    var isActive: Bool { state == .starting || state == .running }

    /// A movie to read instead of the camera: for the simulator, tests and demos.
    static var debugVideoURL: URL? {
        ProcessInfo.processInfo.environment["PLATETRAIL_VIDEO"].map { URL(fileURLWithPath: $0) }
    }

    func start() {
        guard !isActive else { return }
        state = .starting
        overlays = []; flights = []; recent = []; plateCount = 0; pictureCount = 0; metBefore = []; watches = [:]; partials.reset(); stateSearch = [:]; smoothers = [:]; shownProgress = [:]; performance = Performance(); lastFrameInstant = nil; smoothedFrameSeconds = 0
        counted = []; stateTries = [:]; thermalThrottled = false; basicDetection = false; tooDark = false; lensSmudged = false
        task = Task { await run() }
    }

    func stop() {
        task?.cancel()
        task = nil
        if state != .idle, case .failed = state {} else { state = .idle }
        tearDown()
    }

    /// Called when the trip has been closed in the store, and when one of its pictures has become a number.
    @ObservationIgnored var onTripChanged: (() -> Void)?

    /// Everything that ends with a trip, however it ended.
    private func tearDown() {
        camera?.stop()
        camera = nil
        cameraSession = nil
        location.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        let trip = tripID
        tripID = nil
        overlays = []
        stateSearch = [:]
        // Plates still being watched when the trip ends get the same treatment as ones that drove away.
        let unfinished = Array(watches.values)
        watches = [:]
        Task {
            guard let trip else { return }
            for watch in unfinished { await finish(watch, trip: trip) }
            try? await store.endTrip(trip)
            onTripChanged?()
        }
    }

    func dismissFailure() {
        state = .idle
    }

    func removeFlight(_ id: UUID) {
        flights.removeAll { $0.id == id }
    }

    /// How many plates are read in one frame when the phone is not hot.
    private static let readsPerFrame = 8

    private func run() async {
        do {
            let source: any FrameSource
            let paced: Bool
            if let url = Self.debugVideoURL {
                source = VideoFileSource(url: url)
                paced = true
            } else {
                guard CameraSource.isAvailable else { throw CameraSource.Failure.noCamera }
                guard await CameraSource.requestAccess() else { throw CameraSource.Failure.notAuthorized }
                try Task.checkCancellation()
                let camera = CameraSource()
                switch settings.lens {
                case .wide: try camera.configure(telephoto: false, zoom: 1, shortExposure: settings.shortExposure)
                case .wide2x: try camera.configure(telephoto: false, zoom: 2, shortExposure: settings.shortExposure)
                case .telephoto: try camera.configure(telephoto: true, zoom: 1, shortExposure: settings.shortExposure)
                }
                self.camera = camera
                cameraSession = AVCaptureSessionBox(camera.session)
                source = camera
                paced = false
            }

            let mode = settings.mode
            self.mode = mode
            let (detector, found, plain, effort) = await Self.makeDetector(relaxed: mode == .most)
            // The name says whether the second look is at work; it is shown with the performance figures and kept with the trip.
            let verifier = found == RectangleRegionDetector.identifier ? nil : await Self.makeVerifier()
            let reader = found == RectangleRegionDetector.identifier ? nil : await Self.makeReader()
            // "Most plates" lets the plate reader lead when the app has it; without it, the older quick way of reading.
            let led = mode == .most && reader != nil
            // Without the plate reader every reading is the system's own, read three times: nothing is left to endorse.
            let config: PlateConfig = {
                var config = led ? PlateConfig.forModelLed : plain
                if reader == nil { config.secondReader = nil; config.minimumEndorsedReadings = nil; config.unendorsedReadings = nil; config.agreeingReadings = nil; config.doubtfulEndorsedReadings = nil }
                return config
            }()
            let name = (verifier == nil ? found : found + "+verifier") + (reader != nil && config.secondReader != nil ? "+reader" : "")
            self.verifier = verifier
            self.plateReader = reader
            // Ending the trip while it was still starting: stop here, before anything is opened.
            try Task.checkCancellation()
            detectorName = name
            basicDetection = found == RectangleRegionDetector.identifier
            readingConfig = config
            // A test hook: never confirm live, so every plate has to go the long way round, through its pictures.
            let frames = ProcessInfo.processInfo.arguments.contains("-neverConfirmLive") ? 1_000_000 : config.agreeingReadings ?? (led ? 5 : mode.agreeingFrames)
            let pipeline = Pipeline<AnyRegionDetector, PlateTextRecognizer, PlateVoter, String>(
                detector: detector, recognizer: PlateTextRecognizer(config: config, verifiedBy: verifier).reading(with: reader),
                tracker: config.tracker,
                makeVotes: { PlateVoter(minimumReadings: frames, minimumEndorsed: config.minimumEndorsedReadings ?? 0, unendorsedReadings: config.unendorsedReadings, doubtfulEndorsed: config.doubtfulEndorsedReadings) }, key: \.text)
            await pipeline.setMinimumCleanShare(config.minimumCleanShare ?? 0)
            await pipeline.setWaitsAfterNearMisses(config.waitsAfterNearMisses ?? true)
            if let wait = config.maximumWait { await pipeline.setMaximumWait(wait) }
            let trip = try await store.startTrip(detector: name)
            if Task.isCancelled {
                try? await store.endTrip(trip)
                onTripChanged?()
                return
            }
            tripID = trip
            let readsPerFrame = config.maximumReadsPerFrame ?? Self.readsPerFrame
            await pipeline.setMaximumReadsPerFrame(readsPerFrame)
            var coolPolicy = HeatPolicy.normal
            coolPolicy.readsPerFrame = readsPerFrame
            var policy = coolPolicy
            pipelineForget = { [pipeline] key in await pipeline.forget(key) }
            startedAt = .now
            if !ProcessInfo.processInfo.arguments.contains("-noLocation") { location.start() }
            UIApplication.shared.isIdleTimerDisabled = true
            state = .running

            let began = ContinuousClock.now
            let everyFrame = ProcessInfo.processInfo.arguments.contains("-videoEveryFrame")
            var lastConditionCheck = -10.0
            var failuresInARow = 0
            // A record of where the time goes and, should the app stop moving, of where it stopped (see StallRecorder).
            // The main thread's beat comes from a timer on its own queue: a task would need one of the shared threads
            // to wake it, and would fall silent with them while the main thread was free.
            StallRecorder.begin()
            // With debug logs on, the trip keeps its own account of every frame and every look (see TripLog).
            let log: TripLog? = settings.saveDebugLogs ? TripLog(trip: trip, info: TripLog.environment + [
                ("mode", mode.rawValue), ("lens", settings.lens.rawValue), ("short exposure", settings.shortExposure ? "on" : "off"),
                ("detector", name), ("reads a frame", "\(readsPerFrame)"),
                ("settings", (try? JSONEncoder().encode(config)).map { String(decoding: $0, as: UTF8.self) } ?? "?"),
            ]) : nil
            if let log { PlateTrace.set { log.look($0) } }
            tripLog = log
            StallRecorder.watch(["frame loop", "main thread"], file: log?.folder.appendingPathComponent("stall.txt") ?? URL.cachesDirectory.appending(path: "stall.txt"))
            let pulse = DispatchSource.makeTimerSource(queue: .main)
            pulse.schedule(deadline: .now(), repeating: .milliseconds(250))
            pulse.setEventHandler { StallRecorder.beat("main thread") }
            pulse.resume()
            defer {
                pulse.cancel()
                StallRecorder.stopWatching()
                let steps = StallRecorder.report()
                try? steps.write(to: URL.cachesDirectory.appending(path: "steps.txt"), atomically: true, encoding: .utf8)
                if let log {
                    PlateTrace.set(nil)
                    // Pictures still being read after the trip ends are logged as they finish; closing waits for none.
                    log.close(steps: steps)
                }
            }
            for try await frame in source.frames() {
                StallRecorder.beat("frame loop")
                if Task.isCancelled { break }
                if paced {
                    // A file plays at its own speed, like the camera would. Tests ask for every frame instead,
                    // so their outcome does not depend on how fast the machine is.
                    let due = began + .milliseconds(Int(frame.time * 1000))
                    if everyFrame {
                    } else if due > .now {
                        try await Task.sleep(until: due, clock: .continuous)
                    } else if ContinuousClock.now - due > .milliseconds(120) {
                        // Behind schedule: drop this frame, as the camera would, instead of falling further behind.
                        continue
                    }
                    previewImage = imageContext.createCGImage(CIImage(cvPixelBuffer: frame.pixelBuffer), from: CGRect(origin: .zero, size: frame.size))
                }
                frameSize = frame.size
                log?.frameWidth = frame.size.width
                let frameBegan = ContinuousClock.now
                let heat = HeatPolicy.forState(ProcessInfo.processInfo.thermalState, normal: coolPolicy)
                let hot = heat.sparing
                if heat != policy {
                    policy = heat
                    thermalThrottled = hot
                    await pipeline.setMaximumReadsPerFrame(heat.readsPerFrame)
                    await effort?(heat.runBudget, heat.followedBetween)
                    log?.event(seconds: frame.time, kind: "heat", track: 0, text: "", detail: "\(ProcessInfo.processInfo.thermalState.rawValue): budget \(heat.runBudget), reads \(heat.readsPerFrame), pause \(heat.pauseMilliseconds) ms")
                }
                if frame.time - lastConditionCheck >= 2 {
                    lastConditionCheck = frame.time
                    let measuring = StallRecorder.enter("conditions")
                    let conditions = await FrameConditions.measure(frame)
                    StallRecorder.leave("conditions", measuring)
                    tooDark = conditions.isDark
                    lensSmudged = conditions.isSmudged
                }
                let events: [PipelineEvent<ConfirmedPlate>]
                do {
                    let processing = StallRecorder.enter("pipeline")
                    defer { StallRecorder.leave("pipeline", processing) }
                    events = try await pipeline.process(frame)
                    failuresInARow = 0
                } catch is CancellationError {
                    break
                } catch {
                    // One frame that could not be analysed is skipped; only a run of them ends the trip.
                    failuresInARow += 1
                    if failuresInARow >= 30 { throw error }
                    continue
                }
                let applying = StallRecorder.enter("apply")
                await apply(events, frame: frame, trip: trip)
                StallRecorder.leave("apply", applying)
                let stats = await pipeline.lastStats
                let now = ContinuousClock.now
                if let last = lastFrameInstant {
                    let seconds = Double((now - last).components.attoseconds) / 1e18 + Double((now - last).components.seconds)
                    // The time between frames is what is smoothed, not its inverse: two frames that happen to arrive
                    // a millisecond apart would otherwise count as a thousand frames a second and swamp the average.
                    smoothedFrameSeconds = smoothedFrameSeconds == 0 ? seconds : smoothedFrameSeconds + (seconds - smoothedFrameSeconds) * 0.15
                    performance.framesPerSecond = smoothedFrameSeconds > 0 ? 1 / smoothedFrameSeconds : 0
                    performance.detectMilliseconds += (stats.detectMilliseconds - performance.detectMilliseconds) * 0.15
                    performance.readMilliseconds += (stats.readMilliseconds - performance.readMilliseconds) * 0.15
                }
                performance.regions = stats.regions
                performance.reads = stats.reads
                if let log {
                    let spent = now - frameBegan
                    var confirmed = 0, again = 0, unsettled = 0
                    for event in events {
                        switch event {
                        case .confirmed: confirmed += 1
                        case .recorded: again += 1
                        case .locking: unsettled += 1
                        case .lost: break
                        }
                    }
                    log.frame(seconds: frame.time, total: Double(spent.components.seconds) * 1000 + Double(spent.components.attoseconds) / 1e15,
                              find: stats.detectMilliseconds, read: stats.readMilliseconds, regions: stats.regions, reads: stats.reads,
                              confirmed: confirmed, recordedAgain: again, unsettled: unsettled, hot: hot)
                }
                lastFrameInstant = now
                // Only when the heat is critical: a gap between frames so the phone can cool. See `HeatPolicy`.
                if policy.pauseMilliseconds > 0 { try await Task.sleep(for: .milliseconds(policy.pauseMilliseconds)) }
            }
            if !Task.isCancelled { stop() }
        } catch {
            // Ending the trip cancels whatever was in flight; that is not a failure, whatever error it surfaces as.
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            state = .failed((error as? LocalizedError)?.errorDescription ?? String(describing: error))
            tearDown()
        }
    }

    private func apply(_ events: [PipelineEvent<ConfirmedPlate>], frame: Frame, trip: UUID) async {
        var next: [OverlayItem] = []
        for event in events {
            switch event {
            case let .locking(id, quad, progress):
                // Progress can fall when a new frame disagrees with the earlier ones. That is shown, but eased.
                let shown = (shownProgress[id] ?? 0) + (progress - (shownProgress[id] ?? 0)) * 0.35
                shownProgress[id] = shown
                let smoothed = smooth(id, quad)
                next.append(OverlayItem(id: id, quad: smoothed, phase: .locking(shown)))
                if mode.collectsPictures { await watch(id, quad: quad, shown: smoothed, frame: frame, trip: trip) }
            case let .recorded(id, quad, plate):
                next.append(OverlayItem(id: id, quad: smooth(id, quad), phase: .recorded))
                if let watch = watches.removeValue(forKey: id), let picture = watch.pictureID {
                    // Watched as a new plate, it turned out to be one already in the trip: its picture joins that entry.
                    await resolve(picture, text: plate.text, confidence: plate.confidence, trip: trip)
                    counted.insert(id)
                } else if counted.insert(id).inserted {
                    // The same plate met again later in the trip: one more sighting, and a later "last seen".
                    _ = try? await store.record(text: plate.text, confidence: plate.confidence, image: nil, coordinate: location.coordinate, in: trip)
                }
                lookForState(id, text: plate.text, quad: quad, frame: frame, trip: trip)
            case let .confirmed(id, quad, confirmed):
                let shown = smooth(id, quad)
                next.append(OverlayItem(id: id, quad: shown, phase: .recorded))
                // A plate half hidden behind a vehicle reads as one end of its number. If the whole plate was recorded
                // a moment ago, this is that plate again; if this is the whole plate, the pieces give way to it below.
                var plate = (text: confirmed.text, confidence: confirmed.confidence)
                var pieces: [String] = []
                switch partials.judge(confirmed.text, at: frame.time) {
                case .whole: break
                case let .partOf(whole): plate.text = whole
                case let .completes(found): pieces = found
                }
                if let picture = watches[id]?.pictureID {
                    // Already in the list as a picture: the picture becomes its number, quietly.
                    await resolve(picture, text: plate.text, confidence: plate.confidence, trip: trip)
                } else {
                    let image = PerspectiveCropper.crop(quad, from: frame.pixelBuffer, outputHeight: 160).flatMap(Self.jpeg)
                    let outcome = try? await store.record(text: plate.text, confidence: plate.confidence, image: image,
                                                          coordinate: location.coordinate, in: trip)
                    if outcome == nil {
                        // The store could not save it. Let the plate be confirmed again rather than shown as recorded and lost.
                        await pipelineForget?(confirmed.text)
                    }
                    tripLog?.event(seconds: frame.time, kind: "number", track: id.rawValue, text: plate.text,
                                   detail: String(format: "%.1f s after first seen", frame.time - (watches[id]?.firstSeen ?? frame.time)))
                    if outcome == .added {
                        plateCount += 1
                        if let earlier = try? await store.otherTrips(with: plate.text, excluding: trip), !earlier.isEmpty { metBefore.insert(plate.text) }
                        push(.text(plate.text))
                        flights.append(Flight(text: plate.text, image: nil, quad: shown))
                        feedback.confirm(sound: settings.sound, haptics: settings.haptics)
                    }
                }
                for piece in pieces { await fold(piece, into: plate.text, trip: trip) }
                watches[id] = nil
                counted.insert(id)
            case let .lost(id):
                smoothers[id] = nil
                shownProgress[id] = nil
                stateSearch[id] = nil
                counted.remove(id)
                stateTries[id] = nil
                if let watch = watches.removeValue(forKey: id) { await finish(watch, trip: trip) }
            }
        }
        overlays = next
    }

    // MARK: Which state a recorded plate is from

    /// The state's name is printed small, so it is usually readable only after the number is, when the car is closer.
    /// A recorded plate is looked at again a few times a second, off the frame loop, until two looks name the same state.
    private func lookForState(_ id: TrackID, text: String, quad: Quad, frame: Frame, trip: UUID) {
        var search = stateSearch[id] ?? (text, [:], -10, false)
        // Each look that names nothing makes the next one wait longer, and after a dozen looks the plate is left alone:
        // a state name that cannot be read now will not become readable by asking again.
        let wait = 0.3 * pow(1.5, Double(min(stateTries[id] ?? 0, 8)))
        guard !search.busy, !thermalThrottled, stateTries[id] ?? 0 < 12, search.votes.values.max() ?? 0 < 2, frame.time - search.lastTry >= wait,
              quad.boundingBox.width * frame.size.width >= 150,
              // Cut out now, so the task below holds a small picture and not the whole camera frame.
              let crop = PerspectiveCropper.crop(quad, from: frame.pixelBuffer, outputHeight: 420) else { return }
        search.busy = true
        search.lastTry = frame.time
        stateSearch[id] = search
        stateTries[id, default: 0] += 1
        let recognizer = PlateTextRecognizer(config: readingConfig)
        Task { [weak self] in
            let state = try? await recognizer.state(in: crop)
            await self?.noteState(state ?? nil, for: id, trip: trip)
        }
    }

    private func noteState(_ state: USState?, for id: TrackID, trip: UUID) async {
        guard trip == tripID, var search = stateSearch[id] else { return }
        search.busy = false
        if let state {
            search.votes[state.code, default: 0] += 1
            // Two looks agreeing, and no other state ever named: that is the state.
            if search.votes[state.code] == 2, search.votes.count == 1 {
                _ = try? await store.setState(state.code, forPlate: search.text, in: trip)
            }
        }
        stateSearch[id] = search
    }

    /// A number recorded a moment ago was one end of this plate: it leaves the list and the whole plate stays.
    private func fold(_ piece: String, into whole: String, trip: UUID) async {
        guard (try? await store.absorb(piece, into: whole, in: trip)) == true else { return }
        onTripChanged?()
        guard trip == tripID else { return }
        plateCount = max(0, plateCount - 1)
        recent.removeAll { $0.id == "t-" + piece }
        metBefore.remove(piece)
    }

    private func push(_ item: TrayItem) {
        recent.removeAll { $0 == item }
        recent.insert(item, at: 0)
        if recent.count > 6 { recent.removeLast() }
    }

    // MARK: Plates that are not confirmed yet

    /// Seconds a plate may stay unconfirmed before it is saved as a picture, when there is no verifier to say sooner.
    private static let patience = 2.0

    /// Follows a plate that is not confirmed yet: keeps its best pictures and, as soon as it is known to be a plate,
    /// puts it into the list as a picture. Its number fills in later, from the frames or from the pictures.
    private func watch(_ id: TrackID, quad: Quad, shown: Quad, frame: Frame, trip: UUID) async {
        var watch = watches[id] ?? Watch(snapshots: PlateSnapshots(firstSeen: frame.time), lastQuad: shown)
        watch.lastQuad = shown
        _ = watch.snapshots.see(quad, in: frame, rules: pictureRules, config: readingConfig)
        // A region counts as a plate when the verifier says so and the plate reader makes out plate-like text on one of
        // its pictures: the verifier alone lets guardrails and signs through. See `PictureRules.minimumTextLength`.
        if let plateReader, watch.pictureID == nil, !thermalThrottled, let picture = watch.snapshots.pictureForTextCheck(pictureRules) {
            watch.snapshots.noteText((try? await plateReader.read(picture)) ?? nil, at: frame.time, rules: pictureRules, config: readingConfig)
        }
        if let verifier, watch.pictureID == nil, watch.snapshots.shouldAsk(pictureRules), !thermalThrottled,
           let look = PlateKit.PlateVerifier.cutOut(quad, from: frame.pixelBuffer), let confidence = try? await verifier.plateConfidence(look) {
            watch.snapshots.noteVerifier(confidence, at: frame.time, rules: pictureRules, textNeeded: plateReader != nil)
        }
        watches[id] = watch
        guard watch.pictureID == nil, !watch.snapshots.pictures.isEmpty else { return }
        if verifier != nil {
            if watch.snapshots.isKnownPlate { await collect(id, trip: trip, at: frame.time) }
        } else if frame.time - watch.firstSeen >= Self.patience {
            await collect(id, trip: trip, at: frame.time)
        }
    }

    /// Puts the plate into the list as a picture.
    private func collect(_ id: TrackID, trip: UUID, at time: TimeInterval) async {
        guard var watch = watches[id], watch.pictureID == nil, let best = watch.snapshots.pictures.last else { return }
        if verifier == nil {
            // Without the verifier, a picture is kept only when something plate-like can be made out on it.
            if watch.looksLikeAPlate == nil {
                watch.looksLikeAPlate = ((try? await PlateTextRecognizer(config: .forModelRelaxed).read(best.image)) ?? nil) != nil
                watches[id] = watch
            }
            guard watch.looksLikeAPlate == true else { return }
        }
        guard let data = Self.jpeg(best.image), let picture = try? await store.addPicture(data, coordinate: location.coordinate, in: trip) else { return }
        watch.pictureID = picture
        watches[id] = watch
        tripLog?.event(seconds: time, kind: "picture", track: id.rawValue, text: "", detail: String(format: "verifier %.2f, %.1f s after first seen",
                                                                                                    watch.snapshots.plateConfidence ?? 0, time - watch.firstSeen))
        pictureCount += 1
        push(.picture(id: picture, image: best.image))
        flights.append(Flight(text: "", image: best.image, quad: watch.lastQuad))
        feedback.confirm(sound: settings.sound, haptics: settings.haptics)
    }

    /// The plate has left the picture unconfirmed. If it went into the list as a picture, its kept pictures are read.
    private func finish(_ watch: Watch, trip: UUID) async {
        var watch = watch
        // Without the verifier, the rule before 2026-12-20: a plate followed long enough is saved as it leaves.
        if verifier == nil, watch.pictureID == nil, watch.snapshots.frames >= 8, let best = watch.snapshots.pictures.last {
            let plausible = ((try? await PlateTextRecognizer(config: .forModelRelaxed).read(best.image)) ?? nil) != nil
            if plausible, let data = Self.jpeg(best.image),
               let picture = try? await store.addPicture(data, coordinate: location.coordinate, in: trip) {
                watch.pictureID = picture
                if trip == tripID {
                    pictureCount += 1
                    push(.picture(id: picture, image: best.image))
                    flights.append(Flight(text: "", image: best.image, quad: watch.lastQuad))
                    feedback.confirm(sound: settings.sound, haptics: settings.haptics)
                }
            }
        }
        guard let picture = watch.pictureID else { return }
        let pictures = watch.snapshots.images
        let config = readingConfig
        // Pictures are read the way frames are: by the plate reader, with the system's recogniser asked to agree. Steady
        // wants two pictures and one agreement; "As many as possible" one picture, and agreement only for a doubtful number.
        var other: OtherPlateReader?
        if let plateReader { other = { crop in try await plateReader.read(crop) } }
        let reader = StillPlateReader(config: config, minimumAgreeing: mode.agreeingPictures, plateReader: other,
                                      minimumEndorsed: mode == .most ? 0 : 1, doubtfulEndorsed: config.doubtfulEndorsedReadings ?? 1)
        let log = tripLog, track = watch.snapshots.firstSeen
        // Off the frame loop: reading old pictures must never slow down the live picture.
        let earlier = stillReads
        stillReads = Task { [weak self] in
            await earlier?.value
            guard let result = try? await reader.read(pictures) else {
                // What each picture read as, for seeing why none settled. Only when debug logs are on.
                var seen: [String] = []
                if let log, let other {
                    for picture in pictures {
                        let theirs = (try? await other(picture)) ?? nil
                        seen.append(theirs.map { String(format: "%@ %.2f", $0.text, $0.confidence) } ?? "-")
                    }
                    log.event(seconds: track, kind: "picture unread", track: 0, text: "", detail: "\(pictures.count) pictures: " + seen.joined(separator: " / "))
                }
                return
            }
            log?.event(seconds: track, kind: "picture read", track: 0, text: result.text, detail: "\(result.agreeing) of \(pictures.count) pictures")
            await self?.resolve(picture, text: result.text, confidence: result.confidence, trip: trip)
        }
    }

    /// A picture's number has been read: it becomes a plate, or joins the plate already in the trip.
    private func resolve(_ picture: UUID, text: String, confidence: Double, trip: UUID) async {
        guard let outcome = try? await store.resolvePicture(picture, text: text, confidence: confidence) else { return }
        onTripChanged?()
        // A picture from a trip that has ended is settled in the store only; the screen now belongs to another trip.
        guard trip == tripID else { return }
        pictureCount = max(0, pictureCount - 1)
        let index = recent.firstIndex { $0.id == "p-" + picture.uuidString }
        switch outcome {
        case .resolved:
            plateCount += 1
            if let index { recent[index] = .text(text) } else { push(.text(text)) }
        default:
            if let index { recent.remove(at: index) }
        }
        // Quiet: the sound already played when the picture was taken.
    }

    private func smooth(_ id: TrackID, _ quad: Quad) -> Quad {
        var smoother = smoothers[id] ?? QuadSmoother()
        let value = smoother.update(toward: quad)
        smoothers[id] = smoother
        return value
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The second look at whatever reads as a plate number: is it a plate at all, or a bumper sticker, a badge, a sign?
    /// On unseen photographs this refuses about four in five such things and about one real plate in forty.
    /// Without the model, or where it cannot run, the app records as it did before it had one.
    /// (`PlateVerifier` alone would mean the class Xcode generates for the model file.)
    /// The plate reader, when the app has the model and it runs. Without it a frame is read three times by the system's
    /// recogniser instead, as it was before there was one.
    private static func makeReader() async -> PlateKit.PlateNumberReader? {
        guard let url = Bundle.main.url(forResource: "PlateReader", withExtension: "mlmodelc"),
              let reader = try? await PlateKit.PlateNumberReader(modelURL: url) else { return nil }
        // Tried once on a blank picture: a model that loads and then cannot run would stop every reading.
        // A blank picture reads as nothing, which is not a failure; only an error is.
        guard let blank = CGContext(data: nil, width: 128, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage() else { return nil }
        do { _ = try await reader.read(blank) } catch { return nil }
        return reader
    }

    private static func makeVerifier() async -> PlateKit.PlateVerifier? {
        guard let url = Bundle.main.url(forResource: "PlateVerifier", withExtension: "mlmodelc") else { return nil }
        guard let verifier = try? await PlateKit.PlateVerifier(modelURL: url, minimumPlateConfidence: 0.7) else { return nil }
        // Tried once on a blank picture: a model that loads and then cannot run would stop every reading.
        guard let blank = CGContext(data: nil, width: 240, height: 160, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage(),
              (try? await verifier.plateConfidence(blank)) != nil else { return nil }
        return verifier
    }

    /// The trained plate detector when the app has one, searching the part of the picture where vehicles are.
    /// Without it, the system rectangle detector with its strict shape rules.
    /// Also returns how to make the search smaller when the phone is hot, when the detector can.
    private static func makeDetector(relaxed: Bool) async -> (AnyRegionDetector, String, PlateConfig, (@Sendable (Int, Int) async -> Void)?) {
        if let url = Bundle.main.url(forResource: "PlateDetector", withExtension: "mlmodelc"),
           let model = try? await ModelRegionDetector(modelURL: url, minimumConfidence: 0.35) {
            // Vehicles are in the lower three quarters of the picture; the sky is not searched.
            // The whole search (a glance at everything, and a scan of a few tiles) runs on every other frame. On the
            // frames in between, the plates already known are still followed, which is one or two small looks.
            // Until v0.7.3 those frames repeated the last answer, and a plate read on them was read inside the box
            // it had a frame ago. Replayed as the phone runs with plates all around (ten frames a second), that
            // recorded 32 of 134 readable plates; following in between, 56. A budget of five looks a frame instead
            // of eight pays for the following: the detector runs as often as it did.
            // On the phone, in a street full of plates, following every one of them in between came to seven runs a
            // frame where the replays had said four. The four largest are the ones being read; following only those
            // in between records as many (65 of 134 for 64). Following only two loses eight.
            let tiled = model.attentive(CGRect(x: 0, y: 0.2, width: 1, height: 0.78), runEvery: 2, runBudget: 5, followsBetween: true, maximumFollowedBetween: 4)
            // The model draws level boxes. Finding each plate's own corners inside its box lets a tilted plate be
            // flattened before it is read, and outlined as it really lies.
            let effort: @Sendable (Int, Int) async -> Void = { budget, followed in await tiled.setEffort(runBudget: budget, maximumFollowedBetween: followed) }
            return (AnyRegionDetector(RectifyingRegionDetector(base: tiled)), ModelRegionDetector.identifier + "+corners", relaxed ? .forModelRelaxed : .forModel, effort)
        }
        return (AnyRegionDetector(RectangleRegionDetector(config: .initial)), RectangleRegionDetector.identifier, .initial, nil)
    }
}

/// Lets the capture session be held by observable state.
struct AVCaptureSessionBox: Equatable {
    let session: AVCaptureSession
    init(_ session: AVCaptureSession) { self.session = session }
    static func == (a: Self, b: Self) -> Bool { a.session === b.session }
}

import AVFoundation
