// Draws the app icon (direction A: the lock-on brackets around a plate) at 1024 px in three appearances.
//   xcrun swift Scripts/make-icon.swift App/PlateTrail/Assets.xcassets/AppIcon.appiconset
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// - Parameters: background nil leaves the canvas transparent, as the dark and tinted appearances require.
func draw(background: UInt32?, chip: UInt32, text: UInt32, brackets: UInt32, to url: URL) {
    let side = 1024
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let unit = CGFloat(side) / 120   // the sketch was drawn on a 120-point grid, y pointing down
    func y(_ value: CGFloat) -> CGFloat { CGFloat(side) - value * unit }
    if let background {
        context.setFillColor(color(background))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    }
    // The plate.
    let plate = CGRect(x: 30 * unit, y: y(76), width: 60 * unit, height: 32 * unit)
    context.addPath(CGPath(roundedRect: plate, cornerWidth: 5 * unit, cornerHeight: 5 * unit, transform: nil))
    context.setFillColor(color(chip))
    context.fillPath()
    // Its number.
    let font = CTFontCreateWithName("Menlo-Bold" as CFString, 17.5 * unit, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "7ABC", attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(text),
    ]))
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    context.textPosition = CGPoint(x: plate.midX - bounds.width / 2 - bounds.minX, y: plate.midY - bounds.height / 2 - bounds.minY)
    CTLineDraw(line, context)
    // The four brackets closing in on it.
    context.setStrokeColor(color(brackets))
    context.setLineWidth(5 * unit)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    for points in [[(22, 50), (22, 36), (40, 36)], [(80, 36), (98, 36), (98, 50)], [(98, 70), (98, 84), (80, 84)], [(40, 84), (22, 84), (22, 70)]] as [[(CGFloat, CGFloat)]] {
        context.move(to: CGPoint(x: points[0].0 * unit, y: y(points[0].1)))
        for point in points.dropFirst() { context.addLine(to: CGPoint(x: point.0 * unit, y: y(point.1))) }
        context.strokePath()
    }
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
}

let directory = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
draw(background: 0x0E0D0B, chip: 0x1D1A14, text: 0xF4EDE0, brackets: 0xFFB000, to: directory.appendingPathComponent("icon.png"))
draw(background: nil, chip: 0x2A251B, text: 0xF4EDE0, brackets: 0xFFB000, to: directory.appendingPathComponent("icon-dark.png"))
draw(background: nil, chip: 0x3A3A3A, text: 0xFFFFFF, brackets: 0xFFFFFF, to: directory.appendingPathComponent("icon-tinted.png"))
print("wrote icons to \(directory.path)")
