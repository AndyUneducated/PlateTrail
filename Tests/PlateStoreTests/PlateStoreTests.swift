import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
@testable import PlateStore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
/// A real, tiny JPEG: imports check that a picture's dimensions are sane, so a few stand-in bytes will not do.
private let jpeg: Data = {
    let context = CGContext(data: nil, width: 16, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(gray: 0.8, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 16, height: 8))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}()
private let here = Coordinate(latitude: 37.33, longitude: -122.01, horizontalAccuracy: 8)

private func makeStore() throws -> PlateStore { PlateStore(modelContainer: try PlateStore.container()) }

@Suite struct PlateStorePictureTests {
    /// Numbers are read from pictures when two agree: the picture shown must not be handed over twice.
    @Test func theShownPictureIsNotGivenTwice() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "model-v1", at: t0)
        let picture = try await store.addPicture(jpeg, coordinate: nil, in: trip, at: t0)
        let other = Data(jpeg.reversed())
        try await store.keepPictures([jpeg, other], for: picture)
        #expect(try await store.pictures(of: picture) == [jpeg, other])
    }

    @Test func anExportTakesEveryPictureOfAnUnreadPlateAlong() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "model-v1", at: t0)
        let picture = try await store.addPicture(jpeg, coordinate: nil, in: trip, at: t0)
        try await store.endTrip(trip, at: t0 + 60)
        #expect(try await store.export().formatVersion == 2, "nothing new in it, so older apps can read it")
        let other = jpeg + Data([0])
        try await store.keepPictures([jpeg, other], for: picture)
        let archive = try await store.export()
        #expect(archive.formatVersion == 3)
        let elsewhere = try makeStore()
        _ = try await elsewhere.importArchive(TripArchive.decode(archive.encoded()))
        #expect(try await elsewhere.unreadPictureSets(in: trip).map(\.pictures) == [[jpeg, other]])
        var crowded = archive
        crowded.trips[0].sightings[0].moreImages = Array(repeating: jpeg, count: TripArchive.maximumMoreImages + 1)
        #expect(throws: TripArchive.Failure.self) { try crowded.validate() }
    }

    /// A database made before the schema had a version number opens, with everything in it.
    @Test func aDatabaseFromBeforeVersionsOpens() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Trips.store")
        let trip: UUID
        do {
            let schema = Schema([Trip.self, Sighting.self])
            let old = PlateStore(modelContainer: try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)))
            trip = try await old.startTrip(detector: "model-v1", at: t0)
            _ = try await old.record(text: "7ABC123", confidence: 0.9, image: jpeg, coordinate: here, in: trip, at: t0)
        }
        let store = PlateStore(modelContainer: try PlateStore.container(at: url))
        #expect(try await store.sightings(in: trip).map(\.text) == ["7ABC123"])
        #expect(try await store.pictures(of: store.sightings(in: trip)[0].id) == [jpeg])
    }

    @Test func aPictureKeepsItsOtherPicturesUntilItIsRead() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "model-v1", at: t0)
        let picture = try await store.addPicture(jpeg, coordinate: here, in: trip, at: t0 + 5)
        try await store.endTrip(trip, at: t0 + 60)
        try await store.keepPictures([Data([1]), Data([2]), Data([3])], for: picture)
        #expect(try await store.pictures(of: picture).count == 4)
        #expect(try await store.unreadPictureSets(in: trip).map(\.pictures.count) == [4])
        #expect(try await store.resolvePicture(picture, text: "7ABC123", confidence: 0.9) == .resolved)
        #expect(try await store.pictures(of: picture).count == 1, "a plate keeps the one picture it shows")
    }

    @Test func twoPicturesOfOnePlateBecomeOneEntry() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "model-v1", at: t0)
        let first = try await store.addPicture(jpeg, coordinate: here, in: trip, at: t0 + 5)
        let second = try await store.addPicture(Data([2]), coordinate: here, in: trip, at: t0 + 9)
        try await store.mergePicture(second, into: first)
        let left = try await store.unreadPictures(in: trip)
        #expect(left.count == 1 && left[0].id == first && left[0].count == 2)
        #expect(try await store.pictures(of: first).count == 2)
        #expect(try await !store.hasPlate("7ABC123", in: trip))
        _ = try await store.record(text: "7ABC123", confidence: 0.9, image: nil, coordinate: nil, in: trip, at: t0 + 12)
        #expect(try await store.hasPlate("7ABC123", in: trip))
    }

    @Test func aPictureCanBeReplacedByTheViewItsNumberWasReadFrom() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "model-v1", at: t0)
        let picture = try await store.addPicture(jpeg, coordinate: here, in: trip, at: t0 + 5)
        let other = Data(jpeg.reversed())
        try await store.replaceImage(of: picture, with: other)
        #expect(try await store.pictures(of: picture) == [other])
    }
}

@Suite struct PlateStoreTests {
    @Test func aTripCollectsPlatesInOrder() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "model-v1", at: t0)
        #expect(try await store.record(text: "7ABC123", confidence: 0.98, image: jpeg, coordinate: here, in: trip, at: t0 + 10) == .added)
        #expect(try await store.record(text: "KLM4821", confidence: 0.91, image: nil, coordinate: nil, in: trip, at: t0 + 20) == .added)
        try await store.endTrip(trip, at: t0 + 60)

        let sightings = try await store.sightings(in: trip)
        #expect(sightings.map(\.text) == ["7ABC123", "KLM4821"])
        #expect(sightings[0].coordinate == here && sightings[0].image == jpeg && sightings[0].confidence == 0.98)
        #expect(sightings[1].coordinate == nil && sightings[1].image == nil)
        let summary = try #require(try await store.trips().first)
        #expect(summary.plateCount == 2 && summary.endedAt == t0 + 60 && summary.detector == "model-v1")
    }

    @Test func seeingAPlateAgainOnlyUpdatesCountAndLastSeen() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "7ABC123", confidence: 0.9, image: jpeg, coordinate: here, in: trip, at: t0 + 5)
        let other = Coordinate(latitude: 40, longitude: -100, horizontalAccuracy: 50)
        #expect(try await store.record(text: "7ABC123", confidence: 0.5, image: Data([0xFF, 0xD8, 9]), coordinate: other, in: trip, at: t0 + 300) == .repeated(count: 2))
        let only = try #require(try await store.sightings(in: trip).first)
        #expect(only.count == 2 && only.firstSeenAt == t0 + 5 && only.lastSeenAt == t0 + 300)
        #expect(only.coordinate == here && only.image == jpeg && only.confidence == 0.9)
        #expect(try await store.texts(in: trip) == ["7ABC123"])
    }

    @Test func theSamePlateInTwoTripsIsTwoRecords() async throws {
        let store = try makeStore()
        let first = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "7ABC123", confidence: 1, image: nil, coordinate: nil, in: first, at: t0)
        try await store.endTrip(first, at: t0 + 1)
        let second = try await store.startTrip(detector: "d", at: t0 + 100)
        #expect(try await store.record(text: "7ABC123", confidence: 1, image: nil, coordinate: nil, in: second, at: t0 + 101) == .added)
        #expect(try await store.trips().map(\.id) == [second, first])
    }

    @Test func nothingCanBeRecordedIntoAnEndedOrMissingTrip() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.endTrip(trip, at: t0 + 1)
        await #expect(throws: StoreError.tripAlreadyEnded(trip)) {
            try await store.record(text: "7ABC123", confidence: 1, image: nil, coordinate: nil, in: trip, at: t0 + 2)
        }
        await #expect(throws: StoreError.tripAlreadyEnded(trip)) { try await store.endTrip(trip) }
        let ghost = UUID()
        await #expect(throws: StoreError.noSuchTrip(ghost)) { try await store.sightings(in: ghost) }
    }

    @Test func tripsLeftOpenByACrashAreClosedAtTheirLastSighting() async throws {
        let store = try makeStore()
        let withPlates = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "7ABC123", confidence: 1, image: nil, coordinate: nil, in: withPlates, at: t0 + 42)
        let empty = try await store.startTrip(detector: "d", at: t0 + 100)
        #expect(try await store.closeUnfinishedTrips() == 2)
        let trips = try await store.trips()
        #expect(trips.first { $0.id == withPlates }?.endedAt == t0 + 42)
        #expect(trips.first { $0.id == empty }?.endedAt == t0 + 100)
        #expect(try await store.closeUnfinishedTrips() == 0)
    }

    @Test func recordsSurviveReopeningTheStoreWithoutEndingTheTrip() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("platetrail-\(UUID().uuidString).store")
        defer { for suffix in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + suffix) } }
        var trip = UUID()
        do {
            let store = PlateStore(modelContainer: try PlateStore.container(at: url))
            trip = try await store.startTrip(detector: "d", at: t0)
            try await store.record(text: "7ABC123", confidence: 1, image: jpeg, coordinate: here, in: trip, at: t0 + 3)
            // No endTrip: the app is killed here.
        }
        let reopened = PlateStore(modelContainer: try PlateStore.container(at: url))
        #expect(try await reopened.closeUnfinishedTrips() == 1)
        let sightings = try await reopened.sightings(in: trip)
        #expect(sightings.map(\.text) == ["7ABC123"] && sightings[0].image == jpeg)
    }

    @Test func deletingATripRemovesItsPlates() async throws {
        let store = try makeStore()
        let keep = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "KEEP123", confidence: 1, image: nil, coordinate: nil, in: keep, at: t0)
        let drop = try await store.startTrip(detector: "d", at: t0 + 10)
        try await store.record(text: "DROP123", confidence: 1, image: nil, coordinate: nil, in: drop, at: t0 + 11)
        try await store.deleteTrip(drop)
        #expect(try await store.trips().map(\.id) == [keep])
        let context = ModelContext(store.modelContainer)
        #expect(try context.fetch(FetchDescriptor<Sighting>()).map(\.text) == ["KEEP123"])
        try await store.deleteEverything()
        #expect(try await store.trips().isEmpty)
    }

    @Test func tenThousandPlatesStayFast() async throws {
        let store = try makeStore()
        var trips: [TripArchive.ArchivedTrip] = []
        let sightings = (0..<10_000).map { index in
            TripArchive.ArchivedSighting(text: String(format: "P%06d", index), firstSeenAt: t0 + Double(index), lastSeenAt: t0 + Double(index),
                                         count: 1, confidence: 0.9, latitude: 37, longitude: -122, horizontalAccuracy: 5, image: nil, enteredByHand: nil, state: nil)
        }
        trips.append(.init(id: UUID(), startedAt: t0, endedAt: t0 + 20_000, detector: "d", sightings: sightings))
        try await store.importArchive(TripArchive(formatVersion: 1, exportedAt: t0, trips: trips))
        let clock = ContinuousClock()
        let started = clock.now
        let count = try await store.trips().first?.plateCount
        let listed = try await store.sightings(in: trips[0].id).count
        #expect(count == 10_000 && listed == 10_000)
        #expect(clock.now - started < .seconds(3))
    }
}

@Suite struct PictureTests {
    @Test func aPictureIsKeptButIsNotAPlate() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "7ABC123", confidence: 1, image: jpeg, coordinate: here, in: trip, at: t0 + 1)
        let picture = try await store.addPicture(jpeg, coordinate: here, in: trip, at: t0 + 2)
        let summary = try #require(try await store.trips().first)
        #expect(summary.plateCount == 1 && summary.pictureCount == 1)
        let sightings = try await store.sightings(in: trip)
        #expect(sightings.map(\.isPictureOnly) == [false, true])
        #expect(sightings[1].id == picture && sightings[1].image == jpeg && sightings[1].coordinate == here)
        #expect(try await store.texts(in: trip) == ["7ABC123"])
        #expect(try await store.unreadPictures(in: trip).map(\.id) == [picture])
    }

    @Test func readingAPictureTurnsItIntoAPlateInPlace() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        let picture = try await store.addPicture(jpeg, coordinate: here, in: trip, at: t0 + 2)
        #expect(try await store.resolvePicture(picture, text: "KLM4821", confidence: 0.8) == .resolved)
        let only = try #require(try await store.sightings(in: trip).first)
        #expect(only.id == picture && only.text == "KLM4821" && only.confidence == 0.8 && only.firstSeenAt == t0 + 2 && only.image == jpeg)
        let summary = try #require(try await store.trips().first)
        #expect(summary.plateCount == 1 && summary.pictureCount == 0)
    }

    @Test func aPictureOfAPlateAlreadyInTheTripIsFoldedIntoIt() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        let picture = try await store.addPicture(jpeg, coordinate: nil, in: trip, at: t0 + 2)
        try await store.record(text: "7ABC123", confidence: 0.95, image: jpeg, coordinate: here, in: trip, at: t0 + 10)
        let outcome = try await store.resolvePicture(picture, text: "7ABC123", confidence: 0.7)
        let sightings = try await store.sightings(in: trip)
        #expect(sightings.count == 1)
        #expect(outcome == .merged(into: sightings[0].id, count: 2))
        // The plate was in fact first seen when the picture was taken.
        #expect(sightings[0].firstSeenAt == t0 + 2 && sightings[0].lastSeenAt == t0 + 10 && sightings[0].confidence == 0.95)
    }

    @Test func aPictureCanBeReadAfterTheTripHasEnded() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        let picture = try await store.addPicture(jpeg, coordinate: nil, in: trip, at: t0 + 2)
        try await store.endTrip(trip, at: t0 + 60)
        #expect(try await store.resolvePicture(picture, text: "KLM4821", confidence: 0.9) == .resolved)
        await #expect(throws: StoreError.tripAlreadyEnded(trip)) { try await store.addPicture(jpeg, coordinate: nil, in: trip, at: t0 + 70) }
    }

    @Test func aPictureCannotBeReadTwiceAndAMissingOneIsReported() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        let picture = try await store.addPicture(jpeg, coordinate: nil, in: trip, at: t0 + 2)
        try await store.resolvePicture(picture, text: "KLM4821", confidence: 0.9)
        await #expect(throws: StoreError.alreadyHasText(picture)) { try await store.resolvePicture(picture, text: "XYZ9999", confidence: 0.9) }
        let ghost = UUID()
        await #expect(throws: StoreError.noSuchSighting(ghost)) { try await store.resolvePicture(ghost, text: "XYZ9999", confidence: 0.9) }
    }

    @Test func aPictureCanBeDeletedOnItsOwn() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "7ABC123", confidence: 1, image: nil, coordinate: nil, in: trip, at: t0 + 1)
        let picture = try await store.addPicture(jpeg, coordinate: nil, in: trip, at: t0 + 2)
        try await store.deleteSighting(picture)
        #expect(try await store.sightings(in: trip).map(\.text) == ["7ABC123"])
    }

    @Test func picturesSurviveExportAndImport() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "7ABC123", confidence: 1, image: jpeg, coordinate: here, in: trip, at: t0 + 1)
        try await store.addPicture(jpeg, coordinate: here, in: trip, at: t0 + 2)
        try await store.addPicture(jpeg, coordinate: nil, in: trip, at: t0 + 3)
        try await store.endTrip(trip, at: t0 + 9)
        let data = try await store.export().encoded()
        let other = try makeStore()
        try await other.importArchive(TripArchive.decode(data))
        let summary = try #require(try await other.trips().first)
        #expect(summary.plateCount == 1 && summary.pictureCount == 2)
        #expect(try await other.sightings(in: trip).map(\.isPictureOnly) == [false, true, true])
    }

    @Test func anEntryWithNeitherNumberNorPictureIsRefused() {
        let archive = TripArchive(formatVersion: 2, exportedAt: t0, trips: [.init(id: UUID(), startedAt: t0, endedAt: t0 + 1, detector: "d", sightings: [
            .init(text: "", firstSeenAt: t0, lastSeenAt: t0, count: 1, confidence: 0, latitude: nil, longitude: nil, horizontalAccuracy: nil, image: nil, enteredByHand: nil, state: nil)])])
        #expect(throws: TripArchive.Failure.self) { _ = try TripArchive.decode(try archive.encoded()) }
    }

    @Test func anOlderFileStillImports() throws {
        let old = Data(#"{"formatVersion":1,"exportedAt":"2027-01-15T09:00:00Z","trips":[{"id":"0E3F6B1C-7B0B-4E1B-9C7A-2D1B0E9A1F00","startedAt":"2027-01-15T08:00:00Z","endedAt":"2027-01-15T08:10:00Z","detector":"model-v1","sightings":[{"text":"7ABC123","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":2,"confidence":0.9}]}]}"#.utf8)
        #expect(try TripArchive.decode(old).trips[0].sightings[0].text == "7ABC123")
    }
}

@Suite struct CorrectionTests {
    @Test func aWrongNumberCanBeCorrectedByHand() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "WYKB1Y", confidence: 0.9, image: jpeg, coordinate: here, in: trip, at: t0 + 1)
        let id = try #require(try await store.sightings(in: trip).first?.id)
        #expect(try await store.correct(id, to: "wyk 81y") == .resolved)
        let fixed = try #require(try await store.sightings(in: trip).first)
        #expect(fixed.text == "WYK81Y" && fixed.enteredByHand && fixed.image == jpeg && fixed.coordinate == here && fixed.firstSeenAt == t0 + 1)
    }

    @Test func aPictureCanBeGivenItsNumberByHand() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        let picture = try await store.addPicture(jpeg, coordinate: nil, in: trip, at: t0 + 2)
        try await store.endTrip(trip, at: t0 + 9)
        #expect(try await store.correct(picture, to: "7ABC-123") == .resolved)
        let summary = try #require(try await store.trips().first)
        #expect(summary.plateCount == 1 && summary.pictureCount == 0)
    }

    @Test func correctingToANumberAlreadyInTheTripJoinsTheTwo() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "WYK81Y", confidence: 0.9, image: jpeg, coordinate: here, in: trip, at: t0 + 5)
        try await store.record(text: "WYKB1Y", confidence: 0.9, image: jpeg, coordinate: nil, in: trip, at: t0 + 1)
        let wrong = try #require(try await store.sightings(in: trip).first { $0.text == "WYKB1Y" }?.id)
        let outcome = try await store.correct(wrong, to: "WYK81Y")
        let all = try await store.sightings(in: trip)
        #expect(all.count == 1 && all[0].count == 2 && all[0].firstSeenAt == t0 + 1)
        #expect(outcome == .merged(into: all[0].id, count: 2))
    }

    @Test(arguments: ["", "   ", "ABC!23", "京A12345", "ABCDEFGHIJKLM", "7ABC/123"])
    func textThatIsNotAPlateNumberIsRefused(typed: String) async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "7ABC123", confidence: 1, image: nil, coordinate: nil, in: trip, at: t0)
        let id = try #require(try await store.sightings(in: trip).first?.id)
        await #expect(throws: StoreError.notAPlateNumber(typed)) { try await store.correct(id, to: typed) }
        #expect(try await store.sightings(in: trip).first?.text == "7ABC123")
    }

    @Test func correctingToTheSameNumberOnlyMarksItChecked() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "7ABC123", confidence: 0.6, image: nil, coordinate: nil, in: trip, at: t0)
        let id = try #require(try await store.sightings(in: trip).first?.id)
        #expect(try await store.correct(id, to: "7ABC123") == .resolved)
        let all = try await store.sightings(in: trip)
        #expect(all.count == 1 && all[0].enteredByHand)
    }

    @Test func handEntrySurvivesExportAndImport() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "WYKB1Y", confidence: 0.9, image: jpeg, coordinate: nil, in: trip, at: t0 + 1)
        let id = try #require(try await store.sightings(in: trip).first?.id)
        try await store.correct(id, to: "WYK81Y")
        try await store.endTrip(trip, at: t0 + 5)
        let other = try makeStore()
        try await other.importArchive(TripArchive.decode(try await store.export().encoded()))
        #expect(try await other.sightings(in: trip).first?.enteredByHand == true)
    }

    @Test func aPlatesStateIsKeptAndExported() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "7ABC123", confidence: 1, image: jpeg, coordinate: nil, in: trip, at: t0)
        #expect(try await store.setState("CA", forPlate: "7ABC123", in: trip))
        #expect(try await store.setState("TX", forPlate: "NOSUCH1", in: trip) == false)
        #expect(try await store.sightings(in: trip).first?.state == "CA")
        try await store.endTrip(trip, at: t0 + 5)
        let other = try makeStore()
        try await other.importArchive(TripArchive.decode(try await store.export().encoded()))
        #expect(try await other.sightings(in: trip).first?.state == "CA")
    }

    @Test func aBadStateCodeInAFileIsRefused() {
        let archive = TripArchive(formatVersion: 2, exportedAt: t0, trips: [.init(id: UUID(), startedAt: t0, endedAt: t0 + 1, detector: "d", sightings: [
            .init(text: "7ABC123", firstSeenAt: t0, lastSeenAt: t0, count: 1, confidence: 1, latitude: nil, longitude: nil, horizontalAccuracy: nil, image: nil, enteredByHand: nil, state: "California")])])
        #expect(throws: TripArchive.Failure.self) { _ = try TripArchive.decode(try archive.encoded()) }
    }

    @Test func typedNumbersAreTidied() {
        #expect(PlateStore.plateNumber(fromTyped: "abc 1234") == "ABC1234")
        #expect(PlateStore.plateNumber(fromTyped: "7ABC-123") == "7ABC123")
        #expect(PlateStore.plateNumber(fromTyped: "ab·12") == "AB12")
        #expect(PlateStore.plateNumber(fromTyped: "AB#12") == nil)
    }
}

@Suite struct FoldingPiecesTests {
    @Test func aPieceIsFoldedIntoTheWholePlateWhichKeepsTheEarlierSighting() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "G582", confidence: 0.9, image: jpeg, coordinate: here, in: trip, at: t0 + 1)
        try await store.record(text: "3YFG582", confidence: 0.95, image: jpeg, coordinate: nil, in: trip, at: t0 + 3)
        #expect(try await store.absorb("G582", into: "3YFG582", in: trip))
        let left = try await store.sightings(in: trip)
        #expect(left.map(\.text) == ["3YFG582"])
        #expect(left[0].firstSeenAt == t0 + 1 && left[0].coordinate == here && left[0].lastSeenAt == t0 + 3)
    }

    @Test func nothingHappensUnlessTheTripHoldsBoth() async throws {
        let store = try makeStore()
        let trip = try await store.startTrip(detector: "d", at: t0)
        try await store.record(text: "3YFG582", confidence: 0.95, image: jpeg, coordinate: nil, in: trip, at: t0 + 3)
        #expect(try await store.absorb("G582", into: "3YFG582", in: trip) == false)
        #expect(try await store.absorb("3YFG582", into: "3YFG582", in: trip) == false)
        #expect(try await store.sightings(in: trip).count == 1)
    }
}

@Suite struct SearchTests {
    /// Three trips; 7ABC123 is in the first and the third.
    func store() async throws -> (PlateStore, [UUID]) {
        let store = try makeStore()
        var trips: [UUID] = []
        for (index, plates) in [["7ABC123", "KLM4821"], ["ZZC31V"], ["7ABC123", "ABC9999"]].enumerated() {
            let trip = try await store.startTrip(detector: "d", at: t0 + Double(index) * 1000)
            for (offset, plate) in plates.enumerated() {
                try await store.record(text: plate, confidence: 1, image: jpeg, coordinate: nil, in: trip, at: t0 + Double(index) * 1000 + Double(offset))
            }
            try await store.addPicture(jpeg, coordinate: nil, in: trip, at: t0 + Double(index) * 1000 + 50)
            try await store.endTrip(trip, at: t0 + Double(index) * 1000 + 100)
            trips.append(trip)
        }
        return (store, trips)
    }

    @Test func searchFindsPartOfANumberInEveryTripNewestFirst() async throws {
        let (store, trips) = try await store()
        let found = try await store.search("abc")
        #expect(found.map(\.sighting.text) == ["ABC9999", "7ABC123", "7ABC123"])
        #expect(found.map(\.tripID) == [trips[2], trips[2], trips[0]])
        #expect(try await store.search("7abc-123").count == 2)
        #expect(try await store.search("31").map(\.sighting.text) == ["ZZC31V"])
    }

    @Test func searchingForNothingOrSomethingAbsentFindsNothing() async throws {
        let (store, _) = try await store()
        #expect(try await store.search("").isEmpty)
        #expect(try await store.search("  - ").isEmpty)
        #expect(try await store.search("QQQQ").isEmpty)
    }

    @Test func picturesWithoutANumberAreNeverSearchResults() async throws {
        let (store, _) = try await store()
        for query in ["A", "1", "7"] { #expect(try await store.search(query).allSatisfy { !$0.sighting.text.isEmpty }) }
    }

    @Test func aPlateMetBeforeIsRecognisedAsSuch() async throws {
        let (store, trips) = try await store()
        #expect(try await store.otherTrips(with: "7ABC123", excluding: trips[2]).map(\.id) == [trips[0]])
        #expect(try await store.otherTrips(with: "7ABC123", excluding: trips[1]).map(\.id) == [trips[2], trips[0]])
        #expect(try await store.otherTrips(with: "KLM4821", excluding: trips[0]).isEmpty)
        #expect(try await store.otherTrips(with: "", excluding: trips[0]).isEmpty)
    }

    @Test func statesAreCountedByDistinctPlate() async throws {
        let (store, trips) = try await store()
        try await store.setState("CA", forPlate: "7ABC123", in: trips[0])
        try await store.setState("CA", forPlate: "7ABC123", in: trips[2])
        try await store.setState("CA", forPlate: "ABC9999", in: trips[2])
        try await store.setState("NJ", forPlate: "ZZC31V", in: trips[1])
        #expect(try await store.statesCollected() == ["CA": 2, "NJ": 1])
    }
}

@Suite struct TripArchiveTests {
    func filledStore() async throws -> (PlateStore, UUID, UUID) {
        let store = try makeStore()
        let first = try await store.startTrip(detector: "model-v1", at: t0)
        try await store.record(text: "7ABC123", confidence: 0.97, image: jpeg, coordinate: here, in: first, at: t0 + 10)
        try await store.record(text: "7ABC123", confidence: 0.97, image: jpeg, coordinate: here, in: first, at: t0 + 90)
        try await store.record(text: "KLM4821", confidence: 0.88, image: nil, coordinate: nil, in: first, at: t0 + 20)
        try await store.endTrip(first, at: t0 + 100)
        let second = try await store.startTrip(detector: "model-v1", at: t0 + 1000)
        try await store.record(text: "ZZC31V", confidence: 0.8, image: jpeg, coordinate: here, in: second, at: t0 + 1001)
        try await store.endTrip(second, at: t0 + 1100)
        return (store, first, second)
    }

    @Test func exportThenImportIntoAnEmptyStoreGivesTheSameData() async throws {
        let (store, first, second) = try await filledStore()
        let data = try await store.export(at: t0 + 5000).encoded()
        let other = try makeStore()
        #expect(try await other.importArchive(TripArchive.decode(data)) == ImportSummary(imported: 2, skipped: 0))
        let originalTrips = try await store.trips(), copiedTrips = try await other.trips()
        #expect(originalTrips == copiedTrips)
        for trip in [first, second] {
            let original = try await store.sightings(in: trip).map { [$0.text, "\($0.count)", "\($0.firstSeenAt)", "\($0.lastSeenAt)", "\($0.confidence)", "\(String(describing: $0.coordinate))", "\(String(describing: $0.image))"] }
            let copy = try await other.sightings(in: trip).map { [$0.text, "\($0.count)", "\($0.firstSeenAt)", "\($0.lastSeenAt)", "\($0.confidence)", "\(String(describing: $0.coordinate))", "\(String(describing: $0.image))"] }
            #expect(original == copy)
        }
        // A second export of the copy is byte-for-byte the first.
        #expect(try await other.export(at: t0 + 5000).encoded() == data)
    }

    @Test func importingTwiceSkipsWhatIsAlreadyThereAndChangesNothing() async throws {
        let (store, first, _) = try await filledStore()
        let archive = try await store.export()
        try await store.deleteTrip(first)
        #expect(try await store.importArchive(archive) == ImportSummary(imported: 1, skipped: 1))
        #expect(try await store.importArchive(archive) == ImportSummary(imported: 0, skipped: 2))
        #expect(try await store.trips().count == 2)
    }

    @Test func exportingOneTripLeavesTheOthersOut() async throws {
        let (store, first, _) = try await filledStore()
        let archive = try await store.export([first])
        #expect(archive.trips.map(\.id) == [first])
        let ghost = UUID()
        await #expect(throws: StoreError.noSuchTrip(ghost)) { try await store.export([ghost]) }
    }

    @Test func anOpenTripIsClosedOnImport() async throws {
        let id = UUID()
        let archive = TripArchive(formatVersion: 1, exportedAt: t0, trips: [.init(id: id, startedAt: t0, endedAt: nil, detector: "d", sightings: [
            .init(text: "7ABC123", firstSeenAt: t0 + 5, lastSeenAt: t0 + 50, count: 2, confidence: 1, latitude: nil, longitude: nil, horizontalAccuracy: nil, image: nil, enteredByHand: nil, state: nil),
        ])])
        let store = try makeStore()
        try await store.importArchive(archive)
        #expect(try await store.trips().first?.endedAt == t0 + 50)
    }

    func json(_ sighting: String, version: Int = 1, end: String = "\"2027-01-15T08:10:00Z\"") -> Data {
        Data("""
        {"formatVersion":\(version),"exportedAt":"2027-01-15T09:00:00Z","trips":[{"id":"0E3F6B1C-7B0B-4E1B-9C7A-2D1B0E9A1F00",
        "startedAt":"2027-01-15T08:00:00Z","endedAt":\(end),"detector":"model-v1","sightings":[\(sighting)]}]}
        """.utf8)
    }
    let good = #"{"text":"7ABC123","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":2,"confidence":0.9}"#

    @Test func aWellFormedFileDecodes() throws {
        let archive = try TripArchive.decode(json(good))
        #expect(archive.trips[0].sightings[0].text == "7ABC123")
    }

    @Test(arguments: [
        #"{"text":"7abc123","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":0.9}"#,
        #"{"text":"<script>","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":0.9}"#,
        #"{"text":"","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":0.9}"#,
        #"{"text":"7ABC123","firstSeenAt":"2027-01-15T08:03:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":0.9}"#,
        #"{"text":"7ABC123","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":0,"confidence":0.9}"#,
        #"{"text":"7ABC123","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":1.5}"#,
        #"{"text":"7ABC123","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":0.9,"latitude":91,"longitude":0}"#,
        #"{"text":"7ABC123","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":0.9,"latitude":10}"#,
        #"{"text":"7ABC123","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":0.9,"image":"aGVsbG8="}"#,
        // A count large enough to overflow when two entries are merged.
        #"{"text":"7ABC123","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":9223372036854775807,"confidence":0.9}"#,
        // Starts like a JPEG, but is not a picture.
        #"{"text":"7ABC123","firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":0.9,"image":"/9j/4AECAw=="}"#,
        #"{"text":"7ABC123","firstSeenAt":"yesterday","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":0.9}"#,
        #"{"firstSeenAt":"2027-01-15T08:01:00Z","lastSeenAt":"2027-01-15T08:02:00Z","count":1,"confidence":0.9}"#,
    ])
    func aDamagedSightingIsRefused(sighting: String) {
        #expect { _ = try TripArchive.decode(json(sighting)) } throws: { error in
            if case .invalid = error as? TripArchive.Failure { return true }
            return false
        }
    }

    @Test func duplicatePlatesInOneTripAreRefused() {
        #expect(throws: TripArchive.Failure.self) { _ = try TripArchive.decode(json(good + "," + good)) }
    }

    @Test func aTripEndingBeforeItStartsIsRefused() {
        #expect(throws: TripArchive.Failure.self) { _ = try TripArchive.decode(json(good, end: "\"2027-01-15T07:00:00Z\"")) }
    }

    @Test func aFileFromANewerVersionSaysSo() {
        #expect(throws: TripArchive.Failure.newerFormat(4)) { _ = try TripArchive.decode(json(good, version: 4)) }
    }

    @Test(arguments: ["", "not json", "[]", "{}", #"{"formatVersion":"one"}"#, #"{"formatVersion":0,"exportedAt":"2027-01-15T09:00:00Z","trips":[]}"#])
    func somethingThatIsNotAnArchiveIsRefused(text: String) {
        #expect(throws: TripArchive.Failure.self) { _ = try TripArchive.decode(Data(text.utf8)) }
    }

    @Test func anOversizedFileIsRefusedBeforeParsing() {
        let data = Data(count: TripArchive.maximumFileSize + 1)
        #expect(throws: TripArchive.Failure.tooLarge(bytes: data.count)) { _ = try TripArchive.decode(data) }
    }

    @Test func aRefusedImportLeavesTheStoreUntouched() async throws {
        let store = try makeStore()
        let bad = TripArchive(formatVersion: 1, exportedAt: t0, trips: [
            .init(id: UUID(), startedAt: t0, endedAt: t0 + 1, detector: "d", sightings: []),
            .init(id: UUID(), startedAt: t0, endedAt: t0 + 1, detector: "d", sightings: [
                .init(text: "bad text", firstSeenAt: t0, lastSeenAt: t0, count: 1, confidence: 1, latitude: nil, longitude: nil, horizontalAccuracy: nil, image: nil, enteredByHand: nil, state: nil)]),
        ])
        await #expect(throws: TripArchive.Failure.self) { try await store.importArchive(bad) }
        #expect(try await store.trips().isEmpty)
    }
}
