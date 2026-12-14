/// Every tunable threshold of the plate profile in one place.
public struct PlateConfig: Sendable, Codable, Equatable {
    /// Accepted width / height of a detected region, after measuring in pixels.
    public var aspectRatioRange: ClosedRange<Double>
    /// Regions smaller than this many pixels are too small to read reliably.
    public var minimumRegionPixelArea: Double
    /// The main text line must be at least this fraction of the region's height.
    public var minimumTextHeightRatio: Double
    /// Accepted number of characters after separators are removed.
    public var lengthRange: ClosedRange<Int>
    /// Height in pixels of the rectified crop handed to text recognition.
    public var cropHeight: Int
    /// Minimum confidence of the text recognizer for a single-frame read.
    public var minimumTextConfidence: Float

    public init(
        aspectRatioRange: ClosedRange<Double>,
        minimumRegionPixelArea: Double,
        minimumTextHeightRatio: Double,
        lengthRange: ClosedRange<Int>,
        cropHeight: Int,
        minimumTextConfidence: Float
    ) {
        self.aspectRatioRange = aspectRatioRange
        self.minimumRegionPixelArea = minimumRegionPixelArea
        self.minimumTextHeightRatio = minimumTextHeightRatio
        self.lengthRange = lengthRange
        self.cropHeight = cropHeight
        self.minimumTextConfidence = minimumTextConfidence
    }

    public static let initial = PlateConfig(
        aspectRatioRange: 1.6...2.4,
        minimumRegionPixelArea: 1200,
        minimumTextHeightRatio: 0.30,
        lengthRange: 2...8,
        cropHeight: 160,
        minimumTextConfidence: 0.3
    )
}
