import Foundation
import SwiftData

public struct Coordinate: Sendable, Equatable, Codable {
    public var latitude: Double
    public var longitude: Double
    public var horizontalAccuracy: Double

    public init(latitude: Double, longitude: Double, horizontalAccuracy: Double) {
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
    }
}

/// A trip as lists show it, safe to pass between actors.
public struct TripSummary: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var startedAt: Date
    public var endedAt: Date?
    public var plateCount: Int
    public var detector: String
}

/// A sighting as screens show it, safe to pass between actors.
public struct SightingSnapshot: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var text: String
    public var firstSeenAt: Date
    public var lastSeenAt: Date
    public var count: Int
    public var confidence: Double
    public var coordinate: Coordinate?
    public var image: Data?
}

public enum RecordOutcome: Sendable, Equatable {
    /// First time this plate was seen in the trip.
    case added
    /// Seen before in this trip; its count is now this.
    case repeated(count: Int)
}

public enum StoreError: Error, Equatable {
    case noSuchTrip(UUID)
    case tripAlreadyEnded(UUID)
}

/// All reading and writing of trips. Every change is saved before the call returns,
/// so a confirmed plate survives the app being killed a moment later.
@ModelActor
public actor PlateStore {
    public static func container(at url: URL? = nil) throws -> ModelContainer {
        let schema = Schema([Trip.self, Sighting.self])
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    private func trip(_ id: UUID) throws -> Trip {
        var descriptor = FetchDescriptor<Trip>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let trip = try modelContext.fetch(descriptor).first else { throw StoreError.noSuchTrip(id) }
        return trip
    }

    @discardableResult
    public func startTrip(detector: String, at date: Date = .now) throws -> UUID {
        let trip = Trip(startedAt: date, detector: detector)
        modelContext.insert(trip)
        try modelContext.save()
        return trip.id
    }

    public func endTrip(_ id: UUID, at date: Date = .now) throws {
        let trip = try trip(id)
        guard trip.endedAt == nil else { throw StoreError.tripAlreadyEnded(id) }
        trip.endedAt = max(date, trip.startedAt)
        try modelContext.save()
    }

    /// Ends trips left open by a crash or a kill. Each ends at its last sighting, or at its start if it has none.
    @discardableResult
    public func closeUnfinishedTrips() throws -> Int {
        let open = try modelContext.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.endedAt == nil }))
        for trip in open {
            trip.endedAt = trip.sightings.map(\.lastSeenAt).max() ?? trip.startedAt
        }
        if !open.isEmpty { try modelContext.save() }
        return open.count
    }

    /// Records a confirmed plate. The first sighting keeps its time, place, confidence and picture for good.
    @discardableResult
    public func record(text: String, confidence: Double, image: Data?, coordinate: Coordinate?, in tripID: UUID, at date: Date = .now) throws -> RecordOutcome {
        let trip = try trip(tripID)
        guard trip.endedAt == nil else { throw StoreError.tripAlreadyEnded(tripID) }
        if let existing = trip.sightings.first(where: { $0.text == text }) {
            existing.count += 1
            existing.lastSeenAt = max(existing.lastSeenAt, date)
            try modelContext.save()
            return .repeated(count: existing.count)
        }
        let sighting = Sighting(text: text, firstSeenAt: date, lastSeenAt: date, confidence: min(1, max(0, confidence)),
                                latitude: coordinate?.latitude, longitude: coordinate?.longitude,
                                horizontalAccuracy: coordinate?.horizontalAccuracy, image: image)
        modelContext.insert(sighting)
        sighting.trip = trip
        try modelContext.save()
        return .added
    }

    /// Plate texts already in a trip, for telling the pipeline what not to confirm again.
    public func texts(in tripID: UUID) throws -> Set<String> {
        Set(try trip(tripID).sightings.map(\.text))
    }

    /// Newest first.
    public func trips() throws -> [TripSummary] {
        try modelContext.fetch(FetchDescriptor<Trip>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])).map {
            TripSummary(id: $0.id, startedAt: $0.startedAt, endedAt: $0.endedAt, plateCount: $0.sightings.count, detector: $0.detector)
        }
    }

    /// In the order the plates were first seen.
    public func sightings(in tripID: UUID, includingImages: Bool = true) throws -> [SightingSnapshot] {
        try trip(tripID).sightings.sorted { ($0.firstSeenAt, $0.text) < ($1.firstSeenAt, $1.text) }.map {
            SightingSnapshot(id: $0.id, text: $0.text, firstSeenAt: $0.firstSeenAt, lastSeenAt: $0.lastSeenAt, count: $0.count,
                             confidence: $0.confidence,
                             coordinate: Self.coordinate($0), image: includingImages ? $0.image : nil)
        }
    }

    public func deleteTrip(_ id: UUID) throws {
        modelContext.delete(try trip(id))
        try modelContext.save()
    }

    public func deleteEverything() throws {
        for trip in try modelContext.fetch(FetchDescriptor<Trip>()) { modelContext.delete(trip) }
        try modelContext.save()
    }

    static func coordinate(_ sighting: Sighting) -> Coordinate? {
        guard let latitude = sighting.latitude, let longitude = sighting.longitude else { return nil }
        return Coordinate(latitude: latitude, longitude: longitude, horizontalAccuracy: sighting.horizontalAccuracy ?? 0)
    }
}
