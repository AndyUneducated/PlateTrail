import CoreGraphics
import CoreVideo
import Foundation
import PlateKit
import RecognitionPipeline

/// Every followed region of every frame, as the plate reader would be shown it: what the reader is trained and scored
/// on (`Training/reader`). Two files: `<name>.rgb`, 128 by 64 pictures of three bytes a pixel one after another, and
/// `<name>.json`, one line per picture saying which track it is, when, and how wide the region was in the frame.
public final class ReaderViews {
    struct Row: Codable { var track: Int, time: Double, width: Double }
    private let pictures: FileHandle, index: URL
    private var rows: [Row] = []

    public init(folder: URL, name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name + ".rgb")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        pictures = try FileHandle(forWritingTo: file)
        index = folder.appendingPathComponent(name + ".json")
    }

    func add(_ crop: CGImage, track: Int, time: Double, width: Double) throws {
        guard let bytes = PlateNumberReader.inputBytes(from: crop) else { return }
        try pictures.write(contentsOf: bytes)
        rows.append(Row(track: track, time: time, width: width))
    }

    public func close() throws {
        try pictures.close()
        try JSONEncoder().encode(rows).write(to: index)
    }
}

extension PipelineEvent {
    /// Where the event's region is in the frame; nil once it has left.
    var place: (TrackID, Quad)? {
        switch self {
        case let .locking(id, quad, _): (id, quad)
        case let .confirmed(id, quad, _): (id, quad)
        case let .recorded(id, quad, _): (id, quad)
        case .lost: nil
        }
    }
}
