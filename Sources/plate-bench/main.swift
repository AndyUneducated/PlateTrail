import AppCore
import BenchCore
import CoreVideo
import Foundation
import PlateKit
import RecognitionPipeline
import TestSupport

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("plate-bench: \(message)\n".utf8))
    exit(1)
}

let usage = """
usage:
  plate-bench run <video> [--truth <json>] [--stride N] [--out <json>] [--config <json>] [--detector rect|text|model] [--model <mlmodel>] [--confidence C] [--tile WxH] [--list] [--pipeline]
  plate-bench summarize <directory-of-run-outputs>
  plate-bench approach <photo-dir> --truth <json> [--detector ...] [--model ...] [--readings N] [--tilt DEG] [--yaw 0..1] [--from W] [--confidence C] [--verifier <mlmodel>] [--rectify] [--out <json>]   each photo as a car coming closer, whole pipeline
  plate-bench harvest <video> --model <mlmodel> --dump <dir> [--verifier <mlmodel>] [--stride N] [--lettering-every N] [--tracks] [--out <json>]   cut-outs of everything in a video that reads as a plate number\n  plate-bench look <cut-out dir>... --verifier <mlmodel> [--out <json>]   how much the verifier takes each cut-out for a plate\n  plate-bench why-video <video> --model <mlmodel> [--verifier <mlmodel>] [--config <json>] [--stride N] --out <json>   the step at which each marked region is given up, frame by frame\n  plate-bench false-finds <photo-dir> (--boxes <csv> | --no-plates) --model <mlmodel> [--verifier <mlmodel>] [--lettering] [--limit N] [--dump <dir>] [--out <json>]   what is marked as a plate and is not labelled as one\n  plate-bench ccpd <photo-dir> --model <mlmodel> [--limit N] [--out <json>]   how the pipeline copes with Chinese plates
  plate-bench export-sounds <dir>                                          every sound as a WAV file, to listen to
  plate-bench demo-video --out <mov> [--seconds S] [--showcase]                      a made-up road scene for demos and UI tests
  plate-bench wall-video --out <mov> --truth <json> [--seconds S] [--shot S] [--seed N]   a wall of made-up plates, with cuts
  plate-bench aid <video> --out <dir> [--every S] [--from S] [--to S]     whole-frame text hits, for annotating
  plate-bench frames <video> --out <dir> [--every S] [--from S] [--to S] [--width W]
  plate-bench crop <video> --at S --rect x,y,w,h --out <jpg>
  plate-bench stills-aid <photo-dir> --out <dir>                          plate-shaped text in photos, for annotating
  plate-bench stills <photo-dir> --truth <json> [--out <json>] [--dump <dir>] [--config <json>] [--tile WxH] [--detector rect|text|model] [--model <mlmodel>] [--confidence C]
"""

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else { fail(usage) }
arguments.removeFirst()

// --reader <mlmodel>: the plate reader, used as the settings say (`secondReader`). Without it the settings' role is ignored.
var readerPath: String?
if let index = arguments.firstIndex(of: "--reader"), index + 1 < arguments.count {
    let path = arguments[index + 1]
    readerPath = path
    arguments.removeSubrange(index...(index + 1))
    do {
        let reader = try await PlateNumberReader(modelURL: URL(fileURLWithPath: path))
        ExternalReader.plateReader.withLock { $0 = reader }
    } catch { fail(String(describing: error)) }
}

@MainActor func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name) else { return nil }
    guard index + 1 < arguments.count else { fail("\(name) needs a value") }
    let value = arguments[index + 1]
    arguments.removeSubrange(index...(index + 1))
    return value
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

switch command {
case "run":
    let truthPath = option("--truth"), outPath = option("--out"), configPath = option("--config")
    let detectorName = option("--detector") ?? "rect", modelPath = option("--model")
    let confidence = Float(option("--confidence") ?? "0.3") ?? 0.3
    let tile = option("--tile").map { $0.split(separator: "x").compactMap { Double($0) } }.flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil }
    let list = arguments.firstIndex(of: "--list").map { arguments.remove(at: $0) } != nil
    let fullPipeline = arguments.firstIndex(of: "--pipeline").map { arguments.remove(at: $0) } != nil
    let rectifyRun = arguments.firstIndex(of: "--rectify").map { arguments.remove(at: $0) } != nil
    let stride = option("--stride").map { Int($0) ?? { fail("--stride must be a whole number") }() } ?? 1
    let picturesPath = option("--pictures"), tracePath = option("--trace")
    // --snapshots [N]: as the app does with pictures on; N pictures must agree (1 for "As many as possible", 2 for Steady).
    let snapshotAgreeing = option("--snapshots").flatMap { Int($0) }
    // PLATE_SNAPSHOT_FRAMES, PLATE_SNAPSHOT_CONFIDENCE, PLATE_SNAPSHOT_WIDTH: the fly-in rules, for trying others.
    var rules = PictureRules.standard
    if let frames = ProcessInfo.processInfo.environment["PLATE_SNAPSHOT_FRAMES"].flatMap(Int.init) { rules.minimumFrames = frames }
    if let confidence = ProcessInfo.processInfo.environment["PLATE_SNAPSHOT_CONFIDENCE"].flatMap(Float.init) { rules.minimumPlateConfidence = confidence }
    if let width = ProcessInfo.processInfo.environment["PLATE_SNAPSHOT_WIDTH"].flatMap(Double.init) { rules.minimumWidth = width }
    if let length = ProcessInfo.processInfo.environment["PLATE_SNAPSHOT_TEXT_LENGTH"].flatMap(Int.init) { rules.minimumTextLength = length }
    if let sure = ProcessInfo.processInfo.environment["PLATE_SNAPSHOT_TEXT_CONFIDENCE"].flatMap(Float.init) { rules.minimumTextConfidence = sure }
    let runVerifierPath = option("--verifier"), runVerifierConfidence = Float(option("--verifier-confidence") ?? "0.7") ?? 0.7
    // --app steady|confirmedOnly|most: exactly as the app runs that mode, whatever the variables above say; needs --model,
    // --verifier and --reader. --profile <json>: the same from an edited copy of what `plate-bench profile <mode>` prints.
    let appMode = option("--app"), profilePath = option("--profile")
    guard let videoPath = arguments.first else { fail(usage) }
    if appMode != nil || profilePath != nil {
        do {
            let profile: SessionProfile
            if let profilePath {
                profile = try JSONDecoder().decode(SessionProfile.self, from: Data(contentsOf: URL(fileURLWithPath: profilePath)))
            } else if let named = SessionProfile.named(appMode!) { profile = named } else { fail("--app takes steady, confirmedOnly or most") }
            guard let modelPath, let runVerifierPath, ExternalReader.plateReader.withLock({ $0 }) != nil else { fail("--app needs --model, --verifier and --reader") }
            let model = try await ModelRegionDetector(modelURL: URL(fileURLWithPath: modelPath), minimumConfidence: profile.detectorConfidence)
            let verifier = try await PlateVerifier(modelURL: URL(fileURLWithPath: runVerifierPath), minimumPlateConfidence: profile.verifierConfidence)
            // --views <folder>: also save what the plate reader is shown, for training it.
            let views = try option("--views").map { try ReaderViews(folder: URL(fileURLWithPath: $0), name: URL(fileURLWithPath: videoPath).deletingPathExtension().lastPathComponent) }
            var result = try await Runner.runPipeline(video: URL(fileURLWithPath: videoPath), stride: stride, config: profile.reading,
                                                      detector: RectifyingRegionDetector(base: AnyRegionDetector(profile.detector(model))),
                                                      detectorName: ModelRegionDetector.identifier + "+corners+verifier+reader", verifier: verifier,
                                                      pictures: picturesPath.map { URL(fileURLWithPath: $0) }, trace: tracePath.map { URL(fileURLWithPath: $0) },
                                                      snapshots: profile.collectsPictures ? .standard : nil, profile: profile, views: views)
            try views?.close()
            result.profile = profile
            result.models = ["detector": modelPath, "verifier": runVerifierPath, "reader": readerPath ?? ""].compactMapValues { ModelFingerprint.of(URL(fileURLWithPath: $0)) }
            result.environment = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("PLATE_") }
            if let outPath { try encoder.encode(result).write(to: URL(fileURLWithPath: outPath)) }
            print("\(result.video): \(result.framesProcessed) frames, \(String(format: "%.1f", result.msPerFrame)) ms/frame, \(result.confirmations.count) confirmed")
            print(StallRecorder.report())
        } catch { fail(String(describing: error)) }
        exit(0)
    }
    do {
        let verifier = try await runVerifierPath.asyncMapValue { try await PlateVerifier(modelURL: URL(fileURLWithPath: $0), minimumPlateConfidence: runVerifierConfidence) }
        // Load the annotation first: a bad one should stop the run before minutes of processing.
        let truth = try truthPath.map { try GroundTruth.load(URL(fileURLWithPath: $0)) }
        let config = try configPath.map { try JSONDecoder().decode(PlateConfig.self, from: Data(contentsOf: URL(fileURLWithPath: $0))) } ?? (detectorName == "model" || detectorName == "attentive" ? .forModel : .initial)
        let (detector, name) = try await Runner.detector(named: detectorName, config: config, tile: tile, model: modelPath.map { URL(fileURLWithPath: $0) }, confidence: confidence, rectify: rectifyRun)
        if fullPipeline {
            let result = try await Runner.runPipeline(video: URL(fileURLWithPath: videoPath), stride: stride, config: config, detector: detector, detectorName: name, verifier: verifier,
                                                          pictures: picturesPath.map { URL(fileURLWithPath: $0) }, trace: tracePath.map { URL(fileURLWithPath: $0) },
                                                          snapshots: snapshotAgreeing == nil ? nil : rules, stillAgreeing: snapshotAgreeing ?? 1)
            if let outPath { try encoder.encode(result).write(to: URL(fileURLWithPath: outPath)) }
            print("\(result.video): \(result.framesProcessed) frames, \(String(format: "%.1f", result.msPerFrame)) ms/frame, "
                + "\(result.confirmations.count) confirmed, \(result.unsettledTracks) tracks never settled")
            if list { for c in result.confirmations { print(String(format: "  %7.1fs  %@  %.0f%%  (%d readings)", c.time, c.text, c.confidence * 100, c.readings)) } }
            print(StallRecorder.report())
            if let truth {
                let known = Set(truth.plates.map(\.text)), clear = Set(truth.plates.filter { $0.readability == .clear }.map(\.text))
                let found = Set(result.confirmations.map(\.text))
                print("  clear plates \(clear.count), confirmed correctly \(found.intersection(clear).count), wrong confirmations \(found.subtracting(known).count)")
            }
            exit(0)
        }
        let result = try await Runner.run(video: URL(fileURLWithPath: videoPath), stride: stride, config: config, detector: detector, detectorName: name)
        if list {
            for (text, group) in Dictionary(grouping: result.reads, by: \.text).sorted(by: { $0.value.count > $1.value.count }) {
                print(String(format: "  %@ x%d  %.1f-%.1f", text, group.count, group.first!.time, group.last!.time))
            }
        }
        let score = truth.map { Scoring.score(reads: result.reads, truth: $0, minFrames: Report.minFrames) }
        let output = BenchOutput(result: result, condition: truth?.condition, score: score)
        if let outPath { try encoder.encode(output).write(to: URL(fileURLWithPath: outPath)) }
        print("\(result.video): \(result.framesProcessed) frames, \(String(format: "%.1f", result.msPerFrame)) ms/frame, "
            + "\(String(format: "%.2f", result.regionsPerFrame)) regions/frame, \(result.reads.count) reads, "
            + "\(Scoring.candidates(in: result.reads, minFrames: Report.minFrames).count) candidates")
        if let score {
            print("  clear \(score.clearTotal), read once \(score.clearReadOnce), stable \(score.clearReadStable), "
                + "wrong candidates \(score.wrongCandidates)/\(score.candidates)")
        }
    } catch {
        fail(String(describing: error))
    }
case "summarize":
    guard let directory = arguments.first else { fail(usage) }
    do {
        let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: directory), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        let outputs = try files.map { try JSONDecoder().decode(BenchOutput.self, from: Data(contentsOf: $0)) }
        guard !outputs.isEmpty else { fail("no run outputs in \(directory)") }
        print(Report.summarize(outputs))
    } catch {
        fail(String(describing: error))
    }
case "aid", "frames", "crop":
    let out = option("--out"), every = Double(option("--every") ?? "0.5") ?? 0.5
    let from = Double(option("--from") ?? "0") ?? 0, to = Double(option("--to") ?? "1e9") ?? 1e9
    let width = Double(option("--width") ?? "1600") ?? 1600
    let at = Double(option("--at") ?? "0") ?? 0, rectText = option("--rect")
    guard let videoPath = arguments.first, let out else { fail(usage) }
    let video = URL(fileURLWithPath: videoPath), outURL = URL(fileURLWithPath: out)
    do {
        if command == "frames" {
            print("\(try await AnnotationAid.frames(video: video, every: every, from: from, to: to, maxWidth: width, to: outURL)) frames")
        } else if command == "crop" {
            let v = (rectText ?? "").split(separator: ",").compactMap { Double($0) }
            guard v.count == 4 else { fail("--rect needs x,y,w,h in 0...1") }
            try await AnnotationAid.crop(video: video, at: at, rect: CGRect(x: v[0], y: v[1], width: v[2], height: v[3]), to: outURL)
        } else {
            let hits = try await AnnotationAid.run(video: video, every: every, from: from, to: to, config: .initial, imagesTo: outURL)
            try encoder.encode(hits).write(to: outURL.appendingPathComponent("hits.json"))
            for (text, group) in Dictionary(grouping: hits, by: \.text).sorted(by: { $0.value[0].time < $1.value[0].time }) {
                let found = group.filter(\.regionFound).count, read = group.filter { $0.regionRead == text }.count
                print(String(format: "%@  %.1f-%.1f  n=%d  h=%.0fpx  rect=%d  read=%d", text.padding(toLength: 9, withPad: " ", startingAt: 0),
                             group.first!.time, group.last!.time, group.count, group.map(\.pixelHeight).max()!, found, read))
            }
        }
    } catch {
        fail(String(describing: error))
    }
case "approach":
    let truthPath = option("--truth"), outPath = option("--out"), configPath = option("--config")
    let detectorName = option("--detector") ?? "rect", modelPath = option("--model")
    let confidence = Float(option("--confidence") ?? "0.3") ?? 0.3
    let readings = Int(option("--readings") ?? "") ?? PlateVoter.minimumReadings
    let tilt = Double(option("--tilt") ?? "0") ?? 0, yaw = Double(option("--yaw") ?? "0") ?? 0
    let charactersPath = option("--characters")
    // --from W: the plate is this many pixels wide in the first frame (60 unless said), to see what the smallest views cost.
    let startWidth = Double(option("--from") ?? "60") ?? 60
    // --verifier <model> [--verifier-confidence C]: a region is read only if this model takes it for a plate.
    let verifierPath = option("--verifier"), verifierConfidence = Float(option("--verifier-confidence") ?? "0.5") ?? 0.5
    let rectify = arguments.firstIndex(of: "--rectify").map { arguments.remove(at: $0) } != nil
    guard let truthPath, let directory = arguments.first else { fail(usage) }
    do {
        let truth = try JSONDecoder().decode([StillExperiment.Truth].self, from: Data(contentsOf: URL(fileURLWithPath: truthPath)))
        let config = try configPath.map { try JSONDecoder().decode(PlateConfig.self, from: Data(contentsOf: URL(fileURLWithPath: $0))) } ?? (detectorName == "model" || detectorName == "attentive" ? .forModel : .initial)
        let model = modelPath.map { URL(fileURLWithPath: $0) }
        // --characters <model>: a reading counts only when the plate character reader reads the same number.
        let characters = try await charactersPath.asyncMapValue { try await CharacterReader(modelURL: URL(fileURLWithPath: $0)) }
        let verifier = try await verifierPath.asyncMapValue { try await PlateVerifier(modelURL: URL(fileURLWithPath: $0), minimumPlateConfidence: verifierConfidence) }
        let outcomes = try await ApproachExperiment.run(directory: URL(fileURLWithPath: directory), truth: truth, config: config, minimumReadings: readings, tiltDegrees: tilt, yaw: yaw, characters: characters, verifier: verifier, from: startWidth) {
            try await Runner.detector(named: detectorName, config: config, tile: nil, model: model, confidence: confidence, rectify: rectify).0
        }
        if let outPath { try encoder.encode(outcomes).write(to: URL(fileURLWithPath: outPath)) }
        // Counts only: which files, never which plates.
        for outcome in outcomes where outcome.wrong || (outcome.confirmed.isEmpty && outcome.nothingToRead != true) {
            print("  \(outcome.file): \(outcome.wrong ? "recorded wrongly" : "missed")")
        }
        print(ApproachExperiment.summarize(outcomes))
    } catch { fail(String(describing: error)) }
case "readings":
    // plate-bench readings <video> --model <detector> [--verifier <model>] [--config <json>] [--stride N] --out <json>
    // Every single-frame reading of every tracked plate, with the plate's width. Holds plate numbers: keep the output private.
    let modelPath = option("--model"), outPath = option("--out"), configPath = option("--config")
    let stride = Int(option("--stride") ?? "2") ?? 2
    let verifierPath = option("--verifier"), verifierConfidence = Float(option("--verifier-confidence") ?? "0.7") ?? 0.7
    guard let outPath, let videoPath = arguments.first else { fail(usage) }
    do {
        var config = try configPath.map { try JSONDecoder().decode(PlateConfig.self, from: Data(contentsOf: URL(fileURLWithPath: $0))) } ?? .forModel
        if configPath == nil { config.minimumReadingWidth = nil }
        let verifier = try await verifierPath.asyncMapValue { try await PlateVerifier(modelURL: URL(fileURLWithPath: $0), minimumPlateConfidence: verifierConfidence) }
        let detector = try await Runner.detector(named: "attentive", config: config, tile: nil, model: modelPath.map { URL(fileURLWithPath: $0) }, confidence: 0.3, rectify: true).0
        let rows = try await ReadingLog.run(video: URL(fileURLWithPath: videoPath), stride: stride, config: config, detector: detector, verifier: verifier)
        try encoder.encode(rows).write(to: URL(fileURLWithPath: outPath))
        print("\(URL(fileURLWithPath: videoPath).lastPathComponent): \(rows.filter { $0.text != nil }.count) readings, \(rows.filter { $0.text == nil }.count) looks that gave nothing")
    } catch { fail(String(describing: error)) }
case "stack":
    // plate-bench stack <video> --model <detector> [--stride N] --out <json>
    // Each tracked plate read from one view, and from three and five views laid over each other. Holds plate numbers.
    let modelPath = option("--model"), outPath = option("--out")
    let stride = Int(option("--stride") ?? "1") ?? 1
    guard let outPath, let videoPath = arguments.first else { fail(usage) }
    do {
        let config = PlateConfig.forModel
        let detector = try await Runner.detector(named: "attentive", config: config, tile: nil, model: modelPath.map { URL(fileURLWithPath: $0) }, confidence: 0.3, rectify: true).0
        let rows = try await StackExperiment.run(video: URL(fileURLWithPath: videoPath), stride: stride, config: config, detector: detector)
        try encoder.encode(rows).write(to: URL(fileURLWithPath: outPath))
        print("\(URL(fileURLWithPath: videoPath).lastPathComponent): \(rows.count) rows, single \(rows.filter { $0.single != nil }.count), three \(rows.filter { $0.three != nil }.count), five \(rows.filter { $0.five != nil }.count)")
    } catch { fail(String(describing: error)) }
case "why":
    // plate-bench why <photo-dir> --truth <json> --model <detector> [--verifier <model>] [--only <file with one photo name per line>] [--out <json>]
    // For each plate, the step at which one sharp view of it is lost. Prints the plates' numbers: keep the output private.
    let truthPath = option("--truth"), modelPath = option("--model"), outPath = option("--out"), configPath = option("--config")
    let verifierPath = option("--verifier"), verifierConfidence = Float(option("--verifier-confidence") ?? "0.7") ?? 0.7
    guard let truthPath, let directory = arguments.first else { fail(usage) }
    do {
        let truth = try JSONDecoder().decode([StillExperiment.Truth].self, from: Data(contentsOf: URL(fileURLWithPath: truthPath)))
        let config = try configPath.map { try JSONDecoder().decode(PlateConfig.self, from: Data(contentsOf: URL(fileURLWithPath: $0))) } ?? .forModel
        let verifier = try await verifierPath.asyncMapValue { try await PlateVerifier(modelURL: URL(fileURLWithPath: $0), minimumPlateConfidence: verifierConfidence) }
        let model = modelPath.map { URL(fileURLWithPath: $0) }
        let findings = try await WhyMissed.run(directory: URL(fileURLWithPath: directory), truth: truth, config: config, verifier: verifier) {
            try await Runner.detector(named: "attentive", config: config, tile: nil, model: model, confidence: 0.3, rectify: true).0
        }
        if let outPath { try encoder.encode(findings).write(to: URL(fileURLWithPath: outPath)) }
        for (step, group) in Dictionary(grouping: findings, by: \.step).sorted(by: { $0.value.count > $1.value.count }) {
            print("\(step): \(group.count)")
            if step != "read correctly" { for f in group { print("    \(f.expected)  read \(f.read ?? "-")  \(f.detail ?? "")") } }
        }
    } catch { fail(String(describing: error)) }
case "harvest":
    // plate-bench harvest <video> --model <detector> --dump <dir> [--verifier <model>] [--stride N] [--lettering-every N] [--out <json>]
    guard let modelPath = option("--model"), let dumpPath = option("--dump") else { fail(usage) }
    let stride = Int(option("--stride") ?? "6") ?? 6, letteringEvery = Int(option("--lettering-every") ?? "2") ?? 2
    let verifierPath = option("--verifier"), outPath = option("--out")
    guard let videoPath = arguments.first else { fail(usage) }
    do {
        let config = PlateConfig.forModel
        let verifier = try await verifierPath.asyncMapValue { try await PlateVerifier(modelURL: URL(fileURLWithPath: $0)) }
        let (detector, _) = try await Runner.detector(named: "attentive", config: config, tile: nil, model: URL(fileURLWithPath: modelPath), confidence: 0.3, rectify: true)
        let dump = URL(fileURLWithPath: dumpPath)
        try FileManager.default.createDirectory(at: dump, withIntermediateDirectories: true)
        // --tracks: every mark followed from frame to frame, one cut-out of each at its widest, for counting readable plates.
        if arguments.firstIndex(of: "--tracks").map({ arguments.remove(at: $0) }) != nil {
            let looksPath = option("--every-look")
            if let looksPath { try FileManager.default.createDirectory(at: URL(fileURLWithPath: looksPath), withIntermediateDirectories: true) }
            let found = try await Harvest.tracks(video: URL(fileURLWithPath: arguments.first ?? videoPath), stride: stride, detector: detector, config: config, verifier: verifier, dump: dump,
                                                 everyLook: looksPath.map { URL(fileURLWithPath: $0) })
            if let outPath { try encoder.encode(found).write(to: URL(fileURLWithPath: outPath)) }
            print("\(found.count) things followed, \(found.filter { !$0.texts.isEmpty }.count) of them read as a plate number at least once")
            exit(0)
        }
        let rows = try await Harvest.run(video: URL(fileURLWithPath: videoPath), stride: stride, letteringEvery: letteringEvery, detector: detector, config: config, verifier: verifier, dump: dump)
        if let outPath { try encoder.encode(rows).write(to: URL(fileURLWithPath: outPath)) }
        print("\(rows.count) cut-outs that read as a plate number, \(rows.filter { $0.kind == "mark" }.count) of them marked by the detector")
    } catch { fail(String(describing: error)) }
case "look":
    // plate-bench look <dir of cut-outs>... --verifier <model> [--out <json>]: how much the verifier takes each cut-out for a plate.
    guard let verifierPath = option("--verifier") else { fail(usage) }
    let outPath = option("--out")
    do {
        let verifier = try await PlateVerifier(modelURL: URL(fileURLWithPath: verifierPath))
        var scores: [String: Float] = [:]
        for directory in arguments {
            for file in try FileManager.default.contentsOfDirectory(atPath: directory).sorted() where file.hasSuffix(".jpg") {
                guard let image = StillExperiment.load(URL(fileURLWithPath: directory + "/" + file)) else { continue }
                scores[directory + "/" + file] = try await verifier.plateConfidence(image)
            }
            let here = scores.filter { $0.key.hasPrefix(directory + "/") }.values
            print("\(directory): \(here.count) cut-outs, taken for a plate at 0.5: \(here.filter { $0 >= 0.5 }.count), at 0.7: \(here.filter { $0 >= 0.7 }.count), at 0.9: \(here.filter { $0 >= 0.9 }.count)")
        }
        if let outPath { try encoder.encode(scores).write(to: URL(fileURLWithPath: outPath)) }
    } catch { fail(String(describing: error)) }
case "why-video":
    // plate-bench why-video <video> --model <detector> [--verifier <model>] [--config <json>] [--stride N] --out <json>
    guard let modelPath = option("--model"), let outPath = option("--out") else { fail(usage) }
    let stride = Int(option("--stride") ?? "1") ?? 1, configPath = option("--config")
    let verifierPath = option("--verifier"), verifierConfidence = Float(option("--verifier-confidence") ?? "0.7") ?? 0.7
    guard let videoPath = arguments.first else { fail(usage) }
    do {
        let config = try configPath.map { try JSONDecoder().decode(PlateConfig.self, from: Data(contentsOf: URL(fileURLWithPath: $0))) } ?? .forModel
        let verifier = try await verifierPath.asyncMapValue { try await PlateVerifier(modelURL: URL(fileURLWithPath: $0), minimumPlateConfidence: verifierConfidence) }
        let (detector, _) = try await Runner.detector(named: "attentive", config: config, tile: nil, model: URL(fileURLWithPath: modelPath), confidence: 0.3, rectify: true)
        let rows = try await WhyVideo.run(video: URL(fileURLWithPath: videoPath), stride: stride, detector: detector, config: config, verifier: verifier)
        try encoder.encode(rows).write(to: URL(fileURLWithPath: outPath))
        for (step, group) in Dictionary(grouping: rows, by: \.step).sorted(by: { $0.value.count > $1.value.count }) { print("\(step): \(group.count)") }
    } catch { fail(String(describing: error)) }
case "raw":
    // plate-bench raw <jpg>... --reader <mlmodel> [--verifier <mlmodel>]: the plate reader's own reading of each picture
    // (text and its least sure character) and the verifier's confidence, tab-separated.
    let rawVerifierPath = option("--verifier")
    do {
        let verifier = try await rawVerifierPath.asyncMapValue { try await PlateVerifier(modelURL: URL(fileURLWithPath: $0)) }
        let reader = ExternalReader.plateReader.withLock { $0 }
        for path in arguments.dropFirst() where path.hasSuffix(".jpg") {
            guard let image = StillExperiment.load(URL(fileURLWithPath: path)) else { continue }
            let read = try await reader?.read(image)
            var plate: Float = -1
            if let verifier { plate = try await verifier.plateConfidence(image) }
            print("\((path as NSString).lastPathComponent)\t\(read?.text ?? "-")\t\(String(format: "%.3f", read?.confidence ?? 0))\t\(String(format: "%.3f", plate))")
        }
    } catch { fail(String(describing: error)) }
case "pictures":
    // plate-bench pictures <jpg>... --config <json> [--agreeing N] [--old]: what the app's picture reading makes of each saved
    // picture on its own, with the plate reader given by --reader unless --old asks for the system's recogniser alone.
    guard let configPath = option("--config") else { fail(usage) }
    let agreeing = Int(option("--agreeing") ?? "1") ?? 1
    let endorsedOption = option("--endorsed")
    let old = arguments.firstIndex(of: "--old").map { arguments.remove(at: $0) } != nil
    let set = arguments.firstIndex(of: "--set").map { arguments.remove(at: $0) } != nil
    do {
        let config = try JSONDecoder().decode(PlateConfig.self, from: Data(contentsOf: URL(fileURLWithPath: configPath)))
        var other: OtherPlateReader?
        if !old, let reader = ExternalReader.plateReader.withLock({ $0 }) {
            other = { crop in try await reader.read(crop) }
        }
        let endorsed = Int(endorsedOption ?? "0") ?? 0
        var still = StillPlateReader(config: config, minimumAgreeing: agreeing, plateReader: other,
                                     minimumEndorsed: endorsed, doubtfulEndorsed: config.doubtfulEndorsedReadings ?? 1)
        still.nearAgreement = ProcessInfo.processInfo.environment["PLATE_V3"] != "0"
        if set {
            // --set: each directory holds the pictures of one plate, read together as the app reads a plate's pictures.
            let directories = arguments.filter { !$0.hasSuffix(".jpg") && FileManager.default.fileExists(atPath: $0 + "/.") }
            for directory in directories {
                let files = (try FileManager.default.contentsOfDirectory(atPath: directory)).filter { $0.hasSuffix(".jpg") }.sorted()
                let images = files.compactMap { StillExperiment.load(URL(fileURLWithPath: directory).appendingPathComponent($0)) }
                let result = try await still.read(images)
                print("\((directory as NSString).lastPathComponent)\t\(images.count)\t\(result?.text ?? "-")")
            }
            break
        }
        for path in arguments.dropFirst() where path.hasSuffix(".jpg") {
            guard let image = StillExperiment.load(URL(fileURLWithPath: path)) else { continue }
            let result = try await still.read([image])
            print("\((path as NSString).lastPathComponent)\t\(result?.text ?? "-")")
        }
    } catch { fail(String(describing: error)) }
case "profile":
    // plate-bench profile steady|confirmedOnly|most: everything the app decides in that mode, as JSON, for editing and passing back with --profile.
    guard let profile = arguments.first.flatMap(SessionProfile.named) else { fail(usage) }
    do { print(String(decoding: try encoder.encode(profile), as: UTF8.self)) } catch { fail(String(describing: error)) }
case "config":
    // plate-bench config [--most | --relaxed]: the settings the app uses with the trained detector, as JSON, for editing and passing back with --config.
    // Steady by default; --most is "As many as possible" with the plate reader, --relaxed the same mode without it.
    let relaxed = arguments.contains("--relaxed"), most = arguments.contains("--most")
    do { print(String(decoding: try encoder.encode(relaxed ? PlateConfig.forModelRelaxed : most ? PlateConfig.forModelLed : PlateConfig.forModel), as: UTF8.self)) } catch { fail(String(describing: error)) }
case "false-finds":
    // plate-bench false-finds <photo-dir> --boxes <open-images csv> --model <detector> [--verifier <model>] [--limit N] [--dump <dir>] [--out <json>]
    // --no-plates stands in for --boxes when the photographs are known to have no plate in them: every mark is then a false one.
    let noPlates = arguments.firstIndex(of: "--no-plates").map { arguments.remove(at: $0) } != nil
    let boxesPath = option("--boxes")
    guard let directory = arguments.first, let modelPath = option("--model"), noPlates != (boxesPath != nil) else { fail(usage) }
    let limit = Int(option("--limit") ?? "600") ?? 600
    do {
        var boxes: [String: [CGRect]] = [:]
        if noPlates {
            for file in try FileManager.default.contentsOfDirectory(atPath: directory) where file.hasSuffix(".jpg") { boxes[String(file.dropLast(4))] = [] }
        }
        for line in try boxesPath.map({ try String(contentsOfFile: $0, encoding: .utf8) })?.split(separator: "\n") ?? [] {
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count >= 8, let x0 = Double(f[4]), let x1 = Double(f[5]), let y0 = Double(f[6]), let y1 = Double(f[7]) else { continue }
            boxes[String(f[0]), default: []].append(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
        }
        let present = boxes.keys.sorted().filter { FileManager.default.fileExists(atPath: directory + "/" + $0 + ".jpg") }.prefix(limit)
        let dump = option("--dump").map { URL(fileURLWithPath: $0) }
        if let dump { try FileManager.default.createDirectory(at: dump, withIntermediateDirectories: true) }
        let model = try await ModelRegionDetector(modelURL: URL(fileURLWithPath: modelPath), minimumConfidence: 0.35)
        let detector = RectifyingRegionDetector(base: AnyRegionDetector(model.searching(shrink: 2)))
        // --verifier <model>: also ask the verifier about every mark, and say how many of each kind it would refuse.
        let verifier = try await option("--verifier").asyncMapValue { try await PlateVerifier(modelURL: URL(fileURLWithPath: $0)) }
        // --lettering: also look for lettering the detector did not mark that reads as a plate number.
        let lettering = arguments.firstIndex(of: "--lettering").map { arguments.remove(at: $0) } != nil
        let chosen = boxes.filter { present.contains($0.key) }
        var result = try await FalseFindExperiment.run(directory: URL(fileURLWithPath: directory), boxes: chosen,
                                                       detector: detector, config: .forModel, verifier: verifier, dump: dump)
        if lettering {
            result.lettering = try await FalseFindExperiment.lettering(directory: URL(fileURLWithPath: directory), boxes: chosen, config: .forModel, verifier: verifier, dump: dump)
        }
        if let outPath = option("--out") { try encoder.encode(result).write(to: URL(fileURLWithPath: outPath)) }
        for threshold: Float in verifier == nil ? [0.5] : [0.3, 0.5, 0.7] { print(FalseFindExperiment.summarize(result, verifierThreshold: threshold)) }
    } catch { fail(String(describing: error)) }
case "ccpd":
    let modelPath = option("--model"), outPath = option("--out")
    let limit = Int(option("--limit") ?? "400") ?? 400
    guard let modelPath, let directory = arguments.first else { fail(usage) }
    do {
        // The whole photograph at two scales, with corners found inside each box: what the app does, minus tracking.
        let model = try await ModelRegionDetector(modelURL: URL(fileURLWithPath: modelPath), minimumConfidence: 0.3)
        let detector = RectifyingRegionDetector(base: AnyRegionDetector(model.searching(shrink: 2)))
        let outcomes = try await CCPDExperiment.run(directory: URL(fileURLWithPath: directory), detector: detector, limit: limit)
        if let outPath { try encoder.encode(outcomes).write(to: URL(fileURLWithPath: outPath)) }
        print(CCPDExperiment.summarize(outcomes))
    } catch { fail(String(describing: error)) }
case "chars":
    // plate-bench chars <photo-dir> --truth <json> --model <character model> [--out <json>] [--confidence C]
    guard let photos = arguments.first, let truthPath = option("--truth"), let modelPath = option("--model") else { fail(usage) }
    let truth = try JSONDecoder().decode([StillExperiment.Truth].self, from: Data(contentsOf: URL(fileURLWithPath: truthPath)))
    let reader = try await CharacterReader(modelURL: URL(fileURLWithPath: modelPath), minimumConfidence: Float(option("--confidence") ?? "") ?? 0.35)
    let trials = try await CharacterExperiment.run(directory: URL(fileURLWithPath: photos), truth: truth,
                                                   plateWidths: [70, 90, 120, 160, 220, 300], config: .forModel, reader: reader)
    if let out = option("--out") { try JSONEncoder().encode(trials).write(to: URL(fileURLWithPath: out)) }
    print(CharacterExperiment.summarize(trials))
    if ProcessInfo.processInfo.environment["CHARS_DEBUG"] != nil {
        for t in trials where t.plateWidth == 160 { print(t.file, "truth", t.truth, "| system", t.system ?? "-", "| chars", t.characters ?? "-", t.charactersConfidence) }
    }

case "cut-sheets":
    // plate-bench cut-sheets <sheet-dir> --model <detector> --out <dir>      one folder of single plates per state
    guard let sheets = arguments.first, let modelPath = option("--model"), let outPath = option("--out") else { fail(usage) }
    let detector = try await ModelRegionDetector(modelURL: URL(fileURLWithPath: modelPath), minimumConfidence: 0.4, padding: 0.07)
    let files = try FileManager.default.contentsOfDirectory(atPath: sheets).filter { $0.hasPrefix("US_") && $0.hasSuffix(".jpg") }.sorted()
    var total = 0, dated = 0
    for file in files {
        let parts = file.dropLast(4).split(separator: "_")
        guard parts.count >= 3, let sheet = StillExperiment.load(URL(fileURLWithPath: sheets).appendingPathComponent(file)) else { continue }
        let state = String(parts[1].prefix(2)), kind = String(parts[2])
        let folder = URL(fileURLWithPath: outPath).appendingPathComponent(state)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, piece) in try await SheetCutter.cut(sheet, detector: detector).enumerated() {
            StillExperiment.write(piece.image, to: folder.appendingPathComponent("\(kind)-\(index)-\(piece.year.map(String.init) ?? "none").jpg"))
            total += 1; if piece.year != nil { dated += 1 }
        }
    }
    print("\(files.count) sheets, \(total) plates, \(dated) with a year")

case "states":
    // plate-bench states <dir with one folder per state> --model <state model> --detector <plate detector> [--out <json>]
    guard let photos = arguments.first, let modelPath = option("--model"), let detectorPath = option("--detector") else { fail(usage) }
    let trials = try await StateExperiment.run(directory: URL(fileURLWithPath: photos), classifier: StateClassifier(modelURL: URL(fileURLWithPath: modelPath)),
                                               detector: ModelRegionDetector(modelURL: URL(fileURLWithPath: detectorPath)))
    if let out = option("--out") { try JSONEncoder().encode(trials).write(to: URL(fileURLWithPath: out)) }
    print(StateExperiment.summarize(trials))

case "label-plates":
    // plate-bench label-plates <dir with one folder of single plates per state> --out <dataset dir> [--copies N]
    guard let plates = arguments.first, let outPath = option("--out"), let modelPath = option("--model") else { fail(usage) }
    let made = try await PlateLabeler.build(from: URL(fileURLWithPath: plates), to: URL(fileURLWithPath: outPath), copies: Int(option("--copies") ?? "") ?? 4,
                                            reader: CharacterReader(modelURL: URL(fileURLWithPath: modelPath), minimumConfidence: 0.3))
    print("\(made.plates) plates, \(made.labelled) labelled, \(made.pictures) pictures written")

case "wear-states":
    // plate-bench wear-states <dir with one folder of plates per state> --out <dir> [--copies N]
    guard let plates = arguments.first, let outPath = option("--out") else { fail(usage) }
    print(try PlateLabeler.wearForLooks(from: URL(fileURLWithPath: plates), to: URL(fileURLWithPath: outPath), copies: Int(option("--copies") ?? "") ?? 8), "worn copies written")

case "export-sounds":
    guard let directory = arguments.first else { fail(usage) }
    do {
        let folder = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var index = 1
        for sound in ConfirmationSound.allCases {
            guard let data = sound.wavData() else { continue }
            try data.write(to: folder.appendingPathComponent(String(format: "%02d %@ (in the app now).wav", index, sound.displayName)))
            index += 1
        }
        for sketch in SoundSketches.all {
            try SoundSketches.wavData(sketch.samples).write(to: folder.appendingPathComponent(String(format: "%02d %@ (new).wav", index, sketch.name)))
            index += 1
        }
        print("wrote \(index - 1) sounds to \(folder.path)")
    } catch { fail(String(describing: error)) }
case "demo-video":
    guard let out = option("--out") else { fail(usage) }
    let seconds = Double(option("--seconds") ?? "14") ?? 14
    let size = CGSize(width: 1920, height: 1080), fps = 30
    // --showcase: the drive at dusk the README's recording is made from; without it, the plain scene the UI tests check.
    let showcase = arguments.firstIndex(of: "--showcase").map { arguments.remove(at: $0) } != nil
    let count = showcase ? 0 : Int(seconds * 30)
    var frames: [CVPixelBuffer] = showcase ? Showcase.frames(seconds: seconds, fps: fps) : []
    for index in 0..<count {
        let t = Double(index) / Double(count)
        var items: [SyntheticScene.Item] = [
            .init(kind: .sign(lines: ["EXIT 25"]), quad: SyntheticScene.frontal(center: CGPoint(x: 0.22 - 0.1 * t, y: 0.16), pixelWidth: 420 + 200 * t, aspect: 4, in: size)),
            .init(kind: .sign(lines: ["NEXT", "EXIT 4", "2 MI"]), quad: SyntheticScene.frontal(center: CGPoint(x: 0.82 + 0.06 * t, y: 0.2), pixelWidth: 300 + 120 * t, aspect: 2, in: size)),
        ]
        // The car ahead: comes closer, drifts a little.
        items.append(.init(kind: .plate(text: "7ABC123", stateName: "CALIFORNIA"),
                           quad: SyntheticScene.frontal(center: CGPoint(x: 0.46 + 0.05 * sin(t * 9), y: 0.62 + 0.03 * t), pixelWidth: 190 + 110 * t, in: size)))
        // A car in the next lane passes through the middle third of the clip.
        if t > 0.3, t < 0.75 {
            let u = (t - 0.3) / 0.45
            let quad = SyntheticScene.frontal(center: CGPoint(x: 0.95 - 0.55 * u, y: 0.58), pixelWidth: 230, in: size)
            items.append(.init(kind: .plate(text: "KLM4821", stateName: "TEXAS"), quad: SyntheticScene.skewed(quad, foreshortening: 0.18)))
        }
        // Lettering on a truck, late in the clip.
        if t > 0.6 {
            items.append(.init(kind: .bodyText("SWIFT TRANSPORT 80012"), quad: SyntheticScene.frontal(center: CGPoint(x: 0.2, y: 0.45), pixelWidth: 520, aspect: 7, in: size)))
        }
        frames.append(SyntheticScene(size: size, items: items).render())
    }
    do {
        let url = try await VideoWriter.write(frames: frames, fps: Int32(fps))
        let target = URL(fileURLWithPath: out)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: url, to: target)
        print("wrote \(out): \(frames.count) frames")
    } catch { fail(String(describing: error)) }
case "wall-video":
    // A wall of made-up plates in short shots with cuts between them, and the answers: which plates a person could read.
    guard let out = option("--out"), let truthPath = option("--truth") else { fail(usage) }
    let seconds = Double(option("--seconds") ?? "40") ?? 40, shot = Double(option("--shot") ?? "4") ?? 4
    let seed = UInt64(option("--seed") ?? "7") ?? 7, fps = 10
    let wall = PlateWall(seconds: seconds, shotSeconds: shot, seed: seed)
    do {
        let count = Int(seconds * Double(fps))
        let url = try await VideoWriter.write(count: count, fps: Int32(fps)) { index in
            let items = wall.placed(at: Double(index) / Double(fps)).map {
                SyntheticScene.Item(kind: .plate(text: $0.plate.text, stateName: $0.plate.state), quad: $0.quad)
            }
            return SyntheticScene(size: wall.size, items: items).render()
        }
        let target = URL(fileURLWithPath: out)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: url, to: target)
        let readable = wall.readable(fps: Double(fps))
        let truth: [String: Any] = ["readable": readable, "all": wall.plates.map(\.text), "shots": wall.shots.map(\.start), "seed": seed]
        try JSONSerialization.data(withJSONObject: truth, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: truthPath))
        print("wrote \(out): \(count) frames, \(readable.count) readable plates of \(wall.plates.count)")
    } catch { fail(String(describing: error)) }
case "stills-aid":
    guard let out = option("--out"), let directory = arguments.first else { fail(usage) }
    do {
        let hits = try await StillExperiment.propose(directory: URL(fileURLWithPath: directory), cropsTo: URL(fileURLWithPath: out))
        try encoder.encode(hits).write(to: URL(fileURLWithPath: out).appendingPathComponent("hits.json"))
        for hit in hits where !hit.text.isEmpty { print(hit.crop, Int(hit.width), "px") }
    } catch { fail(String(describing: error)) }
case "stills":
    let truthPath = option("--truth"), outPath = option("--out"), dump = option("--dump"), configPath = option("--config")
    let tile = option("--tile").map { $0.split(separator: "x").compactMap { Double($0) } }.flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil }
    let detectorName = option("--detector") ?? "rect", modelPath = option("--model")
    let confidence = Float(option("--confidence") ?? "0.3") ?? 0.3
    guard let truthPath, let directory = arguments.first else { fail(usage) }
    do {
        let truth = try JSONDecoder().decode([StillExperiment.Truth].self, from: Data(contentsOf: URL(fileURLWithPath: truthPath)))
        let config = try configPath.map { try JSONDecoder().decode(PlateConfig.self, from: Data(contentsOf: URL(fileURLWithPath: $0))) } ?? (detectorName == "model" || detectorName == "attentive" ? .forModel : .initial)
        let (detector, _) = try await Runner.detector(named: detectorName, config: config, tile: tile, model: modelPath.map { URL(fileURLWithPath: $0) }, confidence: confidence)
        let trials = try await StillExperiment.run(directory: URL(fileURLWithPath: directory), truth: truth,
                                                   plateWidths: [50, 70, 90, 120, 160, 220, 300], config: config, detector: detector,
                                                   dumpTo: dump.map { URL(fileURLWithPath: $0) })
        if let outPath { try encoder.encode(trials).write(to: URL(fileURLWithPath: outPath)) }
        print(StillExperiment.summarize(trials))
    } catch { fail(String(describing: error)) }
default:
    fail(usage)
}

extension Optional {
    func asyncMapValue<T>(_ transform: (Wrapped) async throws -> T) async rethrows -> T? {
        guard let value = self else { return nil }
        return try await transform(value)
    }
}
