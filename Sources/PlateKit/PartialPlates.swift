import Foundation

/// Notices when one number is a piece of another recorded moments apart.
///
/// A plate half hidden behind another vehicle reads cleanly as the visible end of its number: 3YFG582 with its left
/// half covered is G582, frame after frame, and looks like a plate in every way. Nothing in a single view tells the
/// two apart. What does is time: the plate is usually seen whole a moment earlier or later, and then the short
/// number is one end of the long one.
public struct PartialPlates: Sendable {
    public enum Verdict: Equatable, Sendable {
        /// Nothing recent is a piece of it, and it is a piece of nothing recent.
        case whole
        /// It is one end of this number, recorded a moment ago: the plate is going out of view, not a new plate.
        case partOf(String)
        /// These numbers, recorded a moment ago, were pieces of it. They should give way to it.
        case completes([String])
    }

    /// Seconds within which two numbers are taken for views of one plate.
    public static let window: TimeInterval = 20
    /// A piece shorter than this says too little to tie it to a longer number.
    public static let minimumPiece = 3
    /// A piece missing more characters than this is not taken for the same plate.
    public static let maximumMissing = 4

    private var recent: [(text: String, time: TimeInterval)] = []

    public init() {}

    /// Whether `short` is what is left of `long` when one end of the plate is covered.
    public static func isPiece(_ short: String, of long: String) -> Bool {
        let missing = long.count - short.count
        guard short.count >= minimumPiece, (1...maximumMissing).contains(missing) else { return false }
        return long.hasSuffix(short) || long.hasPrefix(short)
    }

    /// Call once for each newly confirmed number, in order.
    public mutating func judge(_ text: String, at time: TimeInterval) -> Verdict {
        recent.removeAll { time - $0.time > Self.window || $0.time > time }
        if let longer = recent.last(where: { Self.isPiece(text, of: $0.text) }) { return .partOf(longer.text) }
        let pieces = recent.filter { Self.isPiece($0.text, of: text) }.map(\.text)
        recent.removeAll { pieces.contains($0.text) }
        recent.append((text, time))
        return pieces.isEmpty ? .whole : .completes(pieces)
    }

    public mutating func reset() { recent.removeAll() }
}
