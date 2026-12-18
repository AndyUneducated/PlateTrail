import Foundation

/// Notes which step of the work is under way and how long each step takes, so that when the app stops moving there
/// is a record of where, and when it is slow there is a record of what.
/// A step is entered and left; a step entered and never left is where things stand still.
public enum StallRecorder {
    /// What `enter` hands back and `leave` wants: which run the step belongs to, and when it began.
    public struct Mark: Sendable {
        let run: Int
        let began: Double
    }

    private struct Step {
        var open = 0, finished = 0
        var seconds = 0.0, longest = 0.0, lastEntered = 0.0
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var run = 0
    nonisolated(unsafe) private static var steps: [String: Step] = [:]
    nonisolated(unsafe) private static var beats: [String: Double] = [:]
    nonisolated(unsafe) private static var watching = 0

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Starts a new record. Steps still open from the record before are forgotten, and their `leave` is ignored.
    public static func begin() {
        lock.lock(); run += 1; steps = [:]; beats = [:]; lock.unlock()
    }

    public static func enter(_ step: String) -> Mark {
        lock.lock(); defer { lock.unlock() }
        let t = now
        steps[step, default: Step()].open += 1
        steps[step]!.lastEntered = t
        return Mark(run: run, began: t)
    }

    public static func leave(_ step: String, _ mark: Mark) {
        lock.lock(); defer { lock.unlock() }
        guard mark.run == run, var noted = steps[step] else { return }
        let took = now - mark.began
        noted.open -= 1
        noted.finished += 1
        noted.seconds += took
        noted.longest = max(noted.longest, took)
        steps[step] = noted
    }

    /// "This part is alive": the frame loop and the main thread say so regularly.
    public static func beat(_ name: String) {
        lock.lock(); beats[name] = now; lock.unlock()
    }

    /// Everything noted so far, as text.
    public static func report() -> String {
        lock.lock(); defer { lock.unlock() }
        let t = now
        var lines = ["beats (seconds ago):"]
        for (name, at) in beats.sorted(by: { $0.key < $1.key }) { lines.append(String(format: "  %@ %.2f", name, t - at)) }
        lines.append("steps: open now / finished / mean ms / longest ms / last entered seconds ago")
        for (name, step) in steps.sorted(by: { $0.key < $1.key }) {
            let mean = step.finished > 0 ? step.seconds / Double(step.finished) * 1000 : 0
            lines.append(String(format: "  %@ %d / %d / %.1f / %.1f / %.2f", name, step.open, step.finished, mean, step.longest * 1000, t - step.lastEntered))
        }
        return lines.joined(separator: "\n")
    }

    /// Watches the named beats from a thread of its own until `stopWatching`. When one has been silent for `silence`
    /// seconds the report is written to `file`, and again every two seconds while the silence lasts.
    public static func watch(_ names: [String], silence: Double = 1.5, file: URL) {
        lock.lock()
        watching += 1
        let mine = watching
        lock.unlock()
        let thread = Thread {
            var lastWritten = -10.0
            while true {
                Thread.sleep(forTimeInterval: 0.5)
                lock.lock()
                let current = watching == mine
                let t = now
                let silent = names.filter { name in beats[name].map { t - $0 > silence } ?? false }
                lock.unlock()
                guard current else { return }
                guard !silent.isEmpty, t - lastWritten >= 2 else { continue }
                lastWritten = t
                let text = "silent: \(silent.joined(separator: ", "))\nwritten: \(Date())\n" + report() + "\n"
                try? text.write(to: file, atomically: true, encoding: .utf8)
            }
        }
        thread.name = "StallRecorder"
        thread.start()
    }

    public static func stopWatching() {
        lock.lock(); watching += 1; lock.unlock()
    }
}
