import CoreGraphics
import Foundation
import PlateKit
import RecognitionPipeline

/// Cut-outs from driving footage of everything that reads as a plate number, for teaching the verifier.
///
/// The verifier was taught from photographs, and on the road it lets through things photographs rarely show: exit
/// signs, street names, lettering on lorries. This walks a video and keeps the verifier's own view of every region
/// that reads as a plate number, whether the detector marked it or it is lettering found elsewhere in the frame.
/// Nothing here knows which are plates; a person sorts them afterwards.
public enum Harvest {
    public struct Row: Codable, Sendable {
        public var file: String
        public var frame: Int
        public var time: Double
        /// "mark" for a region the detector marked, "lettering" for text found elsewhere in the frame.
        public var kind: String
        public var width: Int
        public var text: String
        /// How much the verifier in use takes it for a plate, when one is given.
        public var plateConfidence: Float?
    }

    /// - Parameter letteringEvery: lettering is looked for on every this-many-th of the frames visited; it is slow.
    public static func run(video: URL, stride: Int, letteringEvery: Int, detector: any RegionDetector, config: PlateConfig, verifier: PlateVerifier?,
                           minimumWidth: Double = 60, dump: URL) async throws -> [Row] {
        var rows: [Row] = []
        var reading = config
        reading.minimumReadingWidth = nil
        let reader = PlateTextRecognizer(config: reading), lines = TextLineDetector()
        let name = video.deletingPathExtension().lastPathComponent
        var visited = 0
        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            defer { visited += 1 }
            let number = visited * stride
            var taken: [CGRect] = []
            func keep(_ quad: Quad, text: String, kind: String, index: Int) async throws {
                guard let look = PlateVerifier.cutOut(quad, from: frame.pixelBuffer) else { return }
                let file = "\(name)_\(number)_\(kind.prefix(1))\(index).jpg"
                var row = Row(file: file, frame: number, time: frame.time, kind: kind, width: Int(Double(quad.boundingBox.width) * Double(frame.size.width)), text: text)
                if let verifier { row.plateConfidence = try await verifier.plateConfidence(look) }
                StillExperiment.write(look, to: dump.appendingPathComponent(file))
                rows.append(row)
            }
            for (index, region) in try await detector.detect(in: frame).enumerated() {
                let box = region.quad.boundingBox
                guard Double(box.width) * Double(frame.size.width) >= minimumWidth, let text = try await reader.recognize(region, in: frame)?.text else { continue }
                taken.append(box)
                try await keep(region.quad, text: text, kind: "mark", index: index)
            }
            guard visited % letteringEvery == 0 else { continue }
            for (index, line) in try await lines.detect(in: frame).enumerated() {
                let quad = line.quad.scaled(width: 1.25, height: 1.9).clampedToImage
                let box = quad.boundingBox
                guard Double(box.width) * Double(frame.size.width) >= minimumWidth, config.aspectRatioRange.contains(Double(quad.aspectRatio(imageSize: frame.size))),
                      !taken.contains(where: { FalseFindExperiment.overlap(box, $0) > 0.3 }),
                      let text = try await reader.recognize(Region(quad: quad, confidence: line.confidence), in: frame)?.text else { continue }
                taken.append(box)
                try await keep(quad, text: text, kind: "lettering", index: index)
            }
        }
        return rows
    }

    /// One thing the detector went on marking from frame to frame, with its clearest view.
    public struct Track: Codable, Sendable {
        public var id: Int
        /// The cut-out kept: the widest view of it.
        public var file: String
        public var width: Int
        public var firstTime: Double
        public var lastTime: Double
        /// How many of the frames visited it was marked in.
        public var views: Int
        /// What it read as, most often first; empty when it never read as a plate number.
        public var texts: [String]
        public var plateConfidence: Float?
    }

    /// Everything the detector marks in a video, followed from frame to frame, for counting the plates a person can read.
    ///
    /// A mark is taken for the same thing as one in the frames just before when the two boxes overlap. For each thing
    /// the widest view is written out, flattened and with a little of its surroundings, at `outputHeight` pixels high.
    public static func tracks(video: URL, stride: Int, detector: any RegionDetector, config: PlateConfig, verifier: PlateVerifier?,
                              minimumWidth: Double = 60, outputHeight: Int = 220, dump: URL, everyLook: URL? = nil) async throws -> [Track] {
        struct Open { var track: Track; var box: CGRect; var visit: Int; var counts: [String: Int] }
        var open: [Open] = [], done: [Track] = []
        var reading = config
        reading.minimumReadingWidth = nil
        let reader = PlateTextRecognizer(config: reading)
        let name = video.deletingPathExtension().lastPathComponent
        var visited = 0, next = 0
        func close(_ o: Open) -> Track {
            var t = o.track
            t.texts = o.counts.sorted { $0.value > $1.value }.map(\.key)
            return t
        }
        for try await frame in VideoFileSource(url: video, stride: stride).frames() {
            defer { visited += 1 }
            for region in try await detector.detect(in: frame) {
                let box = region.quad.boundingBox
                let width = Double(box.width) * Double(frame.size.width)
                guard width >= minimumWidth else { continue }
                let text = try await reader.recognize(region, in: frame)?.text
                var index = open.firstIndex { $0.visit < visited && FalseFindExperiment.overlap($0.box, box) > 0.2 }
                if index == nil {
                    next += 1
                    open.append(Open(track: Track(id: next, file: "\(name)_t\(next).jpg", width: 0, firstTime: frame.time, lastTime: frame.time, views: 0, texts: []), box: box, visit: visited, counts: [:]))
                    index = open.count - 1
                }
                open[index!].box = box
                open[index!].visit = visited
                open[index!].track.views += 1
                open[index!].track.lastTime = frame.time
                if let text { open[index!].counts[text, default: 0] += 1 }
                // Every view 100 pixels wide or more, cut as the reader is shown it, for comparing readers on the same pictures.
                if let everyLook, width >= 100, let tight = PerspectiveCropper.crop(region.quad, from: frame.pixelBuffer, outputHeight: config.cropHeight) {
                    StillExperiment.write(tight, to: everyLook.appendingPathComponent("\(name)_t\(open[index!].track.id)_\(visited).jpg"))
                }
                if Int(width) > open[index!].track.width,
                   let look = PerspectiveCropper.crop(region.quad.scaled(width: 1.3, height: 1.5).clampedToImage, from: frame.pixelBuffer, outputHeight: outputHeight) {
                    open[index!].track.width = Int(width)
                    StillExperiment.write(look, to: dump.appendingPathComponent(open[index!].track.file))
                    if let verifier, let cut = PlateVerifier.cutOut(region.quad, from: frame.pixelBuffer) { open[index!].track.plateConfidence = try await verifier.plateConfidence(cut) }
                }
            }
            // A thing not marked for four visits is gone.
            done += open.filter { visited - $0.visit >= 4 }.map(close)
            open.removeAll { visited - $0.visit >= 4 }
        }
        return (done + open.map(close)).sorted { $0.id < $1.id }
    }
}
