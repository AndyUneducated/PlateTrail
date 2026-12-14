import Foundation

/// What `plate-bench run` writes for one video.
public struct BenchOutput: Codable, Sendable {
    public var result: RunResult
    public var condition: String?
    public var score: Score?

    public init(result: RunResult, condition: String?, score: Score?) {
        self.result = result
        self.condition = condition
        self.score = score
    }
}

public enum Report {
    public static let minFrames = 3

    /// A table of rates per condition. Contains counts only, never plate text.
    public static func summarize(_ outputs: [BenchOutput]) -> String {
        func pct(_ v: Double) -> String { String(format: "%5.1f%%", v * 100) }
        var lines = ["condition      videos  clear  read-once  read-stable  candidates  wrong  misrecord  ms/frame"]
        let scored = outputs.filter { $0.score != nil }
        let groups = Dictionary(grouping: scored, by: { $0.condition ?? "unknown" })
        func row(_ name: String, _ items: [BenchOutput]) -> String {
            let total = items.compactMap(\.score).reduce(Score(), +)
            let ms = items.map(\.result.msPerFrame).reduce(0, +) / Double(max(1, items.count))
            return name.padding(toLength: 14, withPad: " ", startingAt: 0)
                + String(format: " %6d %6d  ", items.count, total.clearTotal)
                + "   \(pct(total.readRateOnce))       \(pct(total.readRateStable))"
                + String(format: "  %10d %6d  ", total.candidates, total.wrongCandidates)
                + "  \(pct(total.misrecordRate))" + String(format: "  %8.1f", ms)
        }
        for name in groups.keys.sorted() { lines.append(row(name, groups[name]!)) }
        lines.append(row("ALL", scored))
        return lines.joined(separator: "\n")
    }
}
