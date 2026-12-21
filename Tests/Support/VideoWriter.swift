import AVFoundation
import CoreVideo
import Foundation

/// Writes pixel buffers to a temporary movie so file-based stages can be tested without real footage.
public enum VideoWriter {
    public static func write(
        frames: [CVPixelBuffer],
        fps: Int32 = 30,
        transform: CGAffineTransform = .identity
    ) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("platetrail-\(UUID().uuidString).mov")
        let width = CVPixelBufferGetWidth(frames[0]), height = CVPixelBufferGetHeight(frames[0])
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        input.transform = transform
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for (index, buffer) in frames.enumerated() {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
        return url
    }

    /// Writes `count` frames made one at a time by `make`, so a long clip never has to be held in memory.
    public static func write(count: Int, fps: Int32 = 30, make: @Sendable (Int) -> CVPixelBuffer) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("platetrail-\(UUID().uuidString).mov")
        let first = make(0)
        let width = CVPixelBufferGetWidth(first), height = CVPixelBufferGetHeight(first)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for index in 0..<count {
            let buffer = index == 0 ? first : make(index)
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
        return url
    }

    public static func solid(width: Int, height: Int, gray: UInt8) -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        memset(CVPixelBufferGetBaseAddress(buffer!), Int32(gray), CVPixelBufferGetDataSize(buffer!))
        // Opaque: every fourth byte is alpha.
        let bytes = CVPixelBufferGetBaseAddress(buffer!)!.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer!)
        for y in 0..<height { for x in 0..<width { bytes[y * stride + x * 4 + 3] = 255 } }
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        return buffer!
    }
}
