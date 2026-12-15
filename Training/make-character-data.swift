// Draws made-up plates with every character's box known, to train the plate character reader.
// macOS only; run from the repository root:
//
//   xcrun swift Training/make-character-data.swift [training count] [validation count]
//
// Writes TestData/private/chars/dataset-train and dataset-validation, each with annotations.json in Create ML's format.
// Nothing here is a real plate: numbers are random and the designs are generic.
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
let trainingCount = arguments.count > 1 ? Int(arguments[1]) ?? 8000 : 8000
let validationCount = arguments.count > 2 ? Int(arguments[2]) ?? 500 : 500
let size = CGSize(width: 416, height: 208)
let root = URL(fileURLWithPath: "TestData/private/chars")

var generator = SystemRandomNumberGenerator()
func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &generator) < p }
func pick<T>(_ items: [T]) -> T { items[Int.random(in: 0..<items.count, using: &generator)] }
func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b, using: &generator) }

// Narrow, heavy faces stand in for the stamped lettering of real plates; a few ordinary ones widen the range.
let faces: [String] = [
    "DINCondensed-Bold", "DINAlternate-Bold", "ArialNarrow-Bold", "HelveticaNeue-CondensedBold", "HelveticaNeue-CondensedBlack",
    "AvenirNextCondensed-DemiBold", "AvenirNextCondensed-Bold", "AvenirNextCondensed-Heavy", "Futura-CondensedMedium",
    "Futura-CondensedExtraBold", "Impact", "Arial-BoldMT", "Helvetica-Bold", "GillSans-Bold", "Menlo-Bold", "Courier-Bold",
    "TrebuchetMS-Bold", "Verdana-Bold", "PTSans-NarrowBold", "AmericanTypewriter-CondensedBold", "Optima-Bold", "Tahoma-Bold",
    "AvenirNext-Bold", "SFCompactDisplay-Bold", "SFCompactRounded-Bold", "HelveticaNeue-Bold", "ArialRoundedMTBold",
].filter { name in (CTFontCopyPostScriptName(CTFontCreateWithName(name as CFString, 40, nil)) as String) == name }
let smallFaces = ["Helvetica-Bold", "Georgia-BoldItalic", "SnellRoundhand-Bold", "Arial-BoldMT", "TimesNewRomanPS-BoldMT", "Futura-Medium", "Zapfino"]
// Thin and wide characters are the ones a reader drops or splits, so they come up more often.
let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZIIWWMM"), digits = Array("012345678901234567891111")
let words = ["STATE", "COUNTY", "EXPLORE", "RIVERS", "MOUNTAIN", "VALLEY", "HERITAGE", "FREEDOM", "LAKES", "PRAIRIE", "COAST", "NORTHERN",
             "CENTENNIAL", "GARDEN", "WILDLIFE", "HARBOR", "WWW.EXAMPLE.GOV", "SUNRISE", "FOREST", "PIONEER", "LIBERTY", "Evergreen", "Golden"]

struct Mark { let label: String; let box: CGRect }

func colour(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
func randomColour(lightness: ClosedRange<CGFloat>) -> (CGColor, CGFloat) {
    let l = between(lightness.lowerBound, lightness.upperBound)
    let tint = chance(0.45) ? CGFloat(0) : between(0.05, 0.5)
    let hue = Int.random(in: 0..<3, using: &generator)
    var c: [CGFloat] = [l, l, l]
    for i in 0..<3 where i != hue { c[i] = max(0, min(1, l - tint * (l > 0.5 ? 1 : -0.6))) }
    return (colour(c[0], c[1], c[2]), 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2])
}

func serial() -> [Character?] {
    // nil is a gap: a space, a dash, a dot or a small emblem.
    let shapes = ["LLL-DDDD", "DLLLDDD", "LLL-DDD", "DDD-LLL", "LLDDDDD", "DDDD-LL", "LL-DDDDD", "DLL-DDDD", "LLLDDDD", "DDDLLL", "LLLL-DDD",
                  "DD-LDDDD", "LDD-DLL", "DDDDDD", "LLLLLL", "DLDLDLD", "LLDD-LL", "DDDD", "LLLLL", "DDD-DDDD", "LDDDDDDD", "XXXXXXX", "XXX-XXX", "XX-XXXX"]
    return pick(shapes).map { symbol -> Character? in
        switch symbol {
        case "L": return pick(letters)
        case "D": return pick(digits)
        case "X": return chance(0.5) ? pick(letters) : pick(digits)
        default: return nil
        }
    }
}

func line(_ text: String, face: String, size: CGFloat, colour: CGColor) -> CTLine {
    let font = CTFontCreateWithName(face as CFString, size, nil)
    let attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font,
                                                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour]
    return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
}

/// One made-up plate, drawn with y up; boxes come back with y down, in pixels.
func plate() -> (CGImage, [Mark]) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // What shows around the plate: bodywork, a bumper, a frame.
    let (around, _) = randomColour(lightness: 0.0...1.0)
    ctx.setFillColor(around); ctx.fill(CGRect(origin: .zero, size: size))

    let dark = chance(0.3)
    let (ground, groundLight) = randomColour(lightness: dark ? 0.02...0.3 : 0.6...1.0)
    var (ink, inkLight) = randomColour(lightness: dark ? 0.75...1.0 : 0.0...0.4)
    if abs(inkLight - groundLight) < 0.35 { ink = dark ? colour(1, 1, 1) : colour(0, 0, 0); inkLight = dark ? 1 : 0 }

    // The plate fills most of the picture, a little turned and sheared, as a flattened crop comes out.
    let shrink = chance(0.35) ? between(0.1, 0.22) : between(0, 0.09)
    let inset = CGSize(width: shrink * size.width, height: (shrink + between(0, 0.04)) * size.height)
    let body = CGRect(origin: .zero, size: size).insetBy(dx: inset.width, dy: inset.height)
        .offsetBy(dx: between(-6, 6), dy: between(-5, 5))
    var transform = CGAffineTransform(translationX: size.width / 2, y: size.height / 2)
    transform = transform.rotated(by: between(-0.06, 0.06))
    transform = CGAffineTransform(a: 1, b: 0, c: between(-0.08, 0.08), d: 1, tx: 0, ty: 0).concatenating(transform)
    transform = transform.translatedBy(x: -size.width / 2, y: -size.height / 2)

    ctx.saveGState(); ctx.concatenate(transform)
    let outline = CGPath(roundedRect: body, cornerWidth: 10, cornerHeight: 10, transform: nil)
    ctx.addPath(outline); ctx.clip()
    ctx.setFillColor(ground); ctx.fill(body)
    if chance(0.4) {   // a wash of colour, as on picture plates
        let (other, _) = randomColour(lightness: dark ? 0.05...0.35 : 0.55...1.0)
        let gradient = CGGradient(colorsSpace: space, colors: [ground, other] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: body.minX, y: body.maxY), end: CGPoint(x: chance(0.5) ? body.minX : body.maxX, y: body.minY), options: [])
    }
    if chance(0.3) {   // pale shapes behind the number
        for _ in 0..<Int.random(in: 1...3, using: &generator) {
            let (blob, _) = randomColour(lightness: dark ? 0.1...0.35 : 0.6...0.95)
            ctx.setFillColor(blob.copy(alpha: between(0.25, 0.7))!)
            let r = CGRect(x: between(body.minX, body.maxX - 60), y: between(body.minY, body.maxY - 40), width: between(40, 220), height: between(20, 90))
            chance(0.5) ? ctx.fillEllipse(in: r) : ctx.fill(r)
        }
    }

    // Small words above and below, which are not part of the number and are not marked.
    let top = chance(0.75), bottom = chance(0.6)
    let band = body.height * between(0.14, 0.2)
    for (shown, y) in [(top, body.maxY - band * 1.05), (bottom, body.minY + band * 0.22)] where shown {
        let text = chance(0.6) ? pick(words) : pick(words) + " " + pick(words)
        let small = line(text, face: pick(smallFaces), size: band * between(0.7, 1.0), colour: chance(0.7) ? ink : randomColour(lightness: 0.1...0.6).0)
        let width = CTLineGetTypographicBounds(small, nil, nil, nil)
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: body.midX - CGFloat(width) / 2 + between(-30, 30), y: y)
        CTLineDraw(small, ctx)
    }

    // The number itself, one character at a time so each box is known.
    let face = pick(faces), characters = serial()
    let room = CGRect(x: body.minX + body.width * between(0.03, 0.09), y: body.minY + (bottom ? band * 1.15 : body.height * between(0.08, 0.2)),
                      width: body.width * between(0.84, 0.94), height: 0)
    let ceiling = top ? body.maxY - band * 1.25 : body.maxY - body.height * between(0.08, 0.2)
    let height = (ceiling - room.minY) * between(0.55, 1.0)
    let probe = CTFontCreateWithName(face as CFString, 100, nil)
    let capHeight = CTFontGetCapHeight(probe) / 100
    let fontSize = height / capHeight
    let gap = fontSize * between(0.18, 0.4)
    let tracking = fontSize * between(0.0, 0.07)
    var advances: [CGFloat] = [], lines: [CTLine?] = []
    for character in characters {
        if let character {
            let l = line(String(character), face: face, size: fontSize, colour: ink)
            lines.append(l); advances.append(CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil)) + tracking)
        } else { lines.append(nil); advances.append(gap) }
    }
    let natural = advances.reduce(0, +)
    let squeeze = min(1, room.width / natural) * (natural < room.width * 0.8 ? between(1.0, min(1.25, room.width / natural)) : 1)
    var x = body.midX - natural * squeeze / 2
    let baseline = room.minY + (ceiling - room.minY - height) * between(0.2, 0.8)
    let emboss = chance(0.5) ? between(0.8, 2.2) : 0
    var marks: [Mark] = []
    for (index, l) in lines.enumerated() {
        defer { x += advances[index] * squeeze }
        guard let l, let character = characters[index] else {
            if chance(0.5) {   // a dash, a dot or a small emblem in the gap
                ctx.setFillColor(chance(0.7) ? ink : randomColour(lightness: 0.2...0.7).0)
                let w = advances[index] * squeeze
                let mid = CGPoint(x: x + w / 2, y: baseline + height * between(0.3, 0.55))
                switch Int.random(in: 0..<3, using: &generator) {
                case 0: ctx.fill(CGRect(x: mid.x - w * 0.3, y: mid.y - height * 0.035, width: w * 0.6, height: height * 0.07))
                case 1: ctx.fillEllipse(in: CGRect(x: mid.x - w * 0.18, y: mid.y - w * 0.18, width: w * 0.36, height: w * 0.36))
                default: ctx.fillEllipse(in: CGRect(x: mid.x - w * 0.4, y: mid.y - height * 0.22, width: w * 0.8, height: height * 0.44))
                }
            }
            continue
        }
        let place = CGAffineTransform(translationX: x, y: baseline).scaledBy(x: squeeze, y: 1)
        ctx.saveGState(); ctx.concatenate(place); ctx.textMatrix = .identity
        if emboss > 0 {   // the shadow a raised character casts
            let shade = line(String(character), face: face, size: fontSize, colour: (inkLight < 0.5 ? colour(1, 1, 1) : colour(0, 0, 0)).copy(alpha: 0.45)!)
            ctx.textPosition = CGPoint(x: emboss, y: -emboss); CTLineDraw(shade, ctx)
        }
        // Measured before drawing: drawing moves the text position on by the character's width.
        ctx.textPosition = .zero
        let bounds = CTLineGetImageBounds(l, ctx)
        CTLineDraw(l, ctx)
        ctx.restoreGState()
        let whole = place.concatenating(transform)
        let corners = [CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.minY), CGPoint(x: bounds.minX, y: bounds.maxY),
                       CGPoint(x: bounds.maxX, y: bounds.maxY)].map { $0.applying(whole) }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        let box = CGRect(x: xs.min()!, y: size.height - ys.max()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
            .insetBy(dx: -1.5, dy: -1.5).intersection(CGRect(origin: .zero, size: size))
        if box.width > 4, box.height > 8 { marks.append(Mark(label: String(character), box: box)) }
    }

    // Stickers, bolts, and a frame that may cover the edges.
    if chance(0.5) {
        for _ in 0..<Int.random(in: 1...2, using: &generator) {
            ctx.setFillColor(randomColour(lightness: 0.2...0.9).0)
            let w = between(22, 40)
            ctx.fill(CGRect(x: chance(0.5) ? body.minX + between(4, 14) : body.maxX - w - between(4, 14), y: chance(0.5) ? body.minY + between(3, 10) : body.maxY - w * 0.6 - between(3, 10), width: w, height: w * 0.6))
        }
    }
    if chance(0.6) {
        ctx.setFillColor(randomColour(lightness: 0.1...0.8).0)
        for bx in [body.minX + body.width * 0.2, body.maxX - body.width * 0.2] {
            for by in [body.maxY - 9, body.minY + 9] where chance(0.7) { ctx.fillEllipse(in: CGRect(x: bx - 4, y: by - 4, width: 8, height: 8)) }
        }
    }
    ctx.resetClip()
    if chance(0.55) {
        ctx.setStrokeColor(chance(0.6) ? ink : randomColour(lightness: 0.0...0.5).0); ctx.setLineWidth(between(1.5, 5))
        ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 3, dy: 3), cornerWidth: 8, cornerHeight: 8, transform: nil)); ctx.strokePath()
    }
    if chance(0.3) {   // a dealer's frame
        ctx.setStrokeColor(randomColour(lightness: 0.0...0.35).0); ctx.setLineWidth(between(10, 30))
        ctx.stroke(body.insetBy(dx: -4, dy: -4))
    }
    ctx.restoreGState()
    if chance(0.35) {   // uneven light
        let shade = CGGradient(colorsSpace: space, colors: [CGColor(gray: 0, alpha: between(0.1, 0.45)), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(shade, start: CGPoint(x: between(0, size.width), y: 0), end: CGPoint(x: between(0, size.width), y: size.height), options: [])
    }
    return (ctx.makeImage()!, marks)
}

let ciContext = CIContext()
/// What a camera and a moving car do to it: small, soft, smeared, noisy, squeezed.
func worn(_ image: CGImage) -> CGImage {
    var picture = CIImage(cgImage: image)
    let extent = picture.extent
    if chance(0.8) {   // seen small, then enlarged
        let scale = between(0.16, 0.8)
        picture = picture.transformed(by: CGAffineTransform(scaleX: scale, y: scale)).samplingLinear()
            .transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
    }
    if chance(0.5) { picture = picture.clampedToExtent().applyingGaussianBlur(sigma: Double(between(0.3, 2.2))).cropped(to: extent) }
    if chance(0.3) {
        picture = picture.clampedToExtent().applyingFilter("CIMotionBlur", parameters: ["inputRadius": between(2, 9), "inputAngle": between(0, .pi)]).cropped(to: extent)
    }
    picture = picture.applyingFilter("CIColorControls", parameters: ["inputBrightness": between(-0.22, 0.18), "inputContrast": between(0.6, 1.35), "inputSaturation": between(0.4, 1.3)])
    if chance(0.5) {
        let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!.transformed(by: CGAffineTransform(translationX: between(0, 500), y: between(0, 500)))
            .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: between(0.03, 0.14))]).cropped(to: extent)
        picture = noise.composited(over: picture)
    }
    return ciContext.createCGImage(picture, from: extent)!
}

func write(_ count: Int, to name: String) throws {
    let directory = root.appendingPathComponent(name)
    try? FileManager.default.removeItem(at: directory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var entries: [[String: Any]] = []
    for index in 0..<count {
        let (clean, marks) = plate()
        guard marks.count >= 4 else { continue }
        let file = String(format: "p%05d.jpg", index)
        let destination = CGImageDestinationCreateWithURL(directory.appendingPathComponent(file) as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, worn(clean), [kCGImageDestinationLossyCompressionQuality: between(0.35, 0.92)] as CFDictionary)
        CGImageDestinationFinalize(destination)
        entries.append(["image": file, "annotations": marks.map { mark in
            ["label": mark.label, "coordinates": ["x": mark.box.midX / size.width, "y": mark.box.midY / size.height,
                                                  "width": mark.box.width / size.width, "height": mark.box.height / size.height]]
        }])
    }
    try JSONSerialization.data(withJSONObject: entries).write(to: directory.appendingPathComponent("annotations.json"))
    print(name, entries.count, "plates")
}

print("faces:", faces.count)
try write(trainingCount, to: "dataset-train")
try write(validationCount, to: "dataset-validation")
