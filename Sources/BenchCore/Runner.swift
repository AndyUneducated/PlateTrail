import CoreImage
import Foundation
import PlateKit
import RecognitionPipeline

public struct RunResult: Codable, Sendable {
    public var video: String
    public var detector: String
    public var stride: Int
    public var reads: [FrameRead]
    public var framesProcessed: Int
    /// Mean plate-shaped regions found per frame, before reading.
    public var regionsPerFrame: Double
    public var msPerFrame: Double
    public var frameWidth: Int
    public var frameHeight: Int
}

public enum Runner {
    /// Builds the detector named on the command line: "rect", "text" or "model".
    public static func detector(named name: String, config: PlateConfig, tile: CGSize?, model: URL?, confidence: Float, rectify: Bool = false) async throws -> (any RegionDetector, String) {
        if rectify {
            let (base, label) = try await detector(named: name, config: config, tile: tile, model: model, confidence: confidence)
            return (RectifyingRegionDetector(base: AnyRegionDetector(base)), label + "+corners")
        }
        switch name {
        case "text":
            return (TextFirstRegionDetector(config: config, tileSize: tile ?? CGSize(width: 1280, height: 720)), TextFirstRegionDetector.identifier)
        case "attentive":
            guard let model else { throw BenchError("--detector attentive needs --model <path>") }
            let base = try await ModelRegionDetector(modelURL: model, minimumConfidence: confidence)
            // PLATE_RUN_EVERY=2 tries running the detector on every other frame.
            let every = Int(ProcessInfo.processInfo.environment["PLATE_RUN_EVERY"] ?? "1") ?? 1
            // PLATE_RUN_BUDGET, PLATE_SCAN_TILES: how many detector runs a frame aims for, and how many of them scan.
            let budget = Int(ProcessInfo.processInfo.environment["PLATE_RUN_BUDGET"] ?? "")
            let scan = Int(ProcessInfo.processInfo.environment["PLATE_SCAN_TILES"] ?? "") ?? 2
            // PLATE_APP_VIEW=1: only the part of the picture the app searches.
            let view = ProcessInfo.processInfo.environment["PLATE_APP_VIEW"] != nil ? CGRect(x: 0, y: 0.2, width: 1, height: 0.78) : CGRect(x: 0, y: 0, width: 1, height: 1)
            // PLATE_FOLLOW_BETWEEN=1: on the frames the detector would skip, it still follows the plates it knows.
            let follow = ProcessInfo.processInfo.environment["PLATE_FOLLOW_BETWEEN"] != nil
            return (base.attentive(view, scanTilesPerFrame: scan, runEvery: every, runBudget: budget, followsBetween: follow, maximumFollowedBetween: Int(ProcessInfo.processInfo.environment["PLATE_FOLLOW_BETWEEN_MAX"] ?? "")), ModelRegionDetector.identifier + "-attentive")
        case "model":
            guard let model else { throw BenchError("--detector model needs --model <path>") }
            let base = try await ModelRegionDetector(modelURL: model, minimumConfidence: confidence)
            // One tile size given: a single full-size pass. None given: the two-scale search the app uses.
            if let tile { return (TiledRegionDetector(base: base, tileSize: tile), ModelRegionDetector.identifier) }
            return (base.searching(), ModelRegionDetector.identifier)
        default:
            let base = RectangleRegionDetector(config: config)
            return (tile.map { TiledRegionDetector(base: base, tileSize: $0) } ?? base, RectangleRegionDetector.identifier)
        }
    }

    /// Runs detection then reading on every `stride`-th frame. No tracking, no voting.
    public static func run(video: URL, stride: Int, config: PlateConfig, detector: any RegionDetector, detectorName: String) async throws -> RunResult {
        let recognizer = PlateTextRecognizer(config: config)
        var reads: [FrameRead] = []
        var frames = 0, regions = 0
        var size = CGSize.zero
        let clock = ContinuousClock()
        var elapsed = Duration.zero

        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            let started = clock.now
            let found = try await detector.detect(in: frame)
            for region in found {
                if let read = try await recognizer.recognize(region, in: frame) {
                    reads.append(FrameRead(time: frame.time, text: read.text, confidence: read.confidence))
                }
            }
            elapsed += clock.now - started
            frames += 1
            regions += found.count
            size = frame.size
        }
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        return RunResult(
            video: video.lastPathComponent,
            detector: detectorName,
            stride: stride,
            reads: reads,
            framesProcessed: frames,
            regionsPerFrame: frames == 0 ? 0 : Double(regions) / Double(frames),
            msPerFrame: frames == 0 ? 0 : seconds * 1000 / Double(frames),
            frameWidth: Int(size.width),
            frameHeight: Int(size.height)
        )
    }
}

/// A plate the full pipeline confirmed, and when.
public struct Confirmation: Codable, Sendable, Equatable {
    public var time: Double
    public var text: String
    public var confidence: Double
    public var readings: Int
    /// The plate's width in pixels of the frame that settled it.
    public var widthPixels: Double?
    /// File name of the saved picture of the plate with some surroundings, when pictures were asked for.
    public var picture: String?
    /// "live" for a number the frames settled; "picture" for one read afterwards from the kept pictures.
    public var source: String?
    /// Seconds from the plate's first frame to its number.
    public var secondsToNumber: Double?
    /// Seconds from the plate's first frame to its flying into the list (as a picture, or with its number).
    public var secondsToList: Double?
    /// Which picture the record would show: "frame" (the view the number was read from), "listed" (the picture that flew
    /// in first), "listed, replaced" (that picture gave way to the frame's view), "kept" (the widest kept picture).
    public var pictureFrom: String?
    /// What the system's recogniser reads on the picture the record would show, to check by a second reader that the
    /// picture is of the plate with this number.
    public var pictureReading: String?
}

/// A track that went away without a number, summed up at its widest.
public struct UnsettledTrack: Codable, Sendable, Equatable {
    public var firstTime: Double
    public var lastTime: Double
    public var frames: Int
    public var widthPixels: Double
    public var picture: String?
}

public struct PipelineRunResult: Codable, Sendable {
    public var video: String
    public var detector: String
    public var confirmations: [Confirmation]
    public var framesProcessed: Int
    public var msPerFrame: Double
    /// Tracks that were seen but never settled.
    public var unsettledTracks: Int
    /// Each unsettled track at its widest, for seeing how large the plates that got away were.
    public var unsettled: [UnsettledTrack]?
    /// Numbers left out because they were one end of a plate recorded whole a moment earlier or later.
    public var piecesFolded: Int?
    /// With pictures on: plates that flew into the list as a picture and never got a number.
    public var picturesLeft: Int?
    /// Each of those, for seeing what they are.
    public var leftPictures: [LeftPicture]?
    /// With pictures on: regions that flew into the list as a picture before their number was known.
    public var picturesFlown: Int?
    /// Followed regions found to have slid onto another plate: before settling (their pictures split off), and after.
    public var tracksSplit: Int?
    public var tracksSlid: Int?
    /// Plates in the list as a picture whose number, read later, was of another plate: kept as entries of their own.
    public var picturesKeptApart: Int?
    /// Pictures not read that joined a plate already recorded with the number they read as surely, and pictures not read
    /// folded into another one of the same plate (`PictureMerging`).
    public var picturesJoined: Int?
    public var picturesMerged: Int?
}

/// A region that went into the list as a picture and was never read.
public struct LeftPicture: Codable, Sendable, Equatable {
    public var firstTime: Double
    public var knownAt: Double?
    public var lastTime: Double
    public var frames: Int
    public var widthPixels: Double
    public var plateConfidence: Double
    public var pictures: Int
    public var picture: String?
    /// The number its pictures read as surely (`PictureMerging`), if they do.
    public var reading: String?
}

extension Runner {
    /// Runs the whole pipeline (detect, track, read, vote) the way the app does, and lists what it would record.
    public static func runPipeline(video: URL, stride: Int, config: PlateConfig, detector: any RegionDetector, detectorName: String, verifier: PlateVerifier? = nil,
                                   pictures: URL? = nil, minimumPictureWidth: Double = 70, trace: URL? = nil,
                                   snapshots: PictureRules? = nil, stillAgreeing: Int = 1) async throws -> PipelineRunResult {
        // As the app does when pictures are on: a plate known to be a plate flies into the list at once, and one that
        // leaves without a number is read from its kept pictures.
        var kept: [TrackID: PlateSnapshots] = [:]
        var picturesLeft = 0
        var leftPictures: [LeftPicture] = []
        var picturesFlown = 0
        // PLATE_PICTURE_CHECK=0: as before 2026-12-20 evening, a plate's pictures and its number are not compared.
        let check = ProcessInfo.processInfo.environment["PLATE_PICTURE_CHECK"] != "0"
        // PLATE_V3=0: as before 2026-12-20, late evening: no backing by a picture one character apart, joining a recorded
        // plate at 0.9, and a picture flies in on text without a digit too.
        let v3 = ProcessInfo.processInfo.environment["PLATE_V3"] != "0"
        var snapshots = snapshots
        snapshots?.textNeedsDigit = v3
        var tracksSplit = 0, tracksSlid = 0, keptApart = 0, joined = 0, merged = 0
        var leftByKey: [String: [CGImage]] = [:]
        var settledLooks: [TrackID: Double] = [:]
        let secondReader = PlateTextRecognizer(config: .forModelRelaxed)
        let textReader = ExternalReader.plateReader.withLock { $0 }
        var stillReader: OtherPlateReader?
        if let reader = ExternalReader.plateReader.withLock({ $0 }) {
            stillReader = { crop in try await reader.read(crop) }
        }
        var still: StillPlateReader?
        if snapshots != nil {
            still = StillPlateReader(config: config, minimumAgreeing: stillAgreeing, plateReader: stillReader,
                                     minimumEndorsed: ProcessInfo.processInfo.environment["PLATE_STILL_ENDORSED"].flatMap(Int.init) ?? (stillAgreeing > 1 ? 1 : 0), doubtfulEndorsed: config.doubtfulEndorsedReadings ?? 1)
            still?.nearAgreement = v3
        }
        let looks = LookSink()
        if trace != nil { PlateTrace.set { looks.add($0) } }
        defer { PlateTrace.set(nil) }
        var traced: [TraceRow] = []
        let pipeline = Pipeline<AnyRegionDetector, PlateTextRecognizer, PlateVoter, String>(
            detector: AnyRegionDetector(detector), recognizer: try ExternalReader.applied(to: PlateTextRecognizer(config: config, verifiedBy: verifier)), tracker: config.tracker,
            makeVotes: { PlateVoter(minimumReadings: config.agreeingReadings ?? PlateVoter.minimumReadings, minimumEndorsed: config.minimumEndorsedReadings ?? 0, unendorsedReadings: config.unendorsedReadings, doubtfulEndorsed: config.doubtfulEndorsedReadings) }, key: \.text)
        await pipeline.setMinimumCleanShare(config.minimumCleanShare ?? 0)
        if let reads = config.maximumReadsPerFrame { await pipeline.setMaximumReadsPerFrame(reads) }
        await pipeline.setWaitsAfterNearMisses(config.waitsAfterNearMisses ?? true)
        if let wait = config.maximumWait { await pipeline.setMaximumWait(wait) }
        var detectTotal = 0.0, readTotal = 0.0, regionTotal = 0, readCount = 0
        var confirmations: [Confirmation] = []
        var frames = 0, settledTracks = Set<TrackID>()
        struct Open { var first: Double, last: Double, frames: Int, width: Double, image: CGImage? }
        var open: [TrackID: Open] = [:]
        var unsettled: [UnsettledTrack] = []
        var partials = PartialPlates(), partsDropped = 0
        if let pictures { try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true) }
        let stem = video.deletingPathExtension().lastPathComponent
        let pictureContext = CIContext(options: [.cacheIntermediates: false])
        /// The plate with room around it, so that a person can see what it is attached to.
        func picture(_ quad: Quad, _ frame: Frame) -> CGImage? {
            let box = quad.boundingBox, size = frame.size
            let wide = box.insetBy(dx: -box.width * 1.2, dy: -box.height * 2.2).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            let rect = CGRect(x: wide.minX * size.width, y: (1 - wide.maxY) * size.height, width: wide.width * size.width, height: wide.height * size.height)
            return pictureContext.createCGImage(CIImage(cvPixelBuffer: frame.pixelBuffer), from: rect)
        }
        func note(_ id: TrackID, _ quad: Quad, _ frame: Frame) {
            let width = Double(quad.boundingBox.width * frame.size.width)
            var track = open[id] ?? Open(first: frame.time, last: frame.time, frames: 0, width: 0, image: nil)
            track.last = frame.time; track.frames += 1
            if width > track.width * 1.08 {
                track.width = width
                if pictures != nil, width >= minimumPictureWidth { track.image = picture(quad, frame) }
            }
            open[id] = track
        }
        /// What the second reader makes of the picture a record would show.
        func secondReading(_ image: CGImage?) async -> String? {
            guard let image else { return nil }
            return ((try? await secondReader.read(image)) ?? nil)?.text
        }
        /// A plate that flew in as a picture and is followed no longer: read from its kept pictures, or joined to the plate
        /// or the picture of the same plate already in the list, or left as a picture. As the app does.
        func finishShots(_ shots: PlateSnapshots, at time: Double) async {
            guard shots.isKnownPlate, let still else { return }
            /// As the app does: the listed picture, or one that reads as the number when the listed one cannot be shown to.
            func shown(_ text: String) -> CGImage? {
                let listed = shots.listed?.image ?? shots.pictures.last?.image
                guard check, shots.listedAgreement(with: text) != .agrees else { return listed }
                return shots.picture(showing: text) ?? listed
            }
            func add(_ result: StillPlateReader.Result) async {
                var name: String?
                if let pictures, let best = shots.pictures.last {
                    name = String(format: "%@-still-%06.1f-%@.jpg", stem, time, result.text)
                    StillExperiment.write(best.image, to: pictures.appendingPathComponent(name!))
                }
                confirmations.append(Confirmation(time: time, text: result.text, confidence: result.confidence, readings: result.agreeing,
                                                  widthPixels: shots.pictures.last?.width, picture: name, source: "picture",
                                                  secondsToNumber: time - shots.firstSeen, secondsToList: (shots.knownAt ?? time) - shots.firstSeen,
                                                  pictureFrom: "kept", pictureReading: await secondReading(shown(result.text))))
            }
            if let result = try? await still.read(shots.images) {
                // A number already in the list: the picture folds into it (the store's `resolvePicture`).
                if confirmations.contains(where: { $0.text == result.text }) { joined += 1 } else { await add(result) }
                return
            }
            let key = check ? PictureMerging.key(shots.pictures.compactMap(\.reading)) : nil
            let recordedKey = check ? (v3 ? PictureMerging.recordedKey(shots.pictures.compactMap(\.reading)) : key) : nil
            if let recordedKey, confirmations.contains(where: { $0.text == recordedKey }) { joined += 1; return }
            if let key {
                if let earlier = leftByKey[key] {
                    let pooled = Array((earlier + shots.images).suffix(8))
                    if let result = try? await still.read(pooled) {
                        leftByKey[key] = nil
                        picturesLeft -= 1
                        leftPictures.removeAll { $0.reading == key }
                        if confirmations.contains(where: { $0.text == result.text }) { joined += 2 } else { await add(result) }
                    } else {
                        leftByKey[key] = pooled
                        merged += 1
                    }
                    return
                }
                leftByKey[key] = shots.images
            }
            picturesLeft += 1
            var name: String?
            if let pictures, let best = shots.pictures.last {
                name = String(format: "%@-left-%06.1f-%03d-%02d.jpg", stem, shots.firstSeen, Int(best.width), Int((shots.plateConfidence ?? 0) * 100))
                StillExperiment.write(best.image, to: pictures.appendingPathComponent(name!))
            }
            leftPictures.append(LeftPicture(firstTime: shots.firstSeen, knownAt: shots.knownAt, lastTime: time, frames: shots.frames,
                                            widthPixels: shots.pictures.last?.width ?? 0, plateConfidence: Double(shots.plateConfidence ?? 0),
                                            pictures: shots.pictures.count, picture: name, reading: key))
        }
        let clock = ContinuousClock()
        var elapsed = Duration.zero
        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            let started = clock.now
            let events = try await pipeline.process(frame)
            let stats = await pipeline.lastStats
            detectTotal += stats.detectMilliseconds; readTotal += stats.readMilliseconds; regionTotal += stats.regions; readCount += stats.reads
            elapsed += clock.now - started
            if trace != nil {
                let seen = looks.take()
                for event in events {
                    let (id, quad, state): (TrackID, Quad, String)
                    switch event {
                    case let .locking(i, q, _): (id, quad, state) = (i, q, "locking")
                    case let .confirmed(i, q, plate): (id, quad, state) = (i, q, "confirmed " + plate.text)
                    case let .recorded(i, q, plate): (id, quad, state) = (i, q, "recorded " + plate.text)
                    case .lost: continue
                    }
                    let look = seen.first { $0.quad == quad }
                    let box = quad.boundingBox
                    traced.append(TraceRow(time: frame.time, track: id.rawValue, x: Double(box.midX), y: Double(box.midY), width: Double(box.width * frame.size.width), state: state,
                                           step: look?.step, reader: look?.reader, readerConfidence: look?.readerConfidence, system: look?.system, systemAccepted: look?.systemAccepted,
                                           slotCharacters: look?.slotCharacters, slotProbabilities: look?.slotProbabilities))
                }
            }
            if let rules = snapshots {
                for event in events {
                    guard case let .locking(id, quad, _) = event else { continue }
                    var shots = kept[id] ?? PlateSnapshots(firstSeen: frame.time)
                    let wasKnown = shots.isKnownPlate
                    _ = shots.see(quad, in: frame, rules: rules, config: config)
                    // As the app does: every kept picture is read, and between them the plate is read again now and then;
                    // a sure reading of another plate splits the region's pictures (`PictureIdentity`).
                    if let reader = textReader {
                        var fresh: PlateSnapshots?
                        if let picture = shots.pictureForTextCheck(rules) {
                            if shots.noteText((try? await reader.read(picture)) ?? nil, at: frame.time, rules: rules, config: config), check {
                                fresh = shots.splitOffNewest(at: frame.time, rules: rules)
                            }
                        } else if check, shots.lookDue(at: frame.time), let crop = PerspectiveCropper.crop(quad, from: frame.pixelBuffer, outputHeight: 160) {
                            let reading = (try? await reader.read(crop)) ?? nil
                            if shots.noteLook(reading, at: frame.time, config: config) {
                                let identity = reading.flatMap { USPlateValidator.normalize($0.text, config: config) } ?? ""
                                fresh = PlateSnapshots.starting(at: frame.time, identity: identity)
                            }
                        }
                        if let fresh {
                            tracksSplit += 1
                            await pipeline.restart(id)
                            await finishShots(shots, at: frame.time)
                            shots = fresh
                        }
                    }
                    if shots.shouldAsk(rules), let verifier, let look = PlateVerifier.cutOut(quad, from: frame.pixelBuffer),
                       let confidence = try? await verifier.plateConfidence(look) {
                        shots.noteVerifier(confidence, at: frame.time, rules: rules, textNeeded: textReader != nil)
                    }
                    if !wasKnown, shots.isKnownPlate { picturesFlown += 1 }
                    kept[id] = shots
                }
            }
            for event in events {
                switch event {
                case let .confirmed(id, quad, plate):
                    settledTracks.insert(id)
                    var shots = kept.removeValue(forKey: id)
                    let firstSeen = shots?.firstSeen ?? open[id]?.first ?? frame.time
                    // As the app does: a picture in the list that is surely of another plate stays an entry of its own; one
                    // that cannot be shown to be this plate gives way to the view the number was read from.
                    var pictureFrom = "frame"
                    var shown: CGImage?
                    if let flown = shots, flown.isKnownPlate {
                        if check, flown.agreement(with: plate.text) == .differs {
                            keptApart += 1
                            await finishShots(flown, at: frame.time)
                            shots = nil
                        } else if !check || flown.listedAgreement(with: plate.text) == .agrees {
                            pictureFrom = "listed"
                            shown = flown.listed?.image
                        } else {
                            pictureFrom = "listed, replaced"
                        }
                    }
                    if shown == nil { shown = PerspectiveCropper.crop(quad, from: frame.pixelBuffer, outputHeight: 160) }
                    // As the app does: one end of a number recorded a moment ago is that plate again, and pieces give way to the whole.
                    switch partials.judge(plate.text, at: frame.time) {
                    case .whole: break
                    case .partOf: partsDropped += 1; continue
                    case let .completes(pieces): partsDropped += pieces.count; confirmations.removeAll { pieces.contains($0.text) }
                    }
                    var name: String?
                    if let pictures, let image = picture(quad, frame) {
                        name = String(format: "%@-read-%06.1f-%@.jpg", stem, frame.time, plate.text)
                        StillExperiment.write(image, to: pictures.appendingPathComponent(name!))
                        if pictureFrom == "listed", let shown {
                            StillExperiment.write(shown, to: pictures.appendingPathComponent(String(format: "%@-listed-%06.1f-%@.jpg", stem, frame.time, plate.text)))
                        }
                    }
                    confirmations.append(Confirmation(time: frame.time, text: plate.text, confidence: plate.confidence, readings: plate.readings,
                                                      widthPixels: Double(quad.boundingBox.width * frame.size.width), picture: name, source: "live",
                                                      secondsToNumber: frame.time - firstSeen,
                                                      secondsToList: (shots?.knownAt).map { min($0, frame.time) - firstSeen } ?? frame.time - firstSeen,
                                                      pictureFrom: pictureFrom, pictureReading: await secondReading(shown)))
                    if check, leftByKey.removeValue(forKey: plate.text) != nil {
                        // A picture of this plate that was not read joins it now its number is known.
                        joined += 1
                        picturesLeft -= 1
                        leftPictures.removeAll { $0.reading == plate.text }
                    }
                case let .recorded(id, quad, plate):
                    settledTracks.insert(id)
                    if let flown = kept.removeValue(forKey: id), flown.isKnownPlate, check, flown.agreement(with: plate.text) == .differs {
                        keptApart += 1
                        await finishShots(flown, at: frame.time)
                    }
                    // As the app does: a settled plate is read again now and then, and starts over if it has slid onto another.
                    if check, let reader = textReader, frame.time - (settledLooks[id] ?? -10) >= PictureIdentity.lookInterval {
                        settledLooks[id] = frame.time
                        if let crop = PerspectiveCropper.crop(quad, from: frame.pixelBuffer, outputHeight: 160),
                           PictureIdentity.slid((try? await reader.read(crop)) ?? nil, from: plate.text, config: config) {
                            tracksSlid += 1
                            await pipeline.restart(id)
                            settledTracks.remove(id)
                            settledLooks[id] = nil
                        }
                    }
                case let .locking(id, quad, _): note(id, quad, frame)
                case let .lost(id):
                    settledLooks[id] = nil
                    if !settledTracks.contains(id), let shots = kept.removeValue(forKey: id) { await finishShots(shots, at: frame.time) }
                    kept[id] = nil
                    if !settledTracks.contains(id), let track = open[id] {
                        var name: String?
                        if let pictures, let image = track.image {
                            name = String(format: "%@-lost-%06.1f-%03d.jpg", stem, track.first, Int(track.width))
                            StillExperiment.write(image, to: pictures.appendingPathComponent(name!))
                        }
                        unsettled.append(UnsettledTrack(firstTime: track.first, lastTime: track.last, frames: track.frames, widthPixels: track.width, picture: name))
                    }
                    open[id] = nil
                }
            }
            frames += 1
        }
        for (id, track) in open where !settledTracks.contains(id) {
            unsettled.append(UnsettledTrack(firstTime: track.first, lastTime: track.last, frames: track.frames, widthPixels: track.width, picture: nil))
        }
        if let trace { try JSONEncoder().encode(traced).write(to: trace) }
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        // PLATE_TIMINGS=1: where the time went, for comparing settings.
        if ProcessInfo.processInfo.environment["PLATE_TIMINGS"] != nil, frames > 0 {
            FileHandle.standardError.write(Data(String(format: "per frame: find %.1f ms, read %.1f ms, %.1f regions, %.1f reads\n",
                                                       detectTotal / Double(frames), readTotal / Double(frames), Double(regionTotal) / Double(frames), Double(readCount) / Double(frames)).utf8))
        }
        return PipelineRunResult(video: video.lastPathComponent, detector: detectorName, confirmations: confirmations, framesProcessed: frames,
                                 msPerFrame: frames == 0 ? 0 : seconds * 1000 / Double(frames), unsettledTracks: unsettled.count,
                                 unsettled: unsettled.sorted { $0.firstTime < $1.firstTime }, piecesFolded: partsDropped, picturesLeft: snapshots == nil ? nil : picturesLeft,
                                 leftPictures: snapshots == nil ? nil : leftPictures, picturesFlown: snapshots == nil ? nil : picturesFlown,
                                 tracksSplit: snapshots == nil ? nil : tracksSplit, tracksSlid: snapshots == nil ? nil : tracksSlid,
                                 picturesKeptApart: snapshots == nil ? nil : keptApart,
                                 picturesJoined: snapshots == nil ? nil : joined, picturesMerged: snapshots == nil ? nil : merged)
    }
}

/// One followed thing in one frame of a traced run: where it was, how it stood, and what the readers made of it if it was looked at.
public struct TraceRow: Codable, Sendable {
    public var time: Double
    public var track: Int
    public var x: Double, y: Double, width: Double
    public var state: String
    public var step: String?
    public var reader: String?
    public var readerConfidence: Float?
    public var system: [String]?
    public var systemAccepted: [String]?
    public var slotCharacters: [String]?
    public var slotProbabilities: [[Float]]?
}

final class LookSink: @unchecked Sendable {
    private let lock = NSLock()
    private var looks: [PlateTrace.Look] = []
    func add(_ look: PlateTrace.Look) { lock.withLock { looks.append(look) } }
    func take() -> [PlateTrace.Look] { lock.withLock { defer { looks = [] }; return looks } }
}

public struct BenchError: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}
