import CoreGraphics
import CoreVideo

/// One upright video frame.
public struct Frame: @unchecked Sendable {
    public let pixelBuffer: CVPixelBuffer
    /// Seconds since the start of the source.
    public let time: TimeInterval

    public init(pixelBuffer: CVPixelBuffer, time: TimeInterval) {
        self.pixelBuffer = pixelBuffer
        self.time = time
    }

    public var size: CGSize {
        CGSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
    }
}
