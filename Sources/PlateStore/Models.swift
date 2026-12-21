import Foundation
import SwiftData

/// One drive. Everything recorded between starting and ending recognition.
@Model
public final class Trip {
    @Attribute(.unique) public var id: UUID
    public var startedAt: Date
    /// Nil while the trip is running, or if the app died before it could be ended.
    public var endedAt: Date?
    /// Which detection method produced this trip's sightings, e.g. "model-v1".
    public var detector: String
    @Relationship(deleteRule: .cascade, inverse: \Sighting.trip) public var sightings: [Sighting] = []

    public init(id: UUID = UUID(), startedAt: Date, endedAt: Date? = nil, detector: String) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.detector = detector
    }
}

/// One plate within one trip. Seeing the same plate again updates this record rather than adding another.
@Model
public final class Sighting {
    public var id: UUID
    /// The plate number. Empty for a picture kept because the number could not be read yet.
    public var text: String
    public var firstSeenAt: Date
    public var lastSeenAt: Date
    public var count: Int
    /// 0...1, from the first confirmation.
    public var confidence: Double
    /// Where the phone was at the first confirmation. Nil without location permission or a fix.
    public var latitude: Double?
    public var longitude: Double?
    public var horizontalAccuracy: Double?
    /// Postal code of the US state named on the plate, e.g. "CA". Nil when it could not be read.
    public var state: String?
    /// True when a person typed or corrected the number, so it is theirs and not a reading.
    public var enteredByHand: Bool = false
    /// Small JPEG of the rectified plate.
    @Attribute(.externalStorage) public var image: Data?
    /// For a picture not read yet: the other pictures kept of the plate, JPEGs in a property list, so that they can be
    /// read again after the trip (`PlateStore.pictures(of:)`). Nil once the number is known, and for older pictures.
    @Attribute(.externalStorage) public var moreImages: Data?
    public var trip: Trip?

    public init(id: UUID = UUID(), text: String, firstSeenAt: Date, lastSeenAt: Date, count: Int = 1, confidence: Double,
                latitude: Double? = nil, longitude: Double? = nil, horizontalAccuracy: Double? = nil, image: Data? = nil) {
        self.id = id
        self.text = text
        self.firstSeenAt = firstSeenAt
        self.lastSeenAt = lastSeenAt
        self.count = count
        self.confidence = confidence
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
        self.image = image
    }
}
