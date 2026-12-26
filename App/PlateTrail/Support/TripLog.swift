import Foundation
import PlateKit
import RecognitionPipeline
import UIKit

/// A trip's debug log: what every frame cost and what every look at a plate read, kept beside the trip for as long
/// as the trip is kept. Text only, no pictures. It holds plate numbers, so it lives where the trips do: in
/// Application Support, out of backups, and it goes when its trip is deleted.
///
/// One folder per trip:
/// - `info.txt`: the app's version, the phone, and the settings the trip ran with;
/// - `frames.csv`: one line per frame;
/// - `looks.csv`: one line per look at a plate, with what each reader made of it;
/// - `steps.txt`: where the time went, step by step, written when the trip ends;
/// - `stall.txt`: only if the app stopped moving.
nonisolated final class TripLog: @unchecked Sendable {
    /// Where every trip's log folder lives.
    static let directory: URL = {
        if ProcessInfo.processInfo.arguments.contains("-inMemoryStore") {
            return FileManager.default.temporaryDirectory.appendingPathComponent("PlateTrailLogs-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        }
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("PlateTrail", isDirectory: true).appendingPathComponent("Logs", isDirectory: true)
    }()

    static func folder(for trip: UUID) -> URL {
        directory.appendingPathComponent(trip.uuidString, isDirectory: true)
    }

    let folder: URL
    /// The frame's size in pixels, for turning a look's place in the picture into a width.
    var frameWidth: Double {
        get { lock.withLock { width } }
        set { lock.withLock { width = newValue } }
    }

    private let lock = NSLock()
    private var width = 3840.0
    private var frames: FileHandle?
    private var looks: FileHandle?
    private var events: FileHandle?
    private var pendingFrames = "", pendingLooks = ""
    private let began = Date.now

    /// Nil when the folder or its files cannot be made; the trip then runs without a log.
    init?(trip: UUID, info: [(String, String)]) {
        folder = Self.folder(for: trip)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var excluded = Self.directory
            try? excluded.setResourceValues(values)
            let lines = info.map { "\($0.0): \($0.1)" }.joined(separator: "\n") + "\n"
            try lines.write(to: folder.appendingPathComponent("info.txt"), atomically: true, encoding: .utf8)
            frames = try Self.open(folder.appendingPathComponent("frames.csv"),
                                   header: "seconds,frame_ms,find_ms,read_ms,regions,reads,confirmed,recorded_again,unsettled,hot\n")
            events = try Self.open(folder.appendingPathComponent("events.csv"), header: "seconds,kind,track,text,detail\n")
            looks = try Self.open(folder.appendingPathComponent("looks.csv"),
                                  header: "seconds,x,y,width_px,step,reader,reader_confidence,system_accepted,system_offered\n")
        } catch {
            return nil
        }
    }

    private static func open(_ url: URL, header: String) throws -> FileHandle {
        try header.write(to: url, atomically: true, encoding: .utf8)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        return handle
    }

    /// One frame: when it came (seconds into the video or since the camera started), what it cost, and what it held.
    func frame(seconds: Double, total: Double, find: Double, read: Double, regions: Int, reads: Int,
               confirmed: Int, recordedAgain: Int, unsettled: Int, hot: Bool) {
        let line = String(format: "%.3f,%.1f,%.1f,%.1f,%d,%d,%d,%d,%d,%d\n", seconds, total, find, read, regions, reads, confirmed, recordedAgain, unsettled, hot ? 1 : 0)
        lock.withLock {
            pendingFrames += line
            if pendingFrames.utf8.count > 16_384 { flushLocked() }
        }
    }

    /// Something that happened to a plate: it went into the list as a picture, got its number, or its pictures were read.
    func event(seconds: Double, kind: String, track: Int, text: String, detail: String) {
        let line = String(format: "%.3f,", seconds) + "\(kind),\(track),\(text),\(detail.replacingOccurrences(of: ",", with: ";"))\n"
        lock.withLock { try? events?.write(contentsOf: Data(line.utf8)) }
    }

    /// One look at one plate, as the recognizer reports it.
    func look(_ look: PlateTrace.Look) {
        let box = look.quad.boundingBox
        func plain(_ text: String) -> String { text.replacingOccurrences(of: ",", with: ";").replacingOccurrences(of: "\n", with: " ") }
        lock.withLock {
            pendingLooks += String(format: "%.3f,%.4f,%.4f,%.0f,", look.time, box.midX, box.midY, box.width * width)
                + "\(look.step),\(look.reader ?? ""),\(look.readerConfidence.map { String(format: "%.3f", $0) } ?? ""),"
                + "\(look.systemAccepted.joined(separator: "|")),\(plain(look.system.joined(separator: "|")))\n"
            if pendingLooks.utf8.count > 16_384 { flushLocked() }
        }
    }

    private func flushLocked() {
        if !pendingFrames.isEmpty { try? frames?.write(contentsOf: Data(pendingFrames.utf8)); pendingFrames = "" }
        if !pendingLooks.isEmpty { try? looks?.write(contentsOf: Data(pendingLooks.utf8)); pendingLooks = "" }
    }

    /// Ends the log: what is waiting is written, and the step-by-step account goes beside it.
    func close(steps: String) {
        lock.withLock {
            flushLocked()
            try? frames?.close(); try? looks?.close()
            frames = nil; looks = nil
        }
        let ended = "ended: \(Date.now.formatted(.iso8601))\nlasted: \(Int(Date.now.timeIntervalSince(began))) s\n"
        try? (steps + "\n" + ended).write(to: folder.appendingPathComponent("steps.txt"), atomically: true, encoding: .utf8)
    }

    /// Writes what is waiting in memory.
    func flush() {
        lock.withLock { flushLocked() }
    }

    /// After the trip's last pictures have been read: nothing more will be noted.
    func finish() {
        lock.withLock {
            try? events?.close()
            events = nil
        }
    }

    // MARK: - What is kept

    static func hasLog(for trip: UUID) -> Bool {
        FileManager.default.fileExists(atPath: folder(for: trip).appendingPathComponent("info.txt").path)
    }

    /// How many trips have a log, and how much room they take.
    static func saved() -> (trips: Int, bytes: Int) {
        let manager = FileManager.default
        let folders = (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var bytes = 0
        for folder in folders {
            for file in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? [] {
                bytes += (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            }
        }
        return (folders.count, bytes)
    }

    static func remove(_ trip: UUID) {
        try? FileManager.default.removeItem(at: folder(for: trip))
    }

    static func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// The trip's whole log as one text file, for the share sheet.
    static func exportFile(for trip: UUID) throws -> URL {
        let source = folder(for: trip)
        var text = ""
        for name in ["info.txt", "steps.txt", "stall.txt", "events.csv", "frames.csv", "looks.csv"] {
            guard let part = try? String(contentsOf: source.appendingPathComponent(name), encoding: .utf8) else { continue }
            text += "===== \(name) =====\n\(part)\n"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("PlateTrail-log-\(trip.uuidString.prefix(8)).txt")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// The phone and the app, for the top of a log.
    @MainActor static var environment: [(String, String)] {
        var system = utsname()
        uname(&system)
        let machine = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let bundle = Bundle.main.infoDictionary
        return [
            ("app", "\(bundle?["CFBundleShortVersionString"] as? String ?? "?") (\(bundle?["CFBundleVersion"] as? String ?? "?"))"),
            ("device", machine),
            ("system", "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"),
            ("started", Date.now.formatted(.iso8601)),
        ]
    }
}
