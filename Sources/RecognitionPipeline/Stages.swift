/// A place in a frame that may hold something worth reading.
public struct Region: Sendable, Equatable {
    public let quad: Quad
    public let confidence: Float

    public init(quad: Quad, confidence: Float) {
        self.quad = quad
        self.confidence = confidence
    }
}

/// Produces frames, oldest first. Each call to `frames()` starts from the beginning.
public protocol FrameSource: Sendable {
    func frames() -> AsyncThrowingStream<Frame, Error>
}

/// Finds candidate regions in a single frame.
public protocol RegionDetector: Sendable {
    func detect(in frame: Frame) async throws -> [Region]
}

/// How one look at a region ended.
public enum Attempt<Content: Sendable>: Sendable {
    /// Something acceptable was read.
    case read(Content)
    /// The region holds what is being looked for, and this frame's reading of it was not good enough to count.
    /// Worth another look in the very next frame.
    case nearly
    /// Too small to read yet. Nothing was spent finding that out and nothing is learnt from it.
    case notYet
    /// Nothing here to read. Such a region is looked at less and less often.
    case nothing
}

/// Reads the content of one region, or returns nil when there is nothing acceptable to read.
public protocol ContentRecognizer<Content>: Sendable {
    associatedtype Content: Sendable
    func recognize(_ region: Region, in frame: Frame) async throws -> Content?
    /// As `recognize`, and says whether a failure was a near miss. By default every failure is "nothing".
    func attempt(_ region: Region, in frame: Frame) async throws -> Attempt<Content>
    /// As `attempt`, told what earlier frames read of the same thing, so that work whose answer is already in hand
    /// can be left out. By default the earlier readings are ignored.
    func attempt(_ region: Region, in frame: Frame, after earlier: [Content]) async throws -> Attempt<Content>
    /// Whether the region can be read at all yet; false for one still too small. Such a region is passed over without
    /// taking one of the frame's few reads. Has to be cheap. By default everything can be read.
    func isReadable(_ region: Region, in frame: Frame) -> Bool
}

public extension ContentRecognizer {
    func isReadable(_ region: Region, in frame: Frame) -> Bool { true }

    func attempt(_ region: Region, in frame: Frame) async throws -> Attempt<Content> {
        try await recognize(region, in: frame).map { .read($0) } ?? .nothing
    }

    func attempt(_ region: Region, in frame: Frame, after earlier: [Content]) async throws -> Attempt<Content> {
        try await attempt(region, in: frame)
    }
}

/// Hides which detector is in use, so it can be chosen at run time.
public struct AnyRegionDetector: RegionDetector {
    private let base: any RegionDetector
    public init(_ base: any RegionDetector) { self.base = base }
    public func detect(in frame: Frame) async throws -> [Region] { try await base.detect(in: frame) }
}
