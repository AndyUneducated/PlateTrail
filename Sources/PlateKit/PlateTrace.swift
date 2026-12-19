import Foundation
import RecognitionPipeline

/// What each reader made of one look at one plate, for measurement. Off unless a sink is set; the app never sets one.
public enum PlateTrace {
    public struct Look: Sendable {
        public var time: TimeInterval
        public var quad: Quad
        /// Where the look ended: "verifier", "no reading", "spared", "endorsed", "unendorsed" or "unsure".
        public var step: String
        /// The plate reader's number and the probability of its least certain character.
        public var reader: String?
        public var readerConfidence: Float?
        /// What the system's recogniser offered for the tallest line, most likely first, as it wrote them.
        public var system: [String]
        /// Those of them that pass for a plate number, normalised.
        public var systemAccepted: [String]
        /// The plate reader's three likeliest characters for each of its ten slots, likeliest first, and their probabilities.
        public var slotCharacters: [String]? = nil
        public var slotProbabilities: [[Float]]? = nil
    }

    /// Carries the plate reader's whole answer out of the call that made it, while a trace is being taken.
    final class SlotBox: @unchecked Sendable {
        var slots: [[Float]]?
    }
    @TaskLocal static var box: SlotBox?

    private static let lock = NSLock()
    nonisolated(unsafe) private static var sink: (@Sendable (Look) -> Void)?

    public static func set(_ sink: (@Sendable (Look) -> Void)?) {
        lock.withLock { self.sink = sink }
    }

    static var isOn: Bool { lock.withLock { sink != nil } }

    static func note(_ look: @autoclosure () -> Look) {
        guard let sink = lock.withLock({ self.sink }) else { return }
        sink(look())
    }
}
