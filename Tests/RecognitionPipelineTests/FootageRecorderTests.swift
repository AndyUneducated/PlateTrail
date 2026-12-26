import CoreVideo
import Foundation
import Testing
import TestSupport
@testable import RecognitionPipeline

@Suite struct FootageRecorderTests {
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    private func frames(in film: URL) async throws -> Int {
        for _ in 0..<60 {
            var count = 0
            do {
                for try await _ in VideoFileSource(url: film, stride: 1).frames() { count += 1 }
                if count > 0 { return count }
            } catch {}
            try await Task.sleep(for: .milliseconds(100))
        }
        return 0
    }

    @Test func tenFramesASecondAreKeptAndATurnStartsANewFilm() async throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorder = FootageRecorder(folder: folder, freeRoom: { _ in nil })
        for index in 0..<30 {
            recorder.add(VideoWriter.solid(width: 640, height: 360, gray: 90), at: Double(index) / 30)
            try await Task.sleep(for: .milliseconds(33))
        }
        for index in 30..<45 {
            recorder.add(VideoWriter.solid(width: 360, height: 640, gray: 90), at: Double(index) / 30)
            try await Task.sleep(for: .milliseconds(33))
        }
        recorder.finish()
        recorder.add(VideoWriter.solid(width: 360, height: 640, gray: 90), at: 9)
        let first = try await frames(in: folder.appendingPathComponent("footage-1.mov"))
        let second = try await frames(in: folder.appendingPathComponent("footage-2.mov"))
        #expect((6...10).contains(first), "\(first)")
        #expect((3...5).contains(second), "\(second)")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("footage-3.mov").path))
    }

    @Test func aNearlyFullPhoneIsNotFilled() {
        let folder = folder()
        let recorder = FootageRecorder(folder: folder, freeRoom: { _ in FootageRecorder.roomKept - 1 })
        recorder.add(VideoWriter.solid(width: 640, height: 360, gray: 90), at: 0)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}
