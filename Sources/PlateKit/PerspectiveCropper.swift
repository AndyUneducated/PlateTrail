import CoreGraphics
import CoreImage
import CoreVideo
import RecognitionPipeline

/// Turns a quad in a frame into an upright, front-facing image.
public enum PerspectiveCropper {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// Returns nil when the quad leaves the image or is degenerate.
    public static func crop(_ quad: Quad, from buffer: CVPixelBuffer, outputHeight: Int) -> CGImage? {
        guard quad.isInsideImage(tolerance: 0.001) else { return nil }
        let width = CGFloat(CVPixelBufferGetWidth(buffer))
        let height = CGFloat(CVPixelBufferGetHeight(buffer))
        let size = CGSize(width: width, height: height)
        guard quad.area(imageSize: size) > 16 else { return nil }

        func vector(_ p: CGPoint) -> CIVector { CIVector(x: p.x * width, y: (1 - p.y) * height) }
        let corrected = CIImage(cvPixelBuffer: buffer).applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": vector(quad.topLeft),
            "inputTopRight": vector(quad.topRight),
            "inputBottomRight": vector(quad.bottomRight),
            "inputBottomLeft": vector(quad.bottomLeft),
        ])
        let extent = corrected.extent
        guard extent.width >= 1, extent.height >= 1, !extent.isInfinite else { return nil }
        let scale = CGFloat(outputHeight) / extent.height
        let scaled = corrected
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1.0])
        return context.createCGImage(scaled, from: scaled.extent.integral)
    }
}
