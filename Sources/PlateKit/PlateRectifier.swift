import CoreGraphics
import CoreImage
import CoreVideo
import RecognitionPipeline
import Vision

/// Turns the upright box a detector draws around a plate into the plate's own four corners.
///
/// A trained detector says where a plate is with a box whose sides are level. A plate seen from the side or on a
/// leaning car is not level: cut out with that box, its number is slanted and reads badly. Inside the box the plate
/// is the dominant rectangle, which is exactly what the system rectangle detector is good at finding, so it is asked
/// for the corners there. With the corners the plate can be flattened before it is read, and outlined as it really lies.
public struct PlateRectifier: Sendable {
    /// The box is grown by this fraction before looking, so a plate whose corners poke out of it is still whole.
    public var searchPadding: CGFloat = 0.18
    /// The rectangle found must cover at least this share of the detector's box; smaller ones are stickers or the number itself.
    public var minimumCoverage: CGFloat = 0.45
    /// ...and at most this much of it; larger ones are the panel the plate is mounted on.
    public var maximumCoverage: CGFloat = 1.35
    /// Accepted width / height of the rectangle found, measured in pixels.
    public var aspectRatioRange: ClosedRange<Double> = 1.4...3.2

    public init() {}

    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// The plate's corners in frame coordinates, or nil when no convincing rectangle is found and the box should be used as it is.
    public func corners(of region: Region, in frame: Frame) async throws -> Quad? {
        let size = frame.size
        let box = region.quad.boundingBox
        let search = box.insetBy(dx: -box.width * searchPadding, dy: -box.height * searchPadding)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let pixels = CGRect(x: search.minX * size.width, y: search.minY * size.height, width: search.width * size.width, height: search.height * size.height).integral
        guard pixels.width >= 24, pixels.height >= 12 else { return nil }

        // Cut the search area out, enlarged a little when small: the rectangle detector likes something to work with.
        let scale = max(1, 220 / pixels.width)
        let ciRect = CGRect(x: pixels.minX, y: size.height - pixels.maxY, width: pixels.width, height: pixels.height)
        let image = CIImage(cvPixelBuffer: frame.pixelBuffer).cropped(to: ciRect)
            .transformed(by: CGAffineTransform(translationX: -ciRect.minX, y: -ciRect.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let crop = Self.context.createCGImage(image, from: image.extent.integral) else { return nil }
        let cropSize = CGSize(width: crop.width, height: crop.height)

        var request = DetectRectanglesRequest()
        request.minimumAspectRatio = 0.25
        request.maximumAspectRatio = 0.85
        request.minimumSize = 0.3
        request.maximumObservations = 6
        request.minimumConfidence = 0.3
        request.quadratureToleranceDegrees = 35

        let boxInCrop = CGRect(x: (box.minX * size.width - pixels.minX) / pixels.width, y: (box.minY * size.height - pixels.minY) / pixels.height,
                               width: box.width * size.width / pixels.width, height: box.height * size.height / pixels.height)
        var best: (quad: Quad, area: CGFloat)?
        for observation in try await request.perform(on: crop) {
            func flip(_ p: NormalizedPoint) -> CGPoint { CGPoint(x: p.x, y: 1 - p.y) }
            let quad = Quad(topLeft: flip(observation.topLeft), topRight: flip(observation.topRight),
                            bottomRight: flip(observation.bottomRight), bottomLeft: flip(observation.bottomLeft))
            let area = quad.area(imageSize: cropSize)
            let boxArea = boxInCrop.width * cropSize.width * boxInCrop.height * cropSize.height
            // It has to be about the plate: centred on the detector's box, covering much of it, and plate-shaped.
            guard boxInCrop.contains(quad.center),
                  area >= boxArea * minimumCoverage, area <= boxArea * maximumCoverage,
                  aspectRatioRange.contains(Double(quad.aspectRatio(imageSize: cropSize))),
                  area > (best?.area ?? 0) else { continue }
            best = (quad, area)
        }
        guard let found = best?.quad else { return nil }
        func map(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (pixels.minX + p.x * pixels.width) / size.width, y: (pixels.minY + p.y * pixels.height) / size.height)
        }
        return Quad(topLeft: map(found.topLeft), topRight: map(found.topRight), bottomRight: map(found.bottomRight), bottomLeft: map(found.bottomLeft))
    }
}

/// A detector whose regions hug each plate's four corners wherever those can be found.
public struct RectifyingRegionDetector<Base: RegionDetector>: RegionDetector {
    static var atOnce: Int { 3 }
    private let base: Base
    private let rectifier: PlateRectifier

    public init(base: Base, rectifier: PlateRectifier = PlateRectifier()) {
        self.base = base
        self.rectifier = rectifier
    }

    public func detect(in frame: Frame) async throws -> [Region] {
        let searching = StallRecorder.enter("search")
        let regions: [Region]
        do { regions = try await base.detect(in: frame); StallRecorder.leave("search", searching) } catch { StallRecorder.leave("search", searching); throw error }
        // The regions are independent, so their corners are looked for at the same time.
        let cornering = StallRecorder.enter("corners, all")
        defer { StallRecorder.leave("corners, all", cornering) }
        // A few at a time: with a street full of plates every shared thread would otherwise be waiting on Vision at once,
        // which is how the verifier once stopped the app (see `Turnstile`).
        return try await withThrowingTaskGroup(of: (Int, Region).self) { group in
            var result = regions
            for (index, region) in regions.enumerated() {
                if index >= Self.atOnce, let (done, better) = try await group.next() { result[done] = better }
                group.addTask {
                    guard let quad = try await rectifier.corners(of: region, in: frame) else { return (index, region) }
                    return (index, Region(quad: quad, confidence: region.confidence))
                }
            }
            for try await (index, region) in group { result[index] = region }
            return result
        }
    }
}
