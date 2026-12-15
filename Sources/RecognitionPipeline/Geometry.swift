import CoreGraphics

/// A quadrilateral in normalized image coordinates: origin top-left, y pointing down, both axes 0...1.
public struct Quad: Sendable, Equatable, Codable {
    public var topLeft: CGPoint
    public var topRight: CGPoint
    public var bottomRight: CGPoint
    public var bottomLeft: CGPoint

    public init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    public init(rect: CGRect) {
        self.init(
            topLeft: CGPoint(x: rect.minX, y: rect.minY),
            topRight: CGPoint(x: rect.maxX, y: rect.minY),
            bottomRight: CGPoint(x: rect.maxX, y: rect.maxY),
            bottomLeft: CGPoint(x: rect.minX, y: rect.maxY)
        )
    }

    public var corners: [CGPoint] { [topLeft, topRight, bottomRight, bottomLeft] }

    public var center: CGPoint {
        let c = corners
        return CGPoint(x: c.map(\.x).reduce(0, +) / 4, y: c.map(\.y).reduce(0, +) / 4)
    }

    public var boundingBox: CGRect {
        let xs = corners.map(\.x), ys = corners.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// Mean width over mean height, measured in pixels of an image of the given size.
    public func aspectRatio(imageSize: CGSize) -> CGFloat {
        func d(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot((a.x - b.x) * imageSize.width, (a.y - b.y) * imageSize.height)
        }
        let width = (d(topLeft, topRight) + d(bottomLeft, bottomRight)) / 2
        let height = (d(topLeft, bottomLeft) + d(topRight, bottomRight)) / 2
        return height > 0 ? width / height : .infinity
    }

    /// Mean edge height in pixels.
    public func height(imageSize: CGSize) -> CGFloat {
        func d(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot((a.x - b.x) * imageSize.width, (a.y - b.y) * imageSize.height)
        }
        return (d(topLeft, bottomLeft) + d(topRight, bottomRight)) / 2
    }

    /// Area in pixels of an image of the given size.
    public func area(imageSize: CGSize) -> CGFloat {
        let p = corners.map { CGPoint(x: $0.x * imageSize.width, y: $0.y * imageSize.height) }
        var sum: CGFloat = 0
        for i in 0..<4 {
            let a = p[i], b = p[(i + 1) % 4]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2
    }

    /// Whether every corner lies inside the unit square, allowing `tolerance` of overshoot.
    public func isInsideImage(tolerance: CGFloat = 0) -> Bool {
        corners.allSatisfy {
            $0.x >= -tolerance && $0.x <= 1 + tolerance && $0.y >= -tolerance && $0.y <= 1 + tolerance
        }
    }

    /// Whether `other` lies entirely inside this quad once this quad is grown about its center by `tolerance` (0.1 = 10%).
    public func contains(_ other: Quad, tolerance: CGFloat = 0) -> Bool {
        let c = center
        let grown = corners.map { CGPoint(x: c.x + ($0.x - c.x) * (1 + tolerance), y: c.y + ($0.y - c.y) * (1 + tolerance)) }
        return other.corners.allSatisfy { point in
            var sign: CGFloat = 0
            for i in 0..<4 {
                let a = grown[i], b = grown[(i + 1) % 4]
                let cross = (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x)
                if cross != 0 {
                    if sign == 0 { sign = cross } else if (cross > 0) != (sign > 0) { return false }
                }
            }
            return true
        }
    }

    /// The quad grown or shrunk about its centre: `width` along its top and bottom edges, `height` along its sides.
    /// 1 leaves it as it is. The quad keeps its tilt, which an inset of its upright box would not.
    public func scaled(width: CGFloat, height: CGFloat) -> Quad {
        // Each corner is the centre plus half the horizontal edge plus half the vertical edge, so scale those two parts.
        let c = center
        func corner(_ p: CGPoint, alongWidth a: CGPoint, alongHeight b: CGPoint) -> CGPoint {
            let half = CGPoint(x: (p.x - a.x) / 2, y: (p.y - a.y) / 2)          // half of the width edge ending at p
            let halfOther = CGPoint(x: (p.x - b.x) / 2, y: (p.y - b.y) / 2)     // half of the height edge ending at p
            let mid = CGPoint(x: p.x - half.x - halfOther.x, y: p.y - half.y - halfOther.y)
            return CGPoint(x: c.x + (mid.x - c.x) + half.x * width + halfOther.x * height,
                           y: c.y + (mid.y - c.y) + half.y * width + halfOther.y * height)
        }
        return Quad(topLeft: corner(topLeft, alongWidth: topRight, alongHeight: bottomLeft),
                    topRight: corner(topRight, alongWidth: topLeft, alongHeight: bottomRight),
                    bottomRight: corner(bottomRight, alongWidth: bottomLeft, alongHeight: topRight),
                    bottomLeft: corner(bottomLeft, alongWidth: bottomRight, alongHeight: topLeft))
    }

    /// The quad with every corner pulled inside the unit square.
    public var clampedToImage: Quad {
        func clamp(_ p: CGPoint) -> CGPoint { CGPoint(x: min(1, max(0, p.x)), y: min(1, max(0, p.y))) }
        return Quad(topLeft: clamp(topLeft), topRight: clamp(topRight), bottomRight: clamp(bottomRight), bottomLeft: clamp(bottomLeft))
    }

    /// Intersection over union of the two bounding boxes.
    public func boundingBoxIoU(_ other: Quad) -> CGFloat {
        let a = boundingBox, b = other.boundingBox
        let i = a.intersection(b)
        guard !i.isNull, i.width > 0, i.height > 0 else { return 0 }
        let inter = i.width * i.height
        return inter / (a.width * a.height + b.width * b.height - inter)
    }
}
