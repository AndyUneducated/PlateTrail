import Foundation

/// Hand-made annotation of one video: which plates a person can see, and when.
public struct GroundTruth: Codable, Sendable {
    public enum Readability: String, Codable, Sendable {
        /// A person can read every character on the paused frame without zooming.
        case clear
        /// A plate is there, but the annotator is not sure of the text. Excluded from every rate.
        case doubtful
        /// A plate is there and nobody could read it.
        case unreadable
    }

    public struct Plate: Codable, Sendable {
        public var text: String
        public var start: Double
        public var end: Double
        public var readability: Readability

        public init(text: String, start: Double, end: Double, readability: Readability) {
            self.text = text
            self.start = start
            self.end = end
            self.readability = readability
        }
    }

    public var video: String
    /// One of day-highway, day-city, dusk, night, rain.
    public var condition: String
    public var plates: [Plate]

    public init(video: String, condition: String, plates: [Plate]) {
        self.video = video
        self.condition = condition
        self.plates = plates
    }

    public struct LoadFailure: Error, CustomStringConvertible {
        public let file: String
        public let reason: String
        public var description: String { "Cannot use annotation file \(file): \(reason)" }
    }

    public static func load(_ url: URL) throws -> GroundTruth {
        do {
            let truth = try JSONDecoder().decode(GroundTruth.self, from: Data(contentsOf: url))
            for plate in truth.plates where plate.end < plate.start {
                throw LoadFailure(file: url.lastPathComponent, reason: "plate \(plate.text) ends before it starts")
            }
            return truth
        } catch let failure as LoadFailure {
            throw failure
        } catch {
            throw LoadFailure(file: url.lastPathComponent, reason: String(describing: error))
        }
    }
}
