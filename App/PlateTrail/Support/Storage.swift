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
    static func writeArchive(_ archive: TripArchive, name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).\(TripArchive.fileExtension)")
        try archive.encoded().write(to: url, options: .atomic)
        return url
    }

    /// Reads an archive the person picked or opened from another app.
    static func readArchive(at url: URL) throws -> TripArchive {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= TripArchive.maximumFileSize else { throw TripArchive.Failure.tooLarge(bytes: size) }
        return try TripArchive.decode(Data(contentsOf: url))
    }
}
