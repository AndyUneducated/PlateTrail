import CoreGraphics
import RecognitionPipeline
import Vision

/// Finds plates by looking for text first, then checking that the text sits on a plate-shaped panel.
/// System text detection plus image analysis; no trained model.
public struct TextFirstRegionDetector: RegionDetector {
    public static let identifier = "text-first-v1"
    private let config: PlateConfig
    private let verifier: PanelVerifier
    private let textDetector: TiledRegionDetector<TextLineDetector>

    public init(config: PlateConfig = .initial, tileSize: CGSize = CGSize(width: 1280, height: 720),
                regionOfInterest: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), verifier: PanelVerifier = PanelVerifier()) {
        self.config = config
        self.verifier = verifier
        self.textDetector = TiledRegionDetector(base: TextLineDetector(), tileSize: tileSize, regionOfInterest: regionOfInterest)
    }

    public func detect(in frame: Frame) async throws -> [Region] {
        let size = frame.size
        var regions: [Region] = []
        for line in try await textDetector.detect(in: frame) {
            let box = line.quad.boundingBox
            // A plate number is one short line: a few characters wide, not a sentence.
            let shape = (box.width * size.width) / (box.height * size.height)
            guard shape >= 1.6, shape <= 9, box.height * size.height >= 8 else { continue }
            guard let panel = verifier.panel(around: box, in: frame.pixelBuffer) else { continue }
            let quad = Quad(rect: panel)
            guard config.aspectRatioRange.contains(Double(quad.aspectRatio(imageSize: size))),
                  Double(quad.area(imageSize: size)) >= config.minimumRegionPixelArea,
                  !regions.contains(where: { $0.quad.boundingBoxIoU(quad) > 0.5 })
            else { continue }
            regions.append(Region(quad: quad, confidence: line.confidence))
        }
        return regions
    }
}

/// Boxes of text lines from the fast system text detector.
public struct TextLineDetector: RegionDetector {
    public init() {}

    public func detect(in frame: Frame) async throws -> [Region] {
        var request = DetectTextRectanglesRequest()
        request.reportCharacterBoxes = false
        return try await request.perform(on: frame.pixelBuffer).map {
            let box = $0.boundingBox.cgRect
            return Region(quad: Quad(rect: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)), confidence: $0.confidence)
        }
    }
}
