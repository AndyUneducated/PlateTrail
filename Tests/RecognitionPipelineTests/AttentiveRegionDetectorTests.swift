import CoreGraphics
import CoreVideo
import Foundation
import Testing
import TestSupport
@testable import RecognitionPipeline

/// Finds a bright square on a dark frame, wherever in its input the square is, and counts how often it is asked.
private final class BrightSquareDetector: RegionDetector, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var runs: Int { lock.withLock { count } }

    func detect(in frame: Frame) async throws -> [Region] {
        lock.withLock { count += 1 }
        let buffer = frame.pixelBuffer
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), stride = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in Swift.stride(from: 0, to: height, by: 2) {
            for x in Swift.stride(from: 0, to: width, by: 2) where bytes[y * stride + x * 4 + 1] > 200 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return [] }
        return [Region(quad: Quad(rect: CGRect(x: CGFloat(minX) / CGFloat(width), y: CGFloat(minY) / CGFloat(height),
                                               width: CGFloat(maxX - minX + 2) / CGFloat(width), height: CGFloat(maxY - minY + 2) / CGFloat(height))), confidence: 1)]
    }
}

/// A dark 3840x2160 frame with one bright rectangle.
private func frame(squareAt origin: CGPoint?, size: CGSize = CGSize(width: 120, height: 60), time: Double) -> Frame {
    let buffer = VideoWriter.solid(width: 3840, height: 2160, gray: 20)
    if let origin {
        CVPixelBufferLockBaseAddress(buffer, [])
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        for y in Int(origin.y)..<Int(origin.y + size.height) {
            for x in Int(origin.x)..<Int(origin.x + size.width) {
                for c in 0..<3 { bytes[y * stride + x * 4 + c] = 255 }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
    }
    return Frame(pixelBuffer: buffer, time: time)
}

@Suite struct AttentiveRegionDetectorTests {
    @Test func aSmallThingIsFoundWithinOneScanCycleAndThenSeenEveryFrame() async throws {
        let base = BrightSquareDetector()
        var settings = AttentiveRegionDetector<BrightSquareDetector>.Settings()
        settings.glanceEvery = 1_000_000   // only the tile scan can find it
        settings.scanTilesPerFrame = 4
        settings.runBudget = 4
        let detector = AttentiveRegionDetector(base: base, settings: settings)
        var firstSeen: Int?
        var seenAfter = 0, framesAfter = 0
        for index in 0..<40 {
            let regions = try await detector.detect(in: frame(squareAt: CGPoint(x: 2900 + index * 4, y: 1500), time: Double(index) / 30))
            if !regions.isEmpty, firstSeen == nil { firstSeen = index }
            if let firstSeen, index > firstSeen { framesAfter += 1; if !regions.isEmpty { seenAfter += 1 } }
        }
        let found = try #require(firstSeen)
        #expect(found < 20, "a full-size scan of a 4K frame should come round within twenty frames")
        #expect(seenAfter == framesAfter, "once found, a region is followed in every frame")
    }

    @Test func theCostPerFrameIsAHandfulOfRunsNotDozens() async throws {
        let base = BrightSquareDetector()
        let detector = AttentiveRegionDetector(base: base)
        for index in 0..<30 { _ = try await detector.detect(in: frame(squareAt: CGPoint(x: 1800, y: 1200), time: Double(index) / 30)) }
        // Scanning every full-size tile of a 4K frame every frame would be about 50 runs per frame.
        #expect(Double(base.runs) / 30 <= 9)
    }

    @Test func aLargeThingIsFoundByTheGlanceAtOnce() async throws {
        let detector = AttentiveRegionDetector(base: BrightSquareDetector())
        let regions = try await detector.detect(in: frame(squareAt: CGPoint(x: 1500, y: 900), size: CGSize(width: 400, height: 200), time: 0))
        #expect(regions.count == 1)
        let box = try #require(regions.first?.quad.boundingBox)
        #expect(abs(box.width * 3840 - 400) < 40 && abs(box.minX * 3840 - 1500) < 30)
    }

    @Test func somethingThatVanishesIsForgotten() async throws {
        let detector = AttentiveRegionDetector(base: BrightSquareDetector())
        for index in 0..<12 { _ = try await detector.detect(in: frame(squareAt: CGPoint(x: 1800, y: 1200), time: Double(index) / 30)) }
        var last: [Region] = [Region(quad: Quad(rect: .zero), confidence: 0)]
        for index in 12..<24 { last = try await detector.detect(in: frame(squareAt: nil, time: Double(index) / 30)) }
        #expect(last.isEmpty)
        let runs = await detector.lastRunCount
        #expect(runs <= 9, "nothing is being followed any more; only the budgeted scan remains")
    }

    @Test func theFollowedPositionTracksTheThing() async throws {
        let detector = AttentiveRegionDetector(base: BrightSquareDetector())
        var last: CGRect = .zero
        for index in 0..<30 {
            let x = 1000 + index * 25
            if let box = try await detector.detect(in: frame(squareAt: CGPoint(x: x, y: 1100), time: Double(index) / 30)).first?.quad.boundingBox { last = box }
        }
        #expect(abs(last.minX * 3840 - 1725) < 12)
        #expect(abs(last.width * 3840 - 120) < 12)
    }
}


/// Finds every bright rectangle on a dark frame and counts how often it is asked.
private final class ManySquaresDetector: RegionDetector, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var runs: Int { lock.withLock { count } }

    func detect(in frame: Frame) async throws -> [Region] {
        lock.withLock { count += 1 }
        let buffer = frame.pixelBuffer
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), stride = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        func bright(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < width && y < height && bytes[y * stride + x * 4 + 1] > 200 }
        var regions: [Region] = []
        // A top-left corner is a bright pixel with dark above and to the left.
        for y in 0..<height {
            // Nothing drawn is narrower than 30 pixels here, so a row dark at every tenth pixel is dark.
            guard Swift.stride(from: 0, to: width, by: 10).contains(where: { bright($0, y) }) else { continue }
            for x in 0..<width where bright(x, y) && !bright(x - 1, y) && !bright(x, y - 1) {
                var right = x, bottom = y
                while bright(right + 1, y) { right += 1 }
                while bright(x, bottom + 1) { bottom += 1 }
                regions.append(Region(quad: Quad(rect: CGRect(x: CGFloat(x) / CGFloat(width), y: CGFloat(y) / CGFloat(height),
                                                              width: CGFloat(right - x + 1) / CGFloat(width), height: CGFloat(bottom - y + 1) / CGFloat(height))), confidence: 1))
            }
        }
        return regions
    }
}

@Suite struct AttentiveCrowdTests {
    /// Eight rectangles in two rows, like plates on cars stopped at a light.
    func crowd(time: Double) -> Frame { Frame(pixelBuffer: Self.picture.buffer, time: time) }

    private struct Picture: @unchecked Sendable { let buffer: CVPixelBuffer }
    /// Drawn once: nothing here changes a frame.
    private static let picture: Picture = {
        let buffer = VideoWriter.solid(width: 3840, height: 2160, gray: 20)
        CVPixelBufferLockBaseAddress(buffer, [])
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        for row in 0..<2 {
            for column in 0..<4 {
                let ox = 700 + column * 640, oy = 1100 + row * 420
                for y in oy..<(oy + 60) { for x in ox..<(ox + 120) { for c in 0..<3 { bytes[y * stride + x * 4 + c] = 255 } } }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return Picture(buffer: buffer)
    }()

    @Test func aCrowdIsAllFoundAndThenAllFollowedEveryFrame() async throws {
        let base = ManySquaresDetector()
        let detector = AttentiveRegionDetector(base: base)
        var counts: [Int] = []
        for index in 0..<30 { counts.append(try await detector.detect(in: crowd(time: Double(index) / 30)).count) }
        #expect(counts.last == 8)
        #expect(counts.suffix(10).allSatisfy { $0 == 8 }, "all eight are seen in every later frame: \\(counts)")
        #expect((counts.firstIndex(of: 8) ?? 99) < 20)
    }

    @Test func followingACrowdStaysWithinAFewRunsPerFrame() async throws {
        let base = ManySquaresDetector()
        let detector = AttentiveRegionDetector(base: base)
        for index in 0..<30 { _ = try await detector.detect(in: crowd(time: Double(index) / 30)) }
        let before = base.runs
        for index in 30..<40 { _ = try await detector.detect(in: crowd(time: Double(index) / 30)) }
        // Eight regions followed, a glance some frames, at least two scan tiles: about a dozen runs, never one per tile.
        #expect(Double(base.runs - before) / 10 <= 13)
    }
}

@Suite struct AttentiveSkippingTests {
    @Test func runningOnEveryOtherFrameHalvesTheWorkAndStillAnswersEveryFrame() async throws {
        let base = ManySquaresDetector()
        var settings = AttentiveRegionDetector<ManySquaresDetector>.Settings()
        settings.runEvery = 2
        let detector = AttentiveRegionDetector(base: base, settings: settings)
        let everyFrame = AttentiveRegionDetector(base: ManySquaresDetector())
        let crowd = AttentiveCrowdTests()
        var answers: [Int] = [], reference: [Int] = []
        for index in 0..<40 {
            answers.append(try await detector.detect(in: crowd.crowd(time: Double(index) / 30)).count)
            reference.append(try await everyFrame.detect(in: crowd.crowd(time: Double(index) / 30)).count)
        }
        #expect(answers.suffix(10).allSatisfy { $0 == 8 }, "every frame gets an answer, also the skipped ones: \(answers)")
        // On a skipped frame the answer is the one from the frame before.
        for index in stride(from: 1, to: 40, by: 2) { #expect(answers[index] == answers[index - 1]) }
        let skippedRuns = await detector.lastRunCount
        #expect(skippedRuns == 0, "the last frame was a skipped one")
    }
}

@Suite struct AttentiveFollowingBetweenTests {
    /// A square moving 50 pixels a frame. With the detector repeating its last answer on every other frame the box is
    /// a frame old on those frames; following in between gives a fresh box for one small look.
    @Test func followingBetweenFramesKeepsTheBoxOnAMovingThing() async throws {
        var stale = AttentiveRegionDetector<BrightSquareDetector>.Settings()
        stale.runEvery = 2
        var fresh = stale
        fresh.followsBetween = true
        let repeating = AttentiveRegionDetector(base: BrightSquareDetector(), settings: stale)
        let following = AttentiveRegionDetector(base: BrightSquareDetector(), settings: fresh)
        var staleError = 0.0, freshError = 0.0, runsBetween = 0
        for index in 0..<40 {
            let x = 800 + index * 50
            let scene = frame(squareAt: CGPoint(x: x, y: 1100), time: Double(index) / 30)
            let old = try await repeating.detect(in: scene).first?.quad.boundingBox
            let new = try await following.detect(in: scene).first?.quad.boundingBox
            // The frames in between, once the square has been found.
            guard index % 2 == 1, index > 20 else { continue }
            staleError = max(staleError, abs(Double(old?.minX ?? 0) * 3840 - Double(x)))
            freshError = max(freshError, abs(Double(new?.minX ?? 0) * 3840 - Double(x)))
            runsBetween = max(runsBetween, await following.lastRunCount)
        }
        #expect(staleError > 40, "the repeated answer is a frame behind: \(staleError)")
        #expect(freshError < 12, "the followed box is on the square: \(freshError)")
        #expect(runsBetween == 1, "and it cost one look: \(runsBetween)")
    }
}
