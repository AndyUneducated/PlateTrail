import Foundation
import ImageIO
import SwiftData

/// The `.platetrail` file: one JSON document holding one or more trips, plate pictures included.
public struct TripArchive: Codable, Sendable, Equatable {
    /// Version 2 added picture-only entries: a sighting with an empty text and an image. Version 3 added the other
    /// pictures kept of such an entry; a file without any is still written as version 2, which older apps can read.
    public static let currentFormatVersion = 3
    public static let fileExtension = "platetrail"
    /// Files larger than this are refused before being parsed.
    public static let maximumFileSize = 200 * 1024 * 1024
    public static let maximumSightingsPerTrip = 50_000
    public static let maximumImageSize = 512 * 1024
    public static let maximumMoreImages = 16

    public struct ArchivedTrip: Codable, Sendable, Equatable {
        public var id: UUID
        public var startedAt: Date
        public var endedAt: Date?
        public var detector: String
        public var sightings: [ArchivedSighting]
    }

    public struct ArchivedSighting: Codable, Sendable, Equatable {
        public var text: String
        public var firstSeenAt: Date
        public var lastSeenAt: Date
        public var count: Int
        public var confidence: Double
        public var latitude: Double?
        public var longitude: Double?
        public var horizontalAccuracy: Double?
        /// JPEG; JSON coding stores it as Base64.
        public var image: Data?
        /// For an entry not read yet: the other pictures kept of the plate, so that it can be read again. Absent before version 3.
        public var moreImages: [Data]?
        /// True when a person typed or corrected the number. Absent in older files.
        public var enteredByHand: Bool?
        /// Postal code of the state named on the plate. Absent in older files and when not read.
        public var state: String?
    }

    public var formatVersion: Int
    public var exportedAt: Date
    public var trips: [ArchivedTrip]

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case tooLarge(bytes: Int)
        case notAnArchive
        case newerFormat(Int)
        case invalid(String)

        public var description: String {
            switch self {
            case let .tooLarge(bytes): "Too large for one file (\(bytes / 1_048_576) MB)."
            case .notAnArchive: "This is not a PlateTrail file."
            case let .newerFormat(version): "This file was made by a newer version of PlateTrail (format \(version))."
            case let .invalid(reason): "The file is damaged: \(reason)."
            }
        }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// Parses and checks an archive. A file from anywhere is untrusted: every field is validated.
    public static func decode(_ data: Data) throws -> TripArchive {
        guard data.count <= maximumFileSize else { throw Failure.tooLarge(bytes: data.count) }
        struct Header: Decodable { var formatVersion: Int }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let header = try? decoder.decode(Header.self, from: data) else { throw Failure.notAnArchive }
        guard header.formatVersion >= 1 else { throw Failure.invalid("format version \(header.formatVersion)") }
        guard header.formatVersion <= currentFormatVersion else { throw Failure.newerFormat(header.formatVersion) }
        let archive: TripArchive
        do {
            archive = try decoder.decode(TripArchive.self, from: data)
        } catch {
            throw Failure.invalid("a required field is missing or has the wrong type")
        }
        try archive.validate()
        return archive
    }

    func validate() throws {
        guard Set(trips.map(\.id)).count == trips.count else { throw Failure.invalid("two trips share an identifier") }
        for trip in trips {
            if let end = trip.endedAt, end < trip.startedAt { throw Failure.invalid("a trip ends before it starts") }
            guard trip.detector.count <= 64 else { throw Failure.invalid("a detector name is too long") }
            guard trip.sightings.count <= Self.maximumSightingsPerTrip else { throw Failure.invalid("a trip has too many plates") }
            let texts = trip.sightings.map(\.text).filter { !$0.isEmpty }
            guard Set(texts).count == texts.count else { throw Failure.invalid("a plate appears twice in one trip") }
            for sighting in trip.sightings {
                let text = sighting.text
                if text.isEmpty {
                    // A picture kept because its number could not be read.
                    guard formatVersion >= 2, sighting.image != nil else { throw Failure.invalid("a plate has neither a number nor a picture") }
                } else {
                    guard text.count <= 12, text.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else {
                        throw Failure.invalid("a plate text is not letters and digits")
                    }
                }
                guard (1...1_000_000).contains(sighting.count), sighting.lastSeenAt >= sighting.firstSeenAt else { throw Failure.invalid("a plate's count or times are impossible") }
                guard (0...1).contains(sighting.confidence) else { throw Failure.invalid("a confidence is outside 0 to 1") }
                guard (sighting.latitude == nil) == (sighting.longitude == nil) else { throw Failure.invalid("a location has only one coordinate") }
                if let latitude = sighting.latitude, let longitude = sighting.longitude {
                    guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { throw Failure.invalid("a location is off the map") }
                }
                if let accuracy = sighting.horizontalAccuracy, !(accuracy >= 0 && accuracy.isFinite) { throw Failure.invalid("a location accuracy is impossible") }
                if let state = sighting.state {
                    guard !text.isEmpty else { throw Failure.invalid("a picture without a number has a state") }
                    guard state.count == 2, state.allSatisfy({ $0.isASCII && $0.isUppercase }) else { throw Failure.invalid("a state code is not two capital letters") }
                }
                guard (sighting.moreImages?.count ?? 0) <= Self.maximumMoreImages else { throw Failure.invalid("a plate has too many pictures") }
                for image in [sighting.image].compactMap({ $0 }) + (sighting.moreImages ?? []) {
                    guard image.count <= Self.maximumImageSize else { throw Failure.invalid("a plate picture is too large") }
                    guard image.starts(with: [0xFF, 0xD8]) else { throw Failure.invalid("a plate picture is not a JPEG") }
                    // A small file can still unpack into an enormous picture; a plate crop is never large.
                    guard let source = CGImageSourceCreateWithData(image as CFData, nil),
                          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                          let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
                          (1...2048).contains(width), (1...2048).contains(height) else { throw Failure.invalid("a plate picture has impossible dimensions") }
                }
            }
        }
    }
}

public struct ImportSummary: Sendable, Equatable {
    public var imported: Int
    /// Trips already present, left untouched.
    public var skipped: Int
}

extension TripArchive {
    /// The same trips with only the shown picture of each plate not read.
    public func withoutMoreImages() -> TripArchive {
        var slim = self
        slim.formatVersion = min(formatVersion, 2)
        for trip in slim.trips.indices {
            for sighting in slim.trips[trip].sightings.indices { slim.trips[trip].sightings[sighting].moreImages = nil }
        }
        return slim
    }
}

extension PlateStore {
    /// The kept pictures of an entry besides the one it shows.
    private static func others(_ sighting: Sighting) throws -> [Data]? {
        guard let more = sighting.moreImages else { return nil }
        let others = try PropertyListDecoder().decode([Data].self, from: more).filter { $0 != sighting.image }
        return others.isEmpty ? nil : others
    }

    /// Exports the given trips, or all of them.
    public func export(_ ids: [UUID]? = nil, at date: Date = .now) throws -> TripArchive {
        var trips = try modelContext.fetch(FetchDescriptor<Trip>(sortBy: [SortDescriptor(\.startedAt)]))
        if let ids {
            let wanted = Set(ids)
            trips = trips.filter { wanted.contains($0.id) }
            if let missing = wanted.subtracting(trips.map(\.id)).first { throw StoreError.noSuchTrip(missing) }
        }
        let hasMore = try trips.contains { try $0.sightings.contains { try $0.text.isEmpty && Self.others($0) != nil } }
        return try TripArchive(formatVersion: hasMore ? TripArchive.currentFormatVersion : 2, exportedAt: date, trips: trips.map { trip in
            try TripArchive.ArchivedTrip(id: trip.id, startedAt: trip.startedAt, endedAt: trip.endedAt, detector: trip.detector,
                                     sightings: trip.sightings.sorted { ($0.firstSeenAt, $0.text) < ($1.firstSeenAt, $1.text) }.map {
                try TripArchive.ArchivedSighting(text: $0.text, firstSeenAt: $0.firstSeenAt, lastSeenAt: $0.lastSeenAt, count: $0.count,
                                             confidence: $0.confidence, latitude: $0.latitude, longitude: $0.longitude,
                                             horizontalAccuracy: $0.horizontalAccuracy, image: $0.image,
                                             moreImages: $0.text.isEmpty ? Self.others($0) : nil, enteredByHand: $0.enteredByHand ? true : nil, state: $0.state)
            })
        })
    }

    /// Adds the archive's trips. A trip whose identifier is already here is skipped, never overwritten.
    /// An imported trip that was still open is closed, since nothing is recording into it.
    @discardableResult
    public func importArchive(_ archive: TripArchive) throws -> ImportSummary {
        try archive.validate()
        let existing = Set(try modelContext.fetch(FetchDescriptor<Trip>()).map(\.id))
        var summary = ImportSummary(imported: 0, skipped: 0)
        for archived in archive.trips {
            guard !existing.contains(archived.id) else { summary.skipped += 1; continue }
            let end = archived.endedAt ?? archived.sightings.map(\.lastSeenAt).max() ?? archived.startedAt
            let trip = Trip(id: archived.id, startedAt: archived.startedAt, endedAt: end, detector: archived.detector)
            modelContext.insert(trip)
            for item in archived.sightings {
                let sighting = Sighting(text: item.text, firstSeenAt: item.firstSeenAt, lastSeenAt: item.lastSeenAt, count: item.count,
                                        confidence: item.confidence, latitude: item.latitude, longitude: item.longitude,
                                        horizontalAccuracy: item.horizontalAccuracy, image: item.image)
                sighting.enteredByHand = item.enteredByHand ?? false
                sighting.state = item.state
                if item.text.isEmpty, let more = item.moreImages, !more.isEmpty { sighting.moreImages = try PropertyListEncoder().encode(more) }
                modelContext.insert(sighting)
                sighting.trip = trip
            }
            summary.imported += 1
        }
        try save()
        return summary
    }
}
