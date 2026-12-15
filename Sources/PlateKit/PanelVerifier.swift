import CoreGraphics
import CoreImage
import CoreVideo
import RecognitionPipeline

/// Decides whether a line of text sits on a plate-shaped panel, and where that panel is.
///
/// A plate is a small panel of one background colour with the number across it. Starting from the text,
/// the verifier takes the colour just outside the text box as the background and grows a rectangle outward
/// for as long as the pixels keep that colour. Text on a wall, a truck side or a large sign never reaches
/// an edge, so it has no panel; text on a panel of the wrong shape is rejected by its proportions.
public struct PanelVerifier: Sendable {
    public struct Settings: Sendable, Codable, Equatable {
        /// How far the search extends beyond the text box, as multiples of the text's width and height.
        public var searchMarginX = 0.9
        public var searchMarginY = 2.6
        /// Text is scaled to this height in pixels before analysis.
        public var workingTextHeight = 24.0
        /// A pixel belongs to the panel when its colour is within this fraction of the text-to-background contrast.
        public var similarity = 0.42
        /// A row or column continues the panel when at least this share of it has the background colour.
        public var continuation = 0.62
        /// Minimum colour distance (0...441) between text and background.
        public var minimumContrast = 45.0
        public init() {}
    }

    public let settings: Settings
    private static let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: CGColorSpaceCreateDeviceRGB()])

    public init(settings: Settings = Settings()) {
        self.settings = settings
    }

    /// - Parameter text: the text line's box, normalized, top-left origin.
    /// - Returns: the panel's box in the same coordinates, or nil when the text is not on a bounded panel.
    public func panel(around text: CGRect, in buffer: CVPixelBuffer) -> CGRect? {
        if case let .panel(rect) = examine(text, in: buffer) { return rect }
        return nil
    }

    public enum Outcome: Sendable, Equatable {
        case panel(CGRect)
        case tooSmall, lowContrast(Double), unbounded(left: Bool, top: Bool, right: Bool, bottom: Bool)
    }

    /// The same decision as `panel(around:in:)`, with the reason when there is no panel.
    public func examine(_ text: CGRect, in buffer: CVPixelBuffer) -> Outcome {
        let frameWidth = CGFloat(CVPixelBufferGetWidth(buffer)), frameHeight = CGFloat(CVPixelBufferGetHeight(buffer))
        let textPx = CGRect(x: text.minX * frameWidth, y: text.minY * frameHeight, width: text.width * frameWidth, height: text.height * frameHeight)
        guard textPx.height >= 6, textPx.width >= 12 else { return .tooSmall }
        let windowPx = textPx.insetBy(dx: -textPx.width * settings.searchMarginX, dy: -textPx.height * settings.searchMarginY)
            .intersection(CGRect(x: 0, y: 0, width: frameWidth, height: frameHeight)).integral
        let scale = settings.workingTextHeight / textPx.height
        let width = Int((windowPx.width * scale).rounded()), height = Int((windowPx.height * scale).rounded())
        guard width >= 16, height >= 16, width <= 2000, height <= 2000 else { return .tooSmall }

        // Render the search window, top row first.
        let ciRect = CGRect(x: windowPx.minX, y: frameHeight - windowPx.maxY, width: windowPx.width, height: windowPx.height)
        let image = CIImage(cvPixelBuffer: buffer).cropped(to: ciRect)
            .transformed(by: CGAffineTransform(translationX: -ciRect.minX, y: -ciRect.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(width) / ciRect.width, y: CGFloat(height) / ciRect.height))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { raw in
            Self.context.render(image, toBitmap: raw.baseAddress!, rowBytes: width * 4, bounds: CGRect(x: 0, y: 0, width: width, height: height),
                                format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        }
        // The bitmap's first row is the top of the image.
        func pixel(_ x: Int, _ y: Int) -> (Double, Double, Double) {
            let i = (y * width + x) * 4
            return (Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2]))
        }

        // The text box inside the window.
        var x0 = Int(((textPx.minX - windowPx.minX) * scale).rounded(.down)), x1 = Int(((textPx.maxX - windowPx.minX) * scale).rounded(.up)) - 1
        var y0 = Int(((textPx.minY - windowPx.minY) * scale).rounded(.down)), y1 = Int(((textPx.maxY - windowPx.minY) * scale).rounded(.up)) - 1
        x0 = max(1, x0); y0 = max(1, y0); x1 = min(width - 2, x1); y1 = min(height - 2, y1)
        guard x1 - x0 >= 8, y1 - y0 >= 4 else { return .tooSmall }

        // Background: the median colour of the ring just outside the text box.
        var ring: [(Double, Double, Double)] = []
        for x in x0...x1 { ring.append(pixel(x, y0 - 1)); ring.append(pixel(x, y1 + 1)) }
        for y in y0...y1 { ring.append(pixel(x0 - 1, y)); ring.append(pixel(x1 + 1, y)) }
        func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
        let background = (median(ring.map(\.0)), median(ring.map(\.1)), median(ring.map(\.2)))
        func distance(_ p: (Double, Double, Double)) -> Double {
            let dr = p.0 - background.0, dg = p.1 - background.1, db = p.2 - background.2
            return (dr * dr + dg * dg + db * db).squareRoot()
        }

        // Contrast: how far the text's own pixels are from the background.
        var inside: [Double] = []
        for y in y0...y1 { for x in x0...x1 { inside.append(distance(pixel(x, y))) } }
        inside.sort()
        let contrast = inside[Int(Double(inside.count) * 0.92)]
        guard contrast >= settings.minimumContrast else { return .lowContrast(contrast) }
        let threshold = contrast * settings.similarity
        func isPanel(_ x: Int, _ y: Int) -> Bool { distance(pixel(x, y)) <= threshold }

        // Grow each side while the next row or column still has the background colour.
        var left = x0, right = x1, top = y0, bottom = y1
        var moved = true
        while moved {
            moved = false
            if left > 0, share(of: (top...bottom).map { isPanel(left - 1, $0) }) >= settings.continuation { left -= 1; moved = true }
            if right < width - 1, share(of: (top...bottom).map { isPanel(right + 1, $0) }) >= settings.continuation { right += 1; moved = true }
            if top > 0, share(of: (left...right).map { isPanel($0, top - 1) }) >= settings.continuation { top -= 1; moved = true }
            if bottom < height - 1, share(of: (left...right).map { isPanel($0, bottom + 1) }) >= settings.continuation { bottom += 1; moved = true }
        }
        // A panel has an edge on every side. Reaching the search window means the surface just goes on.
        guard left > 0, top > 0, right < width - 1, bottom < height - 1 else {
            return .unbounded(left: left == 0, top: top == 0, right: right == width - 1, bottom: bottom == height - 1)
        }

        let panelPx = CGRect(x: windowPx.minX + CGFloat(left) / scale, y: windowPx.minY + CGFloat(top) / scale,
                             width: CGFloat(right - left + 1) / scale, height: CGFloat(bottom - top + 1) / scale)
        return .panel(CGRect(x: panelPx.minX / frameWidth, y: panelPx.minY / frameHeight, width: panelPx.width / frameWidth, height: panelPx.height / frameHeight))
    }

    private func share(of flags: [Bool]) -> Double {
        Double(flags.filter { $0 }.count) / Double(flags.count)
    }
}
