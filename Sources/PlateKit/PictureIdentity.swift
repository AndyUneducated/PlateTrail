import Foundation

/// Whether two readings are of the same plate, and whether a number belongs with a plate's pictures.
///
/// A followed region can slide from one plate onto another: plates side by side on a wall or in a car park, a cut in a
/// video, a plate hidden for a moment while its neighbour sits where it was. On the phone on 2026-12-20, of 28 plates
/// that flew in as a picture and then got their number from the live frames, 22 showed another plate in the picture
/// than the number. The pictures' own readings tell the plates apart: each kept picture is read once, and a sure reading
/// of another plate means the region is no longer the plate it was.
public enum PictureIdentity {
    /// A picture's reading this sure says which plate the picture shows.
    public static let sureConfidence: Float = 0.8

    /// How often a followed plate is read again to check that it is still the same plate, in seconds. The kept pictures
    /// alone do not do it: a picture is kept only when the plate has grown, and a neighbour of the same size never has.
    public static let lookInterval: TimeInterval = 0.4

    /// Same plate: at most one character apart, or two for numbers of six characters or more, or one end of the other
    /// (a plate half hidden behind a vehicle reads as part of its number). Readers drop, add or mistake a character or
    /// two on one plate; two different plates are almost never that close.
    public static func samePlate(_ a: String, _ b: String) -> Bool {
        let (short, long) = a.count <= b.count ? (a, b) : (b, a)
        if short.count >= 3, long.contains(short) { return true }
        // Two characters say little: the visible end of a longer number, or exactly themselves.
        if short.count < 3 { return short == long || (!short.isEmpty && long.count > 3 && (long.hasPrefix(short) || long.hasSuffix(short))) }
        let allowed = short.count >= 6 ? 2 : 1
        return editDistance(a, b, limit: allowed) <= allowed
    }

    /// Whether a reading of a settled plate's region shows it is now another plate: read surely, as a plate number, and
    /// not the same plate as `text`.
    public static func slid(_ reading: (text: String, confidence: Float)?, from text: String, config: PlateConfig) -> Bool {
        guard let reading, reading.confidence >= sureConfidence,
              let normalized = USPlateValidator.normalize(reading.text, config: config) else { return false }
        return !samePlate(normalized, text)
    }

    /// Levenshtein distance, stopping early once it is above `limit`.
    public static func editDistance(_ a: String, _ b: String, limit: Int = .max) -> Int {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > limit { return limit + 1 }
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var previous = Array(0...y.count), current = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            current[0] = i
            var best = current[0]
            for j in 1...y.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
                best = min(best, current[j])
            }
            if best > limit { return limit + 1 }
            swap(&previous, &current)
        }
        return previous[y.count]
    }
}

/// How a number stands against the pictures kept of a plate.
public enum PictureAgreement: String, Sendable, Equatable {
    /// A picture reads as this number, or within a character or two of it.
    case agrees
    /// A picture reads surely as another plate, and none as this one.
    case differs
    /// No picture is read surely enough to say.
    case unknown
}

/// When a plate left as a picture is the same as another entry of the trip: read so surely as one number that the picture
/// joins the plate already recorded with it, or the other picture that read the same. Two pictures of one plate side by
/// side in the list, or a picture beside the number it shows, were a fifth of the list on a wall of plates. (2026-12-20)
public enum PictureMerging {
    /// The least sure a picture's reading may be to name the plate it is joined to: higher than for telling plates apart,
    /// since joining makes the picture part of a plate.
    public static let joinConfidence: Float = 0.9

    /// The number the pictures name, when one of them reads that surely, as a plate number, the surest first; and no
    /// picture reads surely as another plate.
    public static func key(_ readings: [(text: String, confidence: Float)], minimum: Float = joinConfidence) -> String? {
        let sure = readings.filter { $0.confidence >= PictureIdentity.sureConfidence }.sorted { $0.confidence > $1.confidence }
        guard let best = sure.first, best.confidence >= minimum,
              sure.allSatisfy({ PictureIdentity.samePlate($0.text, best.text) }) else { return nil }
        return best.text
    }

    /// The least sure a picture's reading may be to join a plate already recorded with exactly that number: the number
    /// itself is settled, so this only says which plate the picture is of. On the phone a picture of 9UFY525 read at 0.83
    /// stayed beside the plate 9UFY525 in the list. (2026-12-20, evening)
    public static let joinRecordedConfidence: Float = 0.8

    /// The number a picture names for joining a plate already recorded (`joinRecordedConfidence`).
    public static func recordedKey(_ readings: [(text: String, confidence: Float)]) -> String? {
        key(readings, minimum: joinRecordedConfidence)
    }
}
