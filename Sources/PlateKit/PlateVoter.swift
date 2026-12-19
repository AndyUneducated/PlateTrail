import RecognitionPipeline

/// A plate whose text several frames agreed on.
public struct ConfirmedPlate: Sendable, Equatable {
    public let text: String
    /// 0...1: how strongly the frames agreed, tempered by the text recognizer's own confidence.
    public let confidence: Double
    /// Where the plate was in the frame that settled it.
    public let quad: Quad
    /// How many single-frame readings went into the decision.
    public let readings: Int
}

/// Settles a plate's text by voting character by character across frames.
///
/// A single frame can read 8 as B or 1 as I. Nothing is corrected by rule; instead each position must be
/// read the same way by a clear majority of frames before the plate counts.
public struct PlateVoter: Aggregator {
    /// Readings of the winning length needed before a decision, unless told otherwise.
    public static let minimumReadings = 5
    /// Readings needed by this voter.
    public let minimumReadings: Int
    /// Share of readings that must agree at every character position.
    public static let minimumAgreement = 0.8
    /// The winning length must account for at least this share of all readings.
    public static let minimumLengthShare = 0.6
    /// Older readings are dropped beyond this many, so a bad start can be outvoted.
    public static let window = 30

    /// Of the readings that settle a plate, at least this many must be endorsed (see `PlateRead.endorsed`) and read
    /// exactly what is settled. 0 asks for none.
    public let minimumEndorsed: Int

    public private(set) var readings: [PlateRead] = []

    public init() {
        minimumReadings = Self.minimumReadings
        minimumEndorsed = 0
    }

    /// - Parameters:
    ///   - minimumReadings: how many agreeing frames settle a plate. Fewer records sooner; more is safer.
    ///   - minimumEndorsed: how many of them both readers must have agreed on.
    public init(minimumReadings: Int, minimumEndorsed: Int = 0) {
        self.minimumReadings = max(1, minimumReadings)
        self.minimumEndorsed = max(0, minimumEndorsed)
    }

    public mutating func add(_ reading: PlateRead) {
        readings.append(reading)
        if readings.count > Self.window { readings.removeFirst(readings.count - Self.window) }
    }

    public var progress: Double {
        guard let tally = tally() else { return 0 }
        let count = min(1, Double(tally.count) / Double(minimumReadings))
        let agreement = min(1, tally.weakest / Self.minimumAgreement)
        return count * agreement
    }

    public var result: ConfirmedPlate? {
        guard let tally = tally(), let last = readings.last,
              tally.count >= minimumReadings,
              tally.weakest >= Self.minimumAgreement,
              Double(tally.count) / Double(readings.count) >= Self.minimumLengthShare,
              readings.filter({ $0.endorsed && $0.text == tally.text }).count >= minimumEndorsed
        else { return nil }
        return ConfirmedPlate(text: tally.text, confidence: tally.mean * Double(tally.ocr), quad: last.quad, readings: readings.count)
    }

    /// The majority text among readings of the most common length, with the weakest and mean per-position agreement.
    private func tally() -> (text: String, count: Int, weakest: Double, mean: Double, ocr: Float)? {
        let byLength = Dictionary(grouping: readings, by: \.text.count)
        guard let group = byLength.max(by: { ($0.value.count, $0.key) < ($1.value.count, $1.key) })?.value, !group.isEmpty else { return nil }
        let texts = group.map { Array($0.text) }
        var text = "", weakest = 1.0, total = 0.0
        for position in 0..<texts[0].count {
            let counts = Dictionary(grouping: texts.map { $0[position] }, by: { $0 }).mapValues(\.count)
            // Ties go to the smaller character so the outcome does not depend on dictionary order.
            let winner = counts.max { ($0.value, $1.key) < ($1.value, $0.key) }!
            let share = Double(winner.value) / Double(texts.count)
            text.append(winner.key)
            weakest = min(weakest, share)
            total += share
        }
        let ocr = group.map(\.confidence).reduce(0, +) / Float(group.count)
        return (text, group.count, weakest, total / Double(texts[0].count), ocr)
    }
}
