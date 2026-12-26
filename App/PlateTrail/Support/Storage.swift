import Foundation
import PlateStore
import SwiftData

enum Storage {
    /// The trip database, in Application Support and kept out of backups so nothing leaves the phone.
    static func makeStore() throws -> PlateStore {
        if ProcessInfo.processInfo.arguments.contains("-inMemoryStore") {
            return PlateStore(modelContainer: try PlateStore.container())
        }
        var directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("PlateTrail", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
        return PlateStore(modelContainer: try PlateStore.container(at: directory.appendingPathComponent("Trips.store")))
    }

    /// Writes an archive to a temporary file for the share sheet.
    nonisolated static func writeArchive(_ archive: TripArchive, name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).\(TripArchive.fileExtension)")
        var data = try archive.encoded()
        // A file too large to be read back is no copy. The extra pictures of plates not read go first; then it is said now,
        // not on the day it is needed.
        if data.count > TripArchive.maximumFileSize { data = try archive.withoutMoreImages().encoded() }
        guard data.count <= TripArchive.maximumFileSize else { throw TripArchive.Failure.tooLarge(bytes: data.count) }
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Reads an archive the person picked or opened from another app.
    nonisolated static func readArchive(at url: URL) throws -> TripArchive {
        // A file opened from another app is a copy the system left in the app's Inbox, which is backed up.
        // Once read it is removed, so plate data stays only in the store that backups skip.
        defer { if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) } }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= TripArchive.maximumFileSize else { throw TripArchive.Failure.tooLarge(bytes: size) }
        return try TripArchive.decode(Data(contentsOf: url))
    }
}
