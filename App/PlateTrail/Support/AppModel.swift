import Foundation
import Observation
import PlateStore

/// What the trip screens show, and the actions they can take on stored trips.
@Observable
final class AppModel {
    struct Notice: Equatable {
        var title: String
        var message: String
    }

    private(set) var trips: [TripSummary] = []
    var notice: Notice?
    @ObservationIgnored let store: PlateStore

    init(store: PlateStore) {
        self.store = store
    }

    func refresh() async {
        trips = (try? await store.trips()) ?? []
    }

    func search(_ text: String) async -> [PlateMatch] {
        (try? await store.search(text)) ?? []
    }

    func otherTrips(with text: String, excluding trip: UUID) async -> [TripSummary] {
        (try? await store.otherTrips(with: text, excluding: trip)) ?? []
    }

    func statesCollected() async -> [String: Int] {
        (try? await store.statesCollected()) ?? [:]
    }

    func sightings(in trip: UUID) async -> [SightingSnapshot] {
        (try? await store.sightings(in: trip)) ?? []
    }

    func delete(_ ids: [UUID]) async {
        for id in ids {
            try? await store.deleteTrip(id)
            TripLog.remove(id)
        }
        await refresh()
    }

    /// Returns whether the number was accepted.
    func correct(_ id: UUID, to typed: String) async -> Bool {
        do {
            try await store.correct(id, to: typed)
            await refresh()
            return true
        } catch {
            notice = Notice(title: String(localized: "That isn't a plate number"),
                            message: String(localized: "Use 1 to 12 letters and digits. Spaces and dashes are ignored."))
            return false
        }
    }

    func deleteSighting(_ id: UUID) async {
        try? await store.deleteSighting(id)
        await refresh()
    }

    func deleteAll() async {
        try? await store.deleteEverything()
        TripLog.removeAll()
        await refresh()
    }

    private static func exportProblem(_ error: any Error) -> String {
        if case TripArchive.Failure.tooLarge? = error as? TripArchive.Failure { return String(localized: "Too much for one file. Export fewer trips at a time.") }
        return String(describing: error)
    }

    func exportFile(_ ids: [UUID]?) async -> ShareItem? {
        do {
            let archive = try await store.export(ids)
            let stamp = Date.now.formatted(.iso8601.year().month().day())
            // Every picture is turned into text on the way: off the main thread, as the import is.
            let url = try await Task.detached(priority: .userInitiated) { try Storage.writeArchive(archive, name: "PlateTrail-\(stamp)") }.value
            return ShareItem(url: url)
        } catch {
            notice = Notice(title: String(localized: "Couldn't export"), message: Self.exportProblem(error))
            return nil
        }
    }

    func importFile(_ url: URL) async {
        do {
            // Read and checked off the main thread: a large file must not freeze the screen.
            let archive = try await Task.detached(priority: .userInitiated) { try Storage.readArchive(at: url) }.value
            let summary = try await store.importArchive(archive)
            await refresh()
            let message: String
            switch (summary.imported, summary.skipped) {
            case (0, 0): message = String(localized: "The file has no trips.")
            case (let added, 0): message = String(localized: "Added \(added) trips.")
            case (0, let skipped): message = String(localized: "All \(skipped) trips were already here.")
            case let (added, skipped): message = String(localized: "Added \(added) trips. \(skipped) were already here.")
            }
            notice = Notice(title: String(localized: "Import finished"), message: message)
        } catch let failure as TripArchive.Failure {
            notice = Notice(title: String(localized: "Couldn't import"), message: failure.description)
        } catch {
            notice = Notice(title: String(localized: "Couldn't import"), message: String(localized: "The file could not be read."))
        }
    }
}
