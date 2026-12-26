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
    /// Plates whose number was read.
    public var plateCount: Int
    /// Pictures of plates whose number has not been read. Not counted as plates.
    public var pictureCount: Int
    public var detector: String
}

/// A sighting as screens show it, safe to pass between actors.
public struct SightingSnapshot: Sendable, Equatable, Identifiable {
    public var id: UUID
    /// Empty when only a picture is kept.
    public var text: String
    public var firstSeenAt: Date
    public var lastSeenAt: Date
    public var count: Int
    public var confidence: Double
    public var coordinate: Coordinate?
    public var image: Data?
    /// The number was typed or corrected by a person.
    public var enteredByHand: Bool = false
    /// Postal code of the state named on the plate, when it was read.
    public var state: String?

    /// A picture of a plate whose number has not been read.
    public var isPictureOnly: Bool { text.isEmpty }
}

/// A plate found by searching across trips.
public struct PlateMatch: Sendable, Equatable, Identifiable {
    public var sighting: SightingSnapshot
    public var tripID: UUID
    public var tripStartedAt: Date
    public var id: UUID { sighting.id }
}

public enum RecordOutcome: Sendable, Equatable {
    /// First time this plate was seen in the trip.
    case added
    /// A picture's number was read and nothing else in the trip has that number: the picture is now a plate.
    case resolved
    /// A picture's number was read and the trip already has that plate: the picture was folded into it.
    case merged(into: UUID, count: Int)
    /// Seen before in this trip; its count is now this.
    case repeated(count: Int)
}

public enum StoreError: Error, Equatable {
    case noSuchTrip(UUID)
    case tripAlreadyEnded(UUID)
    case noSuchSighting(UUID)
    case alreadyHasText(UUID)
    /// The text is not something a plate could say: it must be 1 to 12 capital letters and digits.
    case notAPlateNumber(String)
}

/// All reading and writing of trips. Every change is saved before the call returns,
/// so a confirmed plate survives the app being killed a moment later.
@ModelActor
public actor PlateStore {
    public static func container(at url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: StoreSchemaV1.self)
        let configuration = url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: .none) }
            ?? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, migrationPlan: StoreMigrationPlan.self, configurations: configuration)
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
        try save()
        return trip.id
    }

    public func endTrip(_ id: UUID, at date: Date = .now) throws {
        let trip = try trip(id)
        guard trip.endedAt == nil else { throw StoreError.tripAlreadyEnded(id) }
        trip.endedAt = max(date, trip.startedAt)
        try save()
    }

    /// Ends trips left open by a crash or a kill. Each ends at its last sighting, or at its start if it has none.
    @discardableResult
    public func closeUnfinishedTrips() throws -> Int {
        let open = try modelContext.fetch(FetchDescriptor<Trip>(predicate: #Predicate { $0.endedAt == nil }))
        for trip in open {
            trip.endedAt = trip.sightings.map(\.lastSeenAt).max() ?? trip.startedAt
        }
        if !open.isEmpty { try save() }
        return open.count
    }

    /// Saves, or takes back what could not be saved. Left in place, an entry a full phone refused would be found by the
    /// next look for it, and saved, with every further try, once there is room again.
    func save() throws {
        do { try modelContext.save() } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// Records a confirmed plate. The first sighting keeps its time, place, confidence and picture for good.
    @discardableResult
    public func record(text: String, confidence: Double, image: Data?, coordinate: Coordinate?, in tripID: UUID, at date: Date = .now) throws -> RecordOutcome {
        let trip = try trip(tripID)
        guard trip.endedAt == nil else { throw StoreError.tripAlreadyEnded(tripID) }
        if let existing = trip.sightings.first(where: { $0.text == text }) {
            existing.count += 1
            existing.lastSeenAt = max(existing.lastSeenAt, date)
            try save()
            return .repeated(count: existing.count)
        }
        let sighting = Sighting(text: text, firstSeenAt: date, lastSeenAt: date, confidence: min(1, max(0, confidence)),
                                latitude: coordinate?.latitude, longitude: coordinate?.longitude,
                                horizontalAccuracy: coordinate?.horizontalAccuracy, image: image)
        modelContext.insert(sighting)
        sighting.trip = trip
        try save()
        return .added
    }

    /// Keeps a picture of a plate whose number could not be read in time. It is not a plate until `resolvePicture` gives it a number.
    @discardableResult
    public func addPicture(_ image: Data, coordinate: Coordinate?, in tripID: UUID, at date: Date = .now) throws -> UUID {
        let trip = try trip(tripID)
        guard trip.endedAt == nil else { throw StoreError.tripAlreadyEnded(tripID) }
        let sighting = Sighting(text: "", firstSeenAt: date, lastSeenAt: date, confidence: 0,
                                latitude: coordinate?.latitude, longitude: coordinate?.longitude,
                                horizontalAccuracy: coordinate?.horizontalAccuracy, image: image)
        modelContext.insert(sighting)
        sighting.trip = trip
        try save()
        return sighting.id
    }

    /// Keeps the other pictures of a plate that is still a picture, so that it can be read again later. Works after
    /// the trip has ended: the last pictures are known only once the plate has gone. Replaces what was kept before.
    public func keepPictures(_ images: [Data], for id: UUID) throws {
        let sighting = try sighting(id)
        guard sighting.text.isEmpty else { return }
        sighting.moreImages = images.isEmpty ? nil : try PropertyListEncoder().encode(images)
        try save()
    }

    /// Every picture kept of a sighting: the one shown, then the others. The one shown is usually among the others too;
    /// it is given once, or one good picture would pass for two that agree.
    public func pictures(of id: UUID) throws -> [Data] {
        let sighting = try sighting(id)
        let more = try sighting.moreImages.map { try PropertyListDecoder().decode([Data].self, from: $0) } ?? []
        guard let shown = sighting.image else { return more }
        return [shown] + more.filter { $0 != shown }
    }

    /// The pictures of a trip not read yet, oldest first, each with every picture kept of it.
    public func unreadPictureSets(in tripID: UUID) throws -> [(id: UUID, pictures: [Data])] {
        try trip(tripID).sightings.filter { $0.text.isEmpty }.sorted { $0.firstSeenAt < $1.firstSeenAt }.map { ($0.id, try pictures(of: $0.id)) }
    }

    /// Whether the trip already holds this plate.
    public func hasPlate(_ text: String, in tripID: UUID) throws -> Bool {
        try trip(tripID).sightings.contains { $0.text == text }
    }

    /// Folds one picture not read yet into another of the same plate: one entry, seen once more, keeping both pictures.
    public func mergePicture(_ id: UUID, into other: UUID) throws {
        guard id != other else { return }
        let picture = try sighting(id), into = try sighting(other)
        guard picture.text.isEmpty, into.text.isEmpty else { return }
        let kept = try pictures(of: other) + pictures(of: id)
        into.count += picture.count
        into.firstSeenAt = min(into.firstSeenAt, picture.firstSeenAt)
        into.lastSeenAt = max(into.lastSeenAt, picture.lastSeenAt)
        into.moreImages = kept.count > 1 ? try PropertyListEncoder().encode(Array(kept.dropFirst().prefix(8))) : nil
        modelContext.delete(picture)
        try save()
    }

    private func sighting(_ id: UUID) throws -> Sighting {
        var descriptor = FetchDescriptor<Sighting>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let sighting = try modelContext.fetch(descriptor).first else { throw StoreError.noSuchSighting(id) }
        return sighting
    }

    /// Gives a picture its number, once it has been read. This works after the trip has ended too.
    /// If the trip already holds that plate, the picture is folded into it: one plate, seen once more.
    @discardableResult
    public func resolvePicture(_ id: UUID, text: String, confidence: Double) throws -> RecordOutcome {
        var descriptor = FetchDescriptor<Sighting>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let picture = try modelContext.fetch(descriptor).first else { throw StoreError.noSuchSighting(id) }
        guard picture.text.isEmpty else { throw StoreError.alreadyHasText(id) }
        if let existing = picture.trip?.sightings.first(where: { $0.text == text }) {
            existing.count += 1
            existing.firstSeenAt = min(existing.firstSeenAt, picture.firstSeenAt)
            existing.lastSeenAt = max(existing.lastSeenAt, picture.lastSeenAt)
            let outcome = RecordOutcome.merged(into: existing.id, count: existing.count)
            modelContext.delete(picture)
            try save()
            return outcome
        }
        picture.text = text
        picture.confidence = min(1, max(0, confidence))
        picture.moreImages = nil
        try save()
        return .resolved
    }

    /// Replaces a sighting's picture: used when its number was read from a view of the plate that its first picture
    /// cannot be shown to match, so that the picture in the list is always of the plate with that number.
    public func replaceImage(of id: UUID, with image: Data) throws {
        var descriptor = FetchDescriptor<Sighting>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let sighting = try modelContext.fetch(descriptor).first else { throw StoreError.noSuchSighting(id) }
        sighting.image = image
        try save()
    }

    /// Folds a number that turned out to be a piece of another (a plate seen half hidden, then whole) into the whole one.
    /// The whole plate keeps the earlier first sighting, and the place that goes with it. Returns false if the trip
    /// does not hold both.
    @discardableResult
    public func absorb(_ piece: String, into whole: String, in tripID: UUID) throws -> Bool {
        let trip = try trip(tripID)
        guard piece != whole, let part = trip.sightings.first(where: { $0.text == piece }),
              let full = trip.sightings.first(where: { $0.text == whole }) else { return false }
        if part.firstSeenAt < full.firstSeenAt {
            full.firstSeenAt = part.firstSeenAt
            if part.latitude != nil {
                full.latitude = part.latitude; full.longitude = part.longitude; full.horizontalAccuracy = part.horizontalAccuracy
            }
        }
        full.lastSeenAt = max(full.lastSeenAt, part.lastSeenAt)
        modelContext.delete(part)
        try save()
        return true
    }

    /// Tidies what a person typed into a plate number: capitals, no spaces or dashes. Nil if nothing usable is left.
    public static func plateNumber(fromTyped text: String) -> String? {
        let cleaned = text.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard (1...12).contains(cleaned.count), cleaned.count == text.filter({ !" -·.".contains($0) }).count else { return nil }
        return cleaned
    }

    /// A person corrects a number, or types the number for a picture nothing could read.
    /// If the trip already holds that number, the two entries become one.
    @discardableResult
    public func correct(_ id: UUID, to typed: String) throws -> RecordOutcome {
        guard let text = Self.plateNumber(fromTyped: typed) else { throw StoreError.notAPlateNumber(typed) }
        var descriptor = FetchDescriptor<Sighting>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let sighting = try modelContext.fetch(descriptor).first else { throw StoreError.noSuchSighting(id) }
        if let existing = sighting.trip?.sightings.first(where: { $0.text == text && $0.id != id }) {
            existing.count = existing.count.addingReportingOverflow(max(1, sighting.count)).overflow ? Int.max : existing.count + max(1, sighting.count)
            existing.firstSeenAt = min(existing.firstSeenAt, sighting.firstSeenAt)
            existing.lastSeenAt = max(existing.lastSeenAt, sighting.lastSeenAt)
            let outcome = RecordOutcome.merged(into: existing.id, count: existing.count)
            modelContext.delete(sighting)
            try save()
            return outcome
        }
        sighting.text = text
        sighting.enteredByHand = true
        try save()
        return .resolved
    }

    /// Plates in any trip whose number contains what was typed, newest first. Spaces, dashes and case are ignored.
    public func search(_ typed: String, limit: Int = 200) throws -> [PlateMatch] {
        let query = typed.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard !query.isEmpty else { return [] }
        var descriptor = FetchDescriptor<Sighting>(predicate: #Predicate { $0.text.contains(query) },
                                                   sortBy: [SortDescriptor(\.firstSeenAt, order: .reverse)])
        descriptor.fetchLimit = limit
        return try modelContext.fetch(descriptor).compactMap { sighting in
            guard let trip = sighting.trip else { return nil }
            return PlateMatch(sighting: SightingSnapshot(id: sighting.id, text: sighting.text, firstSeenAt: sighting.firstSeenAt, lastSeenAt: sighting.lastSeenAt,
                                                         count: sighting.count, confidence: sighting.confidence, coordinate: Self.coordinate(sighting),
                                                         image: nil, enteredByHand: sighting.enteredByHand, state: sighting.state),
                              tripID: trip.id, tripStartedAt: trip.startedAt)
        }
    }

    /// The other trips in which this exact plate was recorded, newest first. Empty for a plate met for the first time.
    public func otherTrips(with text: String, excluding tripID: UUID) throws -> [TripSummary] {
        guard !text.isEmpty else { return [] }
        let matches = try modelContext.fetch(FetchDescriptor<Sighting>(predicate: #Predicate { $0.text == text }))
        var seen: Set<UUID> = []
        return matches.compactMap(\.trip).filter { $0.id != tripID && seen.insert($0.id).inserted }
            .sorted { $0.startedAt > $1.startedAt }
            .map { TripSummary(id: $0.id, startedAt: $0.startedAt, endedAt: $0.endedAt,
                               plateCount: $0.sightings.filter { !$0.text.isEmpty }.count,
                               pictureCount: $0.sightings.filter { $0.text.isEmpty }.count, detector: $0.detector) }
    }

    /// Every state named on a plate in any trip, with how many different plates carried it.
    public func statesCollected() throws -> [String: Int] {
        let sightings = try modelContext.fetch(FetchDescriptor<Sighting>(predicate: #Predicate { $0.state != nil }))
        var plates: [String: Set<String>] = [:]
        for sighting in sightings where !sighting.text.isEmpty { if let state = sighting.state { plates[state, default: []].insert(sighting.text) } }
        return plates.mapValues(\.count)
    }

    /// Notes which state a plate in a trip is from, once the name on it has been read. Returns false if the trip has no such plate.
    @discardableResult
    public func setState(_ state: String, forPlate text: String, in tripID: UUID) throws -> Bool {
        guard let sighting = try trip(tripID).sightings.first(where: { $0.text == text && !text.isEmpty }) else { return false }
        sighting.state = state
        try save()
        return true
    }

    public func deleteSighting(_ id: UUID) throws {
        var descriptor = FetchDescriptor<Sighting>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let sighting = try modelContext.fetch(descriptor).first else { throw StoreError.noSuchSighting(id) }
        modelContext.delete(sighting)
        try save()
    }

    /// Pictures in a trip that still have no number, oldest first.
    public func unreadPictures(in tripID: UUID) throws -> [SightingSnapshot] {
        try sightings(in: tripID).filter(\.isPictureOnly)
    }

    /// Plate texts already in a trip, for telling the pipeline what not to confirm again.
    public func texts(in tripID: UUID) throws -> Set<String> {
        Set(try trip(tripID).sightings.map(\.text).filter { !$0.isEmpty })
    }

    /// Newest first.
    public func trips() throws -> [TripSummary] {
        try modelContext.fetch(FetchDescriptor<Trip>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])).map {
            TripSummary(id: $0.id, startedAt: $0.startedAt, endedAt: $0.endedAt,
                        plateCount: $0.sightings.filter { !$0.text.isEmpty }.count,
                        pictureCount: $0.sightings.filter { $0.text.isEmpty }.count, detector: $0.detector)
        }
    }

    /// In the order the plates were first seen.
    public func sightings(in tripID: UUID, includingImages: Bool = true) throws -> [SightingSnapshot] {
        try trip(tripID).sightings.sorted { ($0.firstSeenAt, $0.text) < ($1.firstSeenAt, $1.text) }.map {
            SightingSnapshot(id: $0.id, text: $0.text, firstSeenAt: $0.firstSeenAt, lastSeenAt: $0.lastSeenAt, count: $0.count,
                             confidence: $0.confidence,
                             coordinate: Self.coordinate($0), image: includingImages ? $0.image : nil, enteredByHand: $0.enteredByHand, state: $0.state)
        }
    }

    public func deleteTrip(_ id: UUID) throws {
        modelContext.delete(try trip(id))
        try save()
    }

    public func deleteEverything() throws {
        for trip in try modelContext.fetch(FetchDescriptor<Trip>()) { modelContext.delete(trip) }
        try save()
    }

    static func coordinate(_ sighting: Sighting) -> Coordinate? {
        guard let latitude = sighting.latitude, let longitude = sighting.longitude else { return nil }
        return Coordinate(latitude: latitude, longitude: longitude, horizontalAccuracy: sighting.horizontalAccuracy ?? 0)
    }
}
