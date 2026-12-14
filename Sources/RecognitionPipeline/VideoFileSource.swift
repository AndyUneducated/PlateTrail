import AVFoundation
import CoreVideo

/// Reads a movie file frame by frame, upright, as fast as the consumer asks for them.
public struct VideoFileSource: FrameSource {
    public enum Failure: Error, CustomStringConvertible {
        case noVideoTrack(URL)
        case cannotRead(URL, String)

        public var description: String {
            switch self {
            case let .noVideoTrack(url): "No video track in \(url.lastPathComponent)"
            case let .cannotRead(url, reason): "Cannot read \(url.lastPathComponent): \(reason)"
            }
        }
    }

    public let url: URL
    public let stride: Int

    /// - Parameter stride: deliver every `stride`-th frame.
    public init(url: URL, stride: Int = 1) {
        self.url = url
        self.stride = max(1, stride)
    }

    public var nominalFrameRate: Double {
        get async throws {
            guard let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first else {
                throw Failure.noVideoTrack(url)
            }
            return Double(try await track.load(.nominalFrameRate))
        }
    }

    public func frames() -> AsyncThrowingStream<Frame, Error> {
        let reader = Reader(url: url, stride: stride)
        return AsyncThrowingStream { try await reader.next() }
    }

    /// Pull-based so a slow consumer never makes frames pile up in memory.
    private actor Reader {
        typealias Provider = AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>

        let url: URL
        let stride: Int
        var reader: AVAssetReader?
        var provider: Provider?
        var index = 0

        init(url: URL, stride: Int) {
            self.url = url
            self.stride = stride
        }

        func next() async throws -> Frame? {
            if reader == nil { try await open() }
            guard let provider else { return nil }
            do {
                while let sample = try await provider.next() {
                    defer { index += 1 }
                    guard index % stride == 0 else { continue }
                    let time = sample.presentationTimeStamp.seconds
                    let frame: Frame? = sample.withUnsafeSampleBuffer { buffer in
                        buffer.imageBuffer.map { Frame(pixelBuffer: $0, time: time) }
                    }
                    if let frame { return frame }
                }
            } catch {
                throw Failure.cannotRead(url, error.localizedDescription)
            }
            return nil
        }

        private func open() async throws {
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw Failure.cannotRead(url, "file does not exist")
            }
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            guard !tracks.isEmpty else { throw Failure.noVideoTrack(url) }
            let reader = try AVAssetReader(asset: asset)
            // A video composition applies the track's rotation, so frames always come out upright.
            let output = AVAssetReaderVideoCompositionOutput(
                videoTracks: tracks,
                videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            )
            output.videoComposition = try await AVVideoComposition.videoComposition(withPropertiesOf: asset)
            let provider = reader.outputProvider(for: output)
            do {
                try reader.start()
            } catch {
                throw Failure.cannotRead(url, error.localizedDescription)
            }
            self.reader = reader
            self.provider = provider
        }
    }
}
