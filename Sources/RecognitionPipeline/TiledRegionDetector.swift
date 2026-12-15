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
    /// The frame is shrunk by this factor before it is cut into tiles: 1 looks at full size, 3 at a third.
    /// Shrinking brings large things down to a size that fits inside one tile.
    public let shrink: CGFloat

    public init(base: Base, tileSize: CGSize, overlap: CGFloat = 0.25, regionOfInterest: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), shrink: CGFloat = 1) {
        self.base = base
        self.tileSize = tileSize
        self.overlap = overlap
        self.regionOfInterest = regionOfInterest
        self.shrink = max(1, shrink)
    }

    /// Tile rectangles in frame pixels, top-left origin, covering the region of interest.
    /// With `shrink` above 1 each tile covers that many times more of the frame.
    public func tiles(for size: CGSize) -> [CGRect] {
        let tileSize = CGSize(width: self.tileSize.width * shrink, height: self.tileSize.height * shrink)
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
        let area = CGRect(x: regionOfInterest.minX * size.width, y: regionOfInterest.minY * size.height,
                          width: regionOfInterest.width * size.width, height: regionOfInterest.height * size.height).integral
        var found: [Region] = []
        for tile in tiles(for: size) {
            // Core Image has its origin at the bottom-left.
            let ciRect = CGRect(x: tile.minX, y: size.height - tile.maxY, width: tile.width, height: tile.height)
            let width = Int((tile.width / shrink).rounded()), height = Int((tile.height / shrink).rounded())
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                                [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &buffer)
            guard let buffer else { continue }
            let piece = source.cropped(to: ciRect)
                .transformed(by: CGAffineTransform(translationX: -ciRect.minX, y: -ciRect.minY))
                .transformed(by: CGAffineTransform(scaleX: 1 / shrink, y: 1 / shrink))
            TileRenderer.context.render(piece, to: buffer)
            for region in try await base.detect(in: Frame(pixelBuffer: buffer, time: frame.time)) {
                // Something cut off by a seam between tiles is only part of the thing. The neighbouring tile,
                // or a coarser pass, sees it whole; a part must never be passed on as if it were the whole.
                let box = region.quad.boundingBox
                let edge: CGFloat = 0.012
                if (box.minX < edge && tile.minX > area.minX + 0.5) || (box.maxX > 1 - edge && tile.maxX < area.maxX - 0.5)
                    || (box.minY < edge && tile.minY > area.minY + 0.5) || (box.maxY > 1 - edge && tile.maxY < area.maxY - 0.5) {
                    continue
                }
                func map(_ p: CGPoint) -> CGPoint {
                    CGPoint(x: (tile.minX + p.x * tile.width) / size.width, y: (tile.minY + p.y * tile.height) / size.height)
                }
                let quad = Quad(topLeft: map(region.quad.topLeft), topRight: map(region.quad.topRight),
                                bottomRight: map(region.quad.bottomRight), bottomLeft: map(region.quad.bottomLeft))
                merge(Region(quad: quad, confidence: region.confidence), into: &found)
            }
        }
        return found
    }
}

/// Adds a region to a list unless the list already holds the same thing; of two overlapping regions the more confident stays.
func sameThing(_ a: Region, _ b: Region) -> Bool {
    func point(_ p: CGPoint) -> Quad { Quad(rect: CGRect(origin: p, size: .zero)) }
    return a.quad.boundingBoxIoU(b.quad) > 0.4 || (a.quad.contains(point(b.quad.center)) && b.quad.contains(point(a.quad.center)))
}

func merge(_ region: Region, into found: inout [Region]) {
    if let index = found.firstIndex(where: { sameThing($0, region) }) {
        if region.confidence > found[index].confidence { found[index] = region }
    } else {
        found.append(region)
    }
}

/// Runs several detectors on the same frame and reports each thing once.
/// Typically the same detector at several scales: fine tiles for small things, a coarse pass for large ones.
public struct UnionRegionDetector: RegionDetector {
    private let detectors: [any RegionDetector]

    public init(_ detectors: [any RegionDetector]) {
        self.detectors = detectors
    }

    public func detect(in frame: Frame) async throws -> [Region] {
        var found: [Region] = []
        // Earlier detectors win: list the finest first, since its boxes are the most precise.
        for detector in detectors {
            for region in try await detector.detect(in: frame) where !found.contains(where: { sameThing($0, region) }) {
                found.append(region)
            }
        }
        return found
    }
}

enum TileRenderer {
    static let context = CIContext(options: [.cacheIntermediates: false])
}
