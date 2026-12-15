import CoreImage
import CoreVideo
import Vision

/// Things about the picture itself that make recognition worse, worth telling the person about.
public struct FrameConditions: Sendable, Equatable {
    /// Mean brightness, 0 (black) to 1 (white).
    public var brightness: Double
    /// How likely it is that the lens is smudged, 0 to 1.
    public var smudge: Double

    public init(brightness: Double, smudge: Double) {
        self.brightness = brightness
        self.smudge = smudge
    }

    /// Below this the scene is too dark to read plates reliably.
    public static let darkThreshold = 0.12
    public static let smudgeThreshold = 0.7

    public var isDark: Bool { brightness < Self.darkThreshold }
    public var isSmudged: Bool { smudge >= Self.smudgeThreshold }

    private static let context = CIContext(options: [.workingColorSpace: NSNull()])

    /// Measures one frame. Cheap enough to run every couple of seconds, not every frame.
    public static func measure(_ frame: Frame) async -> FrameConditions {
        let image = CIImage(cvPixelBuffer: frame.pixelBuffer)
        let average = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: image.extent)])
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        let brightness = (0.2126 * Double(pixel[0]) + 0.7152 * Double(pixel[1]) + 0.0722 * Double(pixel[2])) / 255
        let smudge = (try? await DetectLensSmudgeRequest().perform(on: frame.pixelBuffer).confidence).map(Double.init) ?? 0
        return FrameConditions(brightness: brightness, smudge: smudge)
    }
}
