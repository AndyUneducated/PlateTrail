import CoreGraphics
import Foundation
import Testing
import TestSupport
@testable import RecognitionPipeline

@Suite struct VideoFileSourceTests {
    static func movie(transform: CGAffineTransform = .identity) async throws -> URL {
        let frames = (0..<60).map { VideoWriter.solid(width: 320, height: 240, gray: UInt8($0 * 4)) }
        return try await VideoWriter.write(frames: frames, transform: transform)
    }

    @Test func deliversEveryFrameInOrder() async throws {
        let url = try await Self.movie()
        defer { try? FileManager.default.removeItem(at: url) }
        var times: [Double] = []
        for try await frame in VideoFileSource(url: url).frames() {
            times.append(frame.time)
            #expect(frame.size == CGSize(width: 320, height: 240))
        }
        #expect(times.count == 60)
        #expect(times == times.sorted())
        #expect(abs(times[30] - 1.0) < 0.02)
    }

    @Test func strideSkipsFrames() async throws {
        let url = try await Self.movie()
        defer { try? FileManager.default.removeItem(at: url) }
        var count = 0
        for try await _ in VideoFileSource(url: url, stride: 10).frames() { count += 1 }
        #expect(count == 6)
    }

    @Test func rotatedVideoComesOutUpright() async throws {
        let url = try await Self.movie(transform: CGAffineTransform(rotationAngle: .pi / 2))
        defer { try? FileManager.default.removeItem(at: url) }
        var sizes: Set<[CGFloat]> = []
        for try await frame in VideoFileSource(url: url, stride: 20).frames() { sizes.insert([frame.size.width, frame.size.height]) }
        #expect(sizes == [[240, 320]])
    }

    @Test func frameRateIsReported() async throws {
        let url = try await Self.movie()
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(abs(try await VideoFileSource(url: url).nominalFrameRate - 30) < 0.5)
    }

    @Test func missingFileThrows() async {
        await #expect(throws: VideoFileSource.Failure.self) {
            for try await _ in VideoFileSource(url: URL(fileURLWithPath: "/nonexistent/x.mov")).frames() {}
        }
    }
}
