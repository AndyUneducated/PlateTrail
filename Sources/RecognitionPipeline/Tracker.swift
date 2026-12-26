import CoreGraphics
import Foundation

/// Identifies one thing followed across frames.
public struct TrackID: Hashable, Sendable, CustomStringConvertible {
    public let rawValue: Int
    public init(_ rawValue: Int) { self.rawValue = rawValue }
    public var description: String { "#\(rawValue)" }
}

public struct Track: Sendable, Equatable {
    public let id: TrackID
    public var quad: Quad
    public var confidence: Float
    /// When the track was last matched to a detection.
    public var lastSeen: TimeInterval
    public let firstSeen: TimeInterval
    /// How many frames matched this track.
    public var hits: Int
}

/// Follows regions from frame to frame by how much they overlap, so one object keeps one identity.
public struct RegionTracker: Sendable {
    /// A detection continues a track when their boxes overlap at least this much...
    public var minimumIoU: CGFloat
    /// ...or when their centres are closer than this many track-widths, which covers fast sideways motion.
    public var maximumCentreShift: CGFloat
    /// ...provided the two are of a size: neither more than this many times as wide as the other. A plate that goes out
    /// of sight for a frame is otherwise continued by whatever stands beside it.
    public var maximumWidthRatio: CGFloat = 1.8
    /// A track that goes unmatched for this long is lost.
    public var patience: TimeInterval

    public private(set) var tracks: [Track] = []
    private var nextID = 1

    public init(minimumIoU: CGFloat = 0.2, maximumCentreShift: CGFloat = 0.6, patience: TimeInterval = 0.4) {
        self.minimumIoU = minimumIoU
        self.maximumCentreShift = maximumCentreShift
        self.patience = patience
    }

    /// Feeds one frame's detections. Returns the tracks matched in this frame and the identities that were just lost.
    public mutating func update(with regions: [Region], at time: TimeInterval) -> (matched: [Track], lost: [TrackID]) {
        // Best pairs first, each track and each region used once.
        var pairs: [(score: CGFloat, track: Int, region: Int)] = []
        for (t, track) in tracks.enumerated() {
            for (r, region) in regions.enumerated() {
                let iou = track.quad.boundingBoxIoU(region.quad)
                let a = track.quad.center, b = region.quad.center
                let widths = (track.quad.boundingBox.width, region.quad.boundingBox.width)
                let ratio = max(widths.0, widths.1) / max(min(widths.0, widths.1), 0.0001)
                let shift = hypot(a.x - b.x, a.y - b.y) / max(track.quad.boundingBox.width, 0.0001)
                if iou >= minimumIoU {
                    pairs.append((1 + iou, t, r))
                } else if shift <= maximumCentreShift, ratio <= maximumWidthRatio {
                    pairs.append((1 - shift / maximumCentreShift, t, r))
                }
            }
        }
        pairs.sort { $0.score > $1.score }
        var usedTracks: Set<Int> = [], usedRegions: Set<Int> = []
        var matched: [Track] = []
        for pair in pairs where !usedTracks.contains(pair.track) && !usedRegions.contains(pair.region) {
            usedTracks.insert(pair.track)
            usedRegions.insert(pair.region)
            tracks[pair.track].quad = regions[pair.region].quad
            tracks[pair.track].confidence = regions[pair.region].confidence
            tracks[pair.track].lastSeen = time
            tracks[pair.track].hits += 1
            matched.append(tracks[pair.track])
        }
        for (r, region) in regions.enumerated() where !usedRegions.contains(r) {
            let track = Track(id: TrackID(nextID), quad: region.quad, confidence: region.confidence, lastSeen: time, firstSeen: time, hits: 1)
            nextID += 1
            tracks.append(track)
            matched.append(track)
        }
        let lost = tracks.filter { time - $0.lastSeen > patience }.map(\.id)
        tracks.removeAll { time - $0.lastSeen > patience }
        return (matched, lost)
    }

    public mutating func reset() {
        tracks.removeAll()
    }
}
