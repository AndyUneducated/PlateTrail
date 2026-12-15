import CoreGraphics
import RecognitionPipeline

/// Maps places in a camera frame to places on screen when the picture fills the view and overflows on one axis.
public struct AspectFillMapping: Sendable, Equatable {
    public let frameSize: CGSize
    public let viewSize: CGSize

    public init(frameSize: CGSize, viewSize: CGSize) {
        self.frameSize = frameSize
        self.viewSize = viewSize
    }

    private var scale: CGFloat {
        guard frameSize.width > 0, frameSize.height > 0 else { return 1 }
        return max(viewSize.width / frameSize.width, viewSize.height / frameSize.height)
    }

    /// A normalized frame point (top-left origin) in view points.
    public func point(_ normalized: CGPoint) -> CGPoint {
        let shown = CGSize(width: frameSize.width * scale, height: frameSize.height * scale)
        return CGPoint(x: normalized.x * shown.width - (shown.width - viewSize.width) / 2,
                       y: normalized.y * shown.height - (shown.height - viewSize.height) / 2)
    }

    public func corners(of quad: Quad) -> [CGPoint] {
        quad.corners.map(point)
    }

    /// The part of the frame that is actually on screen, normalized. Searching outside it would find plates the user cannot see.
    public var visibleRegion: CGRect {
        let shown = CGSize(width: frameSize.width * scale, height: frameSize.height * scale)
        guard shown.width > 0, shown.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        let width = viewSize.width / shown.width, height = viewSize.height / shown.height
        return CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }
}

/// Smooths a quad's motion between pipeline results so the outline glides instead of jumping.
public struct QuadSmoother: Sendable {
    /// 0 = never moves, 1 = no smoothing.
    public var responsiveness: CGFloat
    public private(set) var value: Quad?

    public init(responsiveness: CGFloat = 0.55) {
        self.responsiveness = responsiveness
    }

    public mutating func update(toward target: Quad) -> Quad {
        guard let current = value else { value = target; return target }
        func blend(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * responsiveness, y: a.y + (b.y - a.y) * responsiveness)
        }
        let next = Quad(topLeft: blend(current.topLeft, target.topLeft), topRight: blend(current.topRight, target.topRight),
                        bottomRight: blend(current.bottomRight, target.bottomRight), bottomLeft: blend(current.bottomLeft, target.bottomLeft))
        value = next
        return next
    }
}
