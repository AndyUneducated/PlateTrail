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

/// Reads the content of one region, or returns nil when there is nothing acceptable to read.
public protocol ContentRecognizer<Content>: Sendable {
    associatedtype Content: Sendable
    func recognize(_ region: Region, in frame: Frame) async throws -> Content?
}

/// Hides which detector is in use, so it can be chosen at run time.
public struct AnyRegionDetector: RegionDetector {
    private let base: any RegionDetector
    public init(_ base: any RegionDetector) { self.base = base }
    public func detect(in frame: Frame) async throws -> [Region] { try await base.detect(in: frame) }
}
