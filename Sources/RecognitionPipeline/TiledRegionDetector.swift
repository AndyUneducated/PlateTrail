import CoreGraphics
import CoreImage
import CoreVideo

/// Runs another detector on overlapping tiles of the frame and maps what it finds back to the whole frame.
///
/// Detectors shrink a large frame before looking at it, which makes small things vanish.
/// Looking at tiles keeps them at full size, at the cost of one detector run per tile.
public struct TiledRegionDetector<Base: RegionDetector>: RegionDetector {
    public let base: Base
    /// Tile size in pixels.
    public let tileSize: CGSize
    /// Fraction of a tile shared with its neighbour, so nothing is lost on a seam.
    public let overlap: CGFloat
    /// Only this part of the frame is searched, in normalized top-left coordinates.
    public let regionOfInterest: CGRect

    public init(base: Base, tileSize: CGSize, overlap: CGFloat = 0.25, regionOfInterest: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) {
        self.base = base
        self.tileSize = tileSize
        self.overlap = overlap
        self.regionOfInterest = regionOfInterest
    }

    /// Tile rectangles in pixels, top-left origin, covering the region of interest.
    public func tiles(for size: CGSize) -> [CGRect] {
        let area = CGRect(x: regionOfInterest.minX * size.width, y: regionOfInterest.minY * size.height,
                          width: regionOfInterest.width * size.width, height: regionOfInterest.height * size.height).integral
        func starts(_ origin: CGFloat, _ length: CGFloat, _ tile: CGFloat) -> [CGFloat] {
            guard length > tile else { return [origin] }
            let step = tile * (1 - overlap)
            let count = Int(((length - tile) / step).rounded(.up)) + 1
            return (0..<count).map { min(origin + CGFloat($0) * step, origin + length - tile).rounded() }
        }
        let width = min(tileSize.width, area.width), height = min(tileSize.height, area.height)
        return starts(area.minY, area.height, height).flatMap { y in
            starts(area.minX, area.width, width).map { x in CGRect(x: x, y: y, width: width, height: height) }
        }
    }

    public func detect(in frame: Frame) async throws -> [Region] {
        let size = frame.size
        let source = CIImage(cvPixelBuffer: frame.pixelBuffer)
        var found: [Region] = []
        for tile in tiles(for: size) {
            // Core Image has its origin at the bottom-left.
            let ciRect = CGRect(x: tile.minX, y: size.height - tile.maxY, width: tile.width, height: tile.height)
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, Int(tile.width), Int(tile.height), kCVPixelFormatType_32BGRA,
                                [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &buffer)
            guard let buffer else { continue }
            let piece = source.cropped(to: ciRect).transformed(by: CGAffineTransform(translationX: -ciRect.minX, y: -ciRect.minY))
            TileRenderer.context.render(piece, to: buffer)
            for region in try await base.detect(in: Frame(pixelBuffer: buffer, time: frame.time)) {
                func map(_ p: CGPoint) -> CGPoint {
                    CGPoint(x: (tile.minX + p.x * tile.width) / size.width, y: (tile.minY + p.y * tile.height) / size.height)
                }
                let quad = Quad(topLeft: map(region.quad.topLeft), topRight: map(region.quad.topRight),
                                bottomRight: map(region.quad.bottomRight), bottomLeft: map(region.quad.bottomLeft))
                // The same thing seen in two overlapping tiles is one region.
                if let index = found.firstIndex(where: { $0.quad.boundingBoxIoU(quad) > 0.5 }) {
                    if region.confidence > found[index].confidence { found[index] = Region(quad: quad, confidence: region.confidence) }
                } else {
                    found.append(Region(quad: quad, confidence: region.confidence))
                }
            }
        }
        return found
    }
}

enum TileRenderer {
    static let context = CIContext(options: [.cacheIntermediates: false])
}
