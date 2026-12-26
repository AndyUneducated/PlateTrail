import AVFoundation
import CoreVideo
import Foundation

/// Keeps what the camera saw, ten frames a second, so that a drive can be replayed by the test bench later: the only
/// way to measure on the phone's own pictures. Meant for testing, off unless asked for.
///
/// Films are numbered `footage-1.mov`, `footage-2.mov`, ...: a new one starts when the picture turns or the camera has
/// been away. Written in pieces of a few seconds, so that one cut short by the app being killed still plays.
/// Recording stops by itself when the phone runs low on room. Nothing here may ever hold up the camera: a frame that
/// cannot be taken at once is skipped.
public final class FootageRecorder: @unchecked Sendable {
    public static let framesPerSecond = 10.0
    /// Room that is always left on the phone, in bytes.
    public static let roomKept = 5_000_000_000

    private let folder: URL, bitsPerSecond: Int, freeRoom: @Sendable (URL) -> Int?
    /// Everything slow (asking for room, opening a film, encoding) happens here, never on the camera's queue.
    private let queue = DispatchQueue(label: "footage", qos: .utility)
    /// Only what `add` looks at, on the camera's queue.
    private let gate = NSLock()
    private var last = -Double.infinity, busy = false, paused = false, ended = false
    // On `queue`:
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var size = (width: 0, height: 0)
    private var number = 0
    private var lastWritten = -Double.infinity, nextRoomCheck = -Double.infinity, retryAt = -Double.infinity
    private var full = false

    public init(folder: URL, bitsPerSecond: Int = 18_000_000, freeRoom: @escaping @Sendable (URL) -> Int? = FootageRecorder.freeRoom) {
        self.folder = folder
        self.bitsPerSecond = bitsPerSecond
        self.freeRoom = freeRoom
    }

    public static func freeRoom(at folder: URL) -> Int? {
        (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage.map(Int.init)
    }

    /// Takes a frame if one is due, and if the last one is done with: at most one of the camera's buffers is held.
    public func add(_ buffer: CVPixelBuffer, at time: Double) {
        let due = gate.withLock {
            // Some grace, so that thirty frames a second give ten and not seven and a half.
            guard !ended, !paused, !busy, time - last >= 1 / Self.framesPerSecond - 0.01 || time < last else { return false }
            last = time
            busy = true
            return true
        }
        guard due else { return }
        nonisolated(unsafe) let buffer = buffer
        queue.async {
            self.write(buffer, at: time)
            self.gate.withLock { self.busy = false }
        }
    }

    /// The camera has gone away: what there is becomes a film of its own.
    public func pause() {
        gate.withLock { paused = true }
        queue.async { self.finishFilm() }
    }

    /// The camera is back.
    public func resume() {
        gate.withLock { paused = false }
    }

    /// Ends the recording; frames that still come are ignored.
    public func finish() {
        gate.withLock { ended = true }
        queue.async { self.finishFilm() }
    }

    private func write(_ buffer: CVPixelBuffer, at time: Double) {
        if time < lastWritten { finishFilm(); nextRoomCheck = time; retryAt = time }
        guard !full, time >= retryAt else { return }
        if time >= nextRoomCheck {
            nextRoomCheck = time + 10
            if let room = freeRoom(folder), room < Self.roomKept { full = true; finishFilm(); return }
        }
        let now = (width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
        if writer != nil, writer?.status != .writing || now != size { finishFilm() }
        // The encoder can be refused, as on the way into the background: tried again a little later.
        if writer == nil, !startFilm(now, at: time) { retryAt = time + 5; return }
        guard let input, input.isReadyForMoreMediaData, let adaptor else { return }
        if adaptor.append(buffer, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)) { lastWritten = time }
    }

    private func startFilm(_ size: (width: Int, height: Int), at time: Double) -> Bool {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            number += 1
            let writer = try AVAssetWriter(outputURL: folder.appendingPathComponent("footage-\(number).mov"), fileType: .mov)
            writer.movieFragmentInterval = CMTime(seconds: 5, preferredTimescale: 600)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitsPerSecond, AVVideoExpectedSourceFrameRateKey: Self.framesPerSecond],
            ])
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { return false }
            writer.add(input)
            adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
            guard writer.startWriting() else { return false }
            writer.startSession(atSourceTime: CMTime(seconds: time, preferredTimescale: 600))
            self.writer = writer
            self.input = input
            self.size = size
            return true
        } catch {
            return false
        }
    }

    private func finishFilm() {
        guard let writer else { return }
        if writer.status == .writing {
            input?.markAsFinished()
            // Finishes on its own time; the writer is kept until it has.
            nonisolated(unsafe) let kept = writer
            writer.finishWriting { _ = kept.status }
        }
        self.writer = nil
        input = nil
        adaptor = nil
    }
}
