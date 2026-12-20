import CoreGraphics
import CoreImage
import CoreVideo

/// Looks at one rectangle of a frame with a detector and maps what it finds back to frame coordinates.
enum TileRunner {
    /// - Parameters:
    ///   - tile: the rectangle to look at, in frame pixels, top-left origin.
    ///   - shrink: the rectangle is shrunk by this factor before the detector sees it.
    ///   - seams: the area being searched; a detection touching a tile edge inside this area is a cut-off part and is dropped. Nil keeps everything.
    static func run(_ base: some RegionDetector, on frame: Frame, tile: CGRect, shrink: CGFloat, seams area: CGRect?) async throws -> [Region] {
        let size = frame.size
        let tile = tile.intersection(CGRect(origin: .zero, size: size)).integral
        guard tile.width >= 8, tile.height >= 8 else { return [] }
        // Core Image has its origin at the bottom-left.
        let ciRect = CGRect(x: tile.minX, y: size.height - tile.maxY, width: tile.width, height: tile.height)
        let width = Int((tile.width / shrink).rounded()), height = Int((tile.height / shrink).rounded())
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &buffer)
        guard let buffer else { return [] }
        let piece = CIImage(cvPixelBuffer: frame.pixelBuffer).cropped(to: ciRect)
            .transformed(by: CGAffineTransform(translationX: -ciRect.minX, y: -ciRect.minY))
            .transformed(by: CGAffineTransform(scaleX: 1 / shrink, y: 1 / shrink))
        let rendering = StallRecorder.enter("tile render")
        TileRenderer.context.render(piece, to: buffer)
        StallRecorder.leave("tile render", rendering)

        var result: [Region] = []
        // Counted one by one: how many times the detector runs is most of what finding costs.
        let running = StallRecorder.enter("detector run")
        let seen: [Region]
        do { seen = try await base.detect(in: Frame(pixelBuffer: buffer, time: frame.time)); StallRecorder.leave("detector run", running) } catch { StallRecorder.leave("detector run", running); throw error }
        for region in seen {
            let box = region.quad.boundingBox
            let edge: CGFloat = 0.012
            if let area,
               (box.minX < edge && tile.minX > area.minX + 0.5) || (box.maxX > 1 - edge && tile.maxX < area.maxX - 0.5)
                || (box.minY < edge && tile.minY > area.minY + 0.5) || (box.maxY > 1 - edge && tile.maxY < area.maxY - 0.5) {
                continue
            }
            func map(_ p: CGPoint) -> CGPoint {
                CGPoint(x: (tile.minX + p.x * tile.width) / size.width, y: (tile.minY + p.y * tile.height) / size.height)
            }
            result.append(Region(quad: Quad(topLeft: map(region.quad.topLeft), topRight: map(region.quad.topRight),
                                            bottomRight: map(region.quad.bottomRight), bottomLeft: map(region.quad.bottomLeft)),
                                 confidence: region.confidence))
        }
        return result
    }
}

/// One look at part of the frame that serves one or more known regions.
struct FollowWindow {
    var rect: CGRect
    var shrink: CGFloat
    var members: [Int]
}

/// Searches a large frame in real time by not looking everywhere at once.
///
/// Each frame it does three things with a base detector that works on small images:
/// - follows what it already knows about, by looking at a small window around each known region;
/// - glances at the whole frame, shrunk, every few frames, which finds anything large;
/// - scans a few full-size tiles, moving on to the next few each frame, which finds anything small within a cycle.
///
/// So the cost per frame is a handful of detector runs instead of dozens, and a region once found is seen every frame.
public actor AttentiveRegionDetector<Base: RegionDetector>: RegionDetector {
    public struct Settings: Sendable {
        /// Side of the square the base detector is shown, in pixels.
        public var tile: CGFloat = 608
        /// Full-size tiles scanned per frame, at least.
        public var scanTilesPerFrame = 2
        /// Detector runs to aim for per frame. Whatever following and glancing leave unused goes to scanning,
        /// so an empty road is searched faster than a busy one.
        public var runBudget = 8
        /// The shrunk whole-frame glance happens every this many frames.
        public var glanceEvery = 3
        /// How much the frame is shrunk for the glance.
        public var glanceShrink: CGFloat = 3
        /// At most this many known regions are followed.
        public var maximumFollowed = 12
        /// A known region not found again this many frames in a row is forgotten.
        public var patience = 3
        /// The detector runs on one frame in this many; on the others the last answer is repeated, which costs nothing.
        /// 1 runs it on every frame. Anything that refines regions afterwards still sees every frame.
        public var runEvery = 1
        /// On the frames in between (see `runEvery`), still follow what is already known, and leave only the glance
        /// and the scan for the full frames. A plate being read then has a fresh box on every frame for a run or two
        /// of the detector, instead of the box it had a frame ago.
        public var followsBetween = false
        /// On the frames in between, at most this many known regions are followed, the largest first; the rest keep
        /// the box they had. Following is what those frames cost, and with a street full of plates it is most of it.
        public var maximumFollowedBetween = 12
        /// Only this part of the frame is searched, normalized, top-left origin.
        public var regionOfInterest = CGRect(x: 0, y: 0, width: 1, height: 1)
        public init() {}
    }

    private let base: Base
    private var settings: Settings
    private var known: [(region: Region, misses: Int)] = []
    private var frameIndex = 0
    private var cursor = 0

    public init(base: Base, settings: Settings = Settings()) {
        self.base = base
        self.settings = settings
    }

    /// Changes how hard it looks from the next frame on: for when the phone is hot. See `HeatPolicy`.
    public func setEffort(runBudget: Int, maximumFollowedBetween: Int) {
        settings.runBudget = max(1, runBudget)
        settings.maximumFollowedBetween = max(1, maximumFollowedBetween)
    }

    /// How many times the base detector ran on the last frame.
    public private(set) var lastRunCount = 0

    private var lastAnswer: [Region] = []
    private var calls = 0

    public func detect(in frame: Frame) async throws -> [Region] {
        defer { calls += 1 }
        let between = settings.runEvery > 1 && calls % settings.runEvery != 0
        if between, !settings.followsBetween {
            lastRunCount = 0
            return lastAnswer
        }
        let size = frame.size
        let area = CGRect(x: settings.regionOfInterest.minX * size.width, y: settings.regionOfInterest.minY * size.height,
                          width: settings.regionOfInterest.width * size.width, height: settings.regionOfInterest.height * size.height).integral
        var found: [Region] = []
        var runs = 0

        // 1. Follow what is already known. Regions near each other and of similar size share one window,
        //    so a line of cars costs a few looks, not one per car.
        var windows: [FollowWindow] = []
        let followed = Array(known.prefix(between ? min(settings.maximumFollowed, settings.maximumFollowedBetween) : settings.maximumFollowed))
        // Known regions left alone this frame keep their box and are not counted as missed.
        let leftAlone = between ? Array(known.dropFirst(followed.count)) : []
        for (index, item) in followed.enumerated() {
            let box = item.region.quad.boundingBox
            let pixels = CGRect(x: box.minX * size.width, y: box.minY * size.height, width: box.width * size.width, height: box.height * size.height)
            // A window in which the region takes up about a third of the width, so there is room for it to move.
            let shrink = max(1, (max(pixels.width, pixels.height * 2) * 3 / settings.tile).rounded(.up))
            if let shared = windows.firstIndex(where: { $0.shrink == shrink && $0.rect.insetBy(dx: $0.rect.width * 0.12, dy: $0.rect.height * 0.12).contains(pixels) }) {
                windows[shared].members.append(index)
                continue
            }
            let side = settings.tile * shrink
            windows.append(FollowWindow(rect: CGRect(x: pixels.midX - side / 2, y: pixels.midY - side / 2, width: side, height: side), shrink: shrink, members: [index]))
        }
        var stillKnown: [(region: Region, misses: Int)] = []
        for window in windows {
            // A known region that now reaches the window's edge has outgrown the window; the glance will pick it up whole.
            let seen = try await TileRunner.run(base, on: frame, tile: window.rect, shrink: window.shrink, seams: area)
            runs += 1
            for member in window.members {
                let item = followed[member]
                let box = item.region.quad.boundingBox
                if let match = seen.max(by: { $0.quad.boundingBoxIoU(item.region.quad) < $1.quad.boundingBoxIoU(item.region.quad) }),
                   sameThing(match, item.region) || hypot(match.quad.center.x - item.region.quad.center.x, match.quad.center.y - item.region.quad.center.y) < box.width {
                    stillKnown.append((match, 0))
                } else if item.misses + 1 < settings.patience {
                    stillKnown.append((item.region, item.misses + 1))
                }
            }
            for region in seen { merge(region, into: &found) }
        }

        // 2. Glance at everything, shrunk.
        if !between, frameIndex % max(1, settings.glanceEvery) == 0 {
            let glance = TiledRegionDetector(base: base, tileSize: CGSize(width: settings.tile, height: settings.tile), overlap: 0.3,
                                             regionOfInterest: settings.regionOfInterest, shrink: settings.glanceShrink)
            for tile in glance.tiles(for: size) {
                for region in try await TileRunner.run(base, on: frame, tile: tile, shrink: settings.glanceShrink, seams: area) where !found.contains(where: { sameThing($0, region) }) {
                    found.append(region)
                }
                runs += 1
            }
        }

        // 3. Scan the next few full-size tiles.
        let grid = TiledRegionDetector(base: base, tileSize: CGSize(width: settings.tile, height: settings.tile), overlap: 0.3,
                                       regionOfInterest: settings.regionOfInterest).tiles(for: size)
        if !between, !grid.isEmpty {
            let spare = settings.runBudget - runs
            for _ in 0..<min(max(settings.scanTilesPerFrame, spare), grid.count) {
                let tile = grid[cursor % grid.count]
                cursor += 1
                for region in try await TileRunner.run(base, on: frame, tile: tile, shrink: 1, seams: area) where !found.contains(where: { sameThing($0, region) }) {
                    found.append(region)
                }
                runs += 1
            }
        }

        for item in leftAlone where !found.contains(where: { sameThing($0, item.region) }) { found.append(item.region) }
        // Remember everything seen now, plus known regions being given another chance.
        var next = found.map { region in (region: region, misses: leftAlone.first { $0.region == region }?.misses ?? 0) }
        for item in stillKnown where item.misses > 0 && !found.contains(where: { sameThing($0, item.region) }) {
            next.append(item)
        }
        known = next.sorted { $0.region.quad.boundingBox.width > $1.region.quad.boundingBox.width }
        if !between { frameIndex += 1 }
        lastRunCount = runs
        lastAnswer = found
        return found
    }

    public func reset() {
        known = []
        lastAnswer = []
        calls = 0
        frameIndex = 0
        cursor = 0
    }
}
