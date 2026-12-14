import BenchCore
import Foundation
import PlateKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("plate-bench: \(message)\n".utf8))
    exit(1)
}

let usage = """
usage:
  plate-bench run <video> [--truth <json>] [--stride N] [--out <json>] [--config <json>]
  plate-bench summarize <directory-of-run-outputs>
  plate-bench aid <video> --out <dir> [--every S] [--from S] [--to S]     whole-frame text hits, for annotating
  plate-bench frames <video> --out <dir> [--every S] [--from S] [--to S] [--width W]
  plate-bench crop <video> --at S --rect x,y,w,h --out <jpg>
"""

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else { fail(usage) }
arguments.removeFirst()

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
    let stride = option("--stride").map { Int($0) ?? { fail("--stride must be a whole number") }() } ?? 1
    guard let videoPath = arguments.first else { fail(usage) }
    do {
        // Load the annotation first: a bad one should stop the run before minutes of processing.
        let truth = try truthPath.map { try GroundTruth.load(URL(fileURLWithPath: $0)) }
        let config = try configPath.map { try JSONDecoder().decode(PlateConfig.self, from: Data(contentsOf: URL(fileURLWithPath: $0))) } ?? .initial
        let result = try await Runner.run(video: URL(fileURLWithPath: videoPath), stride: stride, config: config)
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
default:
    fail(usage)
}
