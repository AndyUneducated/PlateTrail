import CoreGraphics
import CoreImage
import CoreText
import CoreVideo
import Foundation
import RecognitionPipeline

/// Draws made-up road scenes: plates plus things that must never be mistaken for plates.
/// Everything is generated, so these images can live in a public repository.
public struct SyntheticScene: Sendable {
    public struct Item: Sendable {
        public enum Kind: Sendable {
            /// White plate with a dark number, optionally a small state name on top.
            case plate(text: String, stateName: String?)
            /// Green road sign with one or more lines of white text.
            case sign(lines: [String])
            /// Text painted straight onto a vehicle, no surrounding panel.
            case bodyText(String)
        }
        public var kind: Kind
        public var quad: Quad
        public init(kind: Kind, quad: Quad) {
            self.kind = kind
            self.quad = quad
        }
    }

    public var size: CGSize
    public var items: [Item]
    public var blurRadius: Double
    public var brightness: Double
    /// A picture to draw the items on, in place of the plain road: the caller has drawn the road and the vehicles.
    public var backdrop: CGImage?

    public init(size: CGSize = CGSize(width: 1920, height: 1080), items: [Item], blurRadius: Double = 0, brightness: Double = 0) {
        self.size = size
        self.items = items
        self.blurRadius = blurRadius
        self.brightness = brightness
    }

    /// A front-facing quad of the given pixel width and aspect ratio centred at a normalized point.
    public static func frontal(center: CGPoint, pixelWidth: CGFloat, aspect: CGFloat = 2, in size: CGSize = CGSize(width: 1920, height: 1080)) -> Quad {
        let w = pixelWidth / size.width, h = pixelWidth / aspect / size.height
        return Quad(rect: CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h))
    }

    /// The same quad seen from the side: the right edge is shortened by `foreshortening` (0...1) and the width squeezed.
    public static func skewed(_ quad: Quad, foreshortening: CGFloat) -> Quad {
        var q = quad
        let h = quad.bottomRight.y - quad.topRight.y
        let w = quad.topRight.x - quad.topLeft.x
        q.topRight.y += h * foreshortening / 2
        q.bottomRight.y -= h * foreshortening / 2
        q.topRight.x -= w * foreshortening * 0.6
        q.bottomRight.x -= w * foreshortening * 0.6
        return q
    }

    public func render() -> CVPixelBuffer {
        let extent = CGRect(origin: .zero, size: size)
        var image = CIImage(cgImage: background())
        for item in items {
            let flat = CIImage(cgImage: Self.draw(item.kind))
            func v(_ p: CGPoint) -> CIVector { CIVector(x: p.x * size.width, y: (1 - p.y) * size.height) }
            let warped = flat.applyingFilter("CIPerspectiveTransform", parameters: [
                "inputTopLeft": v(item.quad.topLeft), "inputTopRight": v(item.quad.topRight),
                "inputBottomRight": v(item.quad.bottomRight), "inputBottomLeft": v(item.quad.bottomLeft),
            ])
            image = warped.composited(over: image)
        }
        if blurRadius > 0 {
            image = image.clampedToExtent().applyingGaussianBlur(sigma: blurRadius).cropped(to: extent)
        }
        if brightness != 0 {
            image = image.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: brightness])
        }
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &buffer)
        CIContext().render(image.cropped(to: extent), to: buffer!, bounds: extent, colorSpace: CGColorSpaceCreateDeviceRGB())
        return buffer!
    }

    private func background() -> CGImage {
        if let backdrop { return backdrop }
        let ctx = Self.context(size)
        ctx.setFillColor(CGColor(red: 0.45, green: 0.5, blue: 0.56, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.setFillColor(CGColor(red: 0.2, green: 0.21, blue: 0.23, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.62))
        // A dark vehicle body behind every item so plates have something to sit on.
        ctx.setFillColor(CGColor(red: 0.1, green: 0.11, blue: 0.14, alpha: 1))
        for item in items {
            if case .sign = item.kind { continue }
            let b = item.quad.boundingBox
            let r = CGRect(x: b.minX * size.width, y: (1 - b.maxY) * size.height, width: b.width * size.width, height: b.height * size.height)
            ctx.fill(r.insetBy(dx: -r.width * 0.9, dy: -r.height * 1.4))
        }
        return ctx.makeImage()!
    }

    private static func context(_ size: CGSize) -> CGContext {
        CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    /// One item drawn flat and head-on, for a caller that paints its own scene and has to put things in front of it.
    public static func picture(of kind: Item.Kind) -> CGImage { draw(kind) }

    private static func draw(_ kind: Item.Kind) -> CGImage {
        switch kind {
        case let .plate(text, stateName):
            let size = CGSize(width: 600, height: 300)
            let ctx = context(size)
            let rect = CGRect(origin: .zero, size: size)
            ctx.setFillColor(CGColor(red: 0.96, green: 0.96, blue: 0.94, alpha: 1))
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 18, cornerHeight: 18, transform: nil))
            ctx.fillPath()
            let ink = CGColor(red: 0.08, green: 0.12, blue: 0.3, alpha: 1)
            text_(ctx, text, in: CGRect(x: 20, y: 40, width: 560, height: 170), color: ink, font: "Helvetica-Bold")
            if let stateName {
                text_(ctx, stateName, in: CGRect(x: 150, y: 235, width: 300, height: 42), color: ink, font: "Helvetica")
            }
            return ctx.makeImage()!
        case let .sign(lines):
            let size = CGSize(width: 800, height: 400)
            let ctx = context(size)
            ctx.setFillColor(CGColor(red: 0.0, green: 0.42, blue: 0.25, alpha: 1))
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
            ctx.setLineWidth(10)
            ctx.stroke(CGRect(origin: .zero, size: size).insetBy(dx: 14, dy: 14))
            let rowHeight = (size.height - 80) / CGFloat(lines.count)
            for (i, line) in lines.enumerated() {
                let y = size.height - 40 - rowHeight * CGFloat(i + 1)
                text_(ctx, line, in: CGRect(x: 40, y: y + rowHeight * 0.1, width: size.width - 80, height: rowHeight * 0.8),
                      color: CGColor(gray: 1, alpha: 1), font: "Helvetica-Bold")
            }
            return ctx.makeImage()!
        case let .bodyText(text):
            let size = CGSize(width: 1200, height: 200)
            let ctx = context(size)
            text_(ctx, text, in: CGRect(x: 10, y: 20, width: 1180, height: 160), color: CGColor(gray: 0.95, alpha: 1), font: "Helvetica-Bold")
            return ctx.makeImage()!
        }
    }

    /// Draws one line as large as fits in `rect`, centred.
    private static func text_(_ ctx: CGContext, _ string: String, in rect: CGRect, color: CGColor, font name: String) {
        var fontSize = rect.height
        var line: CTLine
        var bounds: CGRect
        repeat {
            let font = CTFontCreateWithName(name as CFString, fontSize, nil)
            let attributed = NSAttributedString(string: string, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ])
            line = CTLineCreateWithAttributedString(attributed)
            bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            fontSize *= 0.95
        } while (bounds.width > rect.width || bounds.height > rect.height) && fontSize > 4
        ctx.textPosition = CGPoint(x: rect.midX - bounds.width / 2 - bounds.minX, y: rect.midY - bounds.height / 2 - bounds.minY)
        CTLineDraw(line, ctx)
    }
}
