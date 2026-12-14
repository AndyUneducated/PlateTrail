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
default:
    fail(usage)
}
