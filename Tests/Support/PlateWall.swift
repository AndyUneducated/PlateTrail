import CoreGraphics
import Foundation
import RecognitionPipeline

/// A wall of made-up plates side by side, filmed in short shots with cuts between them: the scene where a followed region
/// slides from one plate onto its neighbour, or across a cut onto whatever plate sits where it was. Everything is drawn,
/// so the answers are known exactly.
public struct PlateWall: Sendable {
    public struct Plate: Sendable, Codable, Equatable {
        public var text: String
        public var state: String
        public var column: Int
        public var row: Int
        /// A little untidy, as plates nailed up by hand are: offsets in plate widths.
        public var dx: Double
        public var dy: Double
    }

    public struct Shot: Sendable, Codable, Equatable {
        public var start: Double
        public var column: Double
        public var row: Double
        /// Plate width in pixels at the start and the end of the shot: the camera moves in.
        public var widthFrom: Double
        public var widthTo: Double
        /// Columns a second the camera pans across the wall.
        public var pan: Double
    }

    public var plates: [Plate]
    public var shots: [Shot]
    public var columns: Int
    public var rows: Int
    public var seconds: Double
    public var size: CGSize
    /// Gap between plates, in plate widths.
    public var gap: Double

    static let states = ["CALIFORNIA", "TEXAS", "OREGON", "OHIO", "IOWA", "MAINE", "UTAH", "NEVADA", "GEORGIA", "INDIANA", "KANSAS", "IDAHO"]

    public init(seconds: Double, shotSeconds: Double, seed: UInt64, size: CGSize = CGSize(width: 1920, height: 1080),
                columns: Int = 48, rows: Int = 14, gap: Double = 0.1) {
        var random = SplitMix(seed: seed)
        self.columns = columns; self.rows = rows; self.seconds = seconds; self.size = size; self.gap = gap
        var used = Set<String>(), plates: [Plate] = []
        let letters = Array("ABCDEFGHJKLMNPRSTUVWXYZ"), digits = Array("0123456789")
        let formats = ["LLLDDDD", "DLLLDDD", "LLDDDDD", "LLLDDD", "DDDLLL", "DLLDDDD"]
        for row in 0..<rows {
            for column in 0..<columns {
                var text = ""
                repeat {
                    let format = formats[Int(random.next() % UInt64(formats.count))]
                    text = String(format.map { $0 == "L" ? letters[Int(random.next() % UInt64(letters.count))] : digits[Int(random.next() % 10)] })
                } while used.contains(text)
                used.insert(text)
                plates.append(Plate(text: text, state: Self.states[Int(random.next() % UInt64(Self.states.count))], column: column, row: row,
                                    dx: random.unit() * 0.06 - 0.03, dy: random.unit() * 0.06 - 0.03))
            }
        }
        self.plates = plates
        var shots: [Shot] = []
        var start = 0.0
        while start < seconds {
            let widthFrom = 150 + random.unit() * 60
            shots.append(Shot(start: start, column: 2 + random.unit() * Double(columns - 16), row: 1 + random.unit() * Double(rows - 9),
                              widthFrom: widthFrom, widthTo: widthFrom * (1.15 + random.unit() * 0.3), pan: 0.25 + random.unit() * 0.35))
            start += shotSeconds
        }
        self.shots = shots
    }

    /// Where each plate is at a moment of the clip, as quads in normalized coordinates (top-left origin).
    public func placed(at time: Double) -> [(plate: Plate, quad: Quad)] {
        guard let shot = shots.last(where: { $0.start <= time }) else { return [] }
        let next = shots.first(where: { $0.start > time })?.start ?? seconds
        let u = (time - shot.start) / max(0.001, next - shot.start)
        let width = shot.widthFrom + (shot.widthTo - shot.widthFrom) * u
        let pitchX = width * (1 + gap), height = width / 2, pitchY = height + width * gap
        // The wall point at the centre of the picture.
        let centreColumn = shot.column + shot.pan * (time - shot.start), centreRow = shot.row
        var out: [(Plate, Quad)] = []
        for plate in plates {
            let x = size.width / 2 + (Double(plate.column) - centreColumn + plate.dx) * pitchX
            let y = size.height / 2 + (Double(plate.row) - centreRow + plate.dy * 2) * pitchY
            let rect = CGRect(x: (x - width / 2) / size.width, y: (y - height / 2) / size.height, width: width / size.width, height: height / size.height)
            guard rect.maxX > -0.05, rect.minX < 1.05, rect.maxY > -0.05, rect.minY < 1.05 else { continue }
            out.append((plate, Quad(rect: rect)))
        }
        return out
    }

    /// Plates a person could read: wholly in the picture at 110 pixels wide or more for at least `minimumSeconds`.
    public func readable(fps: Double, minimumSeconds: Double = 0.8) -> [String] {
        var seen: [String: Int] = [:]
        var frame = 0
        while Double(frame) / fps < seconds {
            for (plate, quad) in placed(at: Double(frame) / fps) {
                let box = quad.boundingBox
                if box.minX > 0.01, box.maxX < 0.99, box.minY > 0.01, box.maxY < 0.99, box.width * size.width >= 110 { seen[plate.text, default: 0] += 1 }
            }
            frame += 1
        }
        return seen.filter { Double($0.value) / fps >= minimumSeconds }.keys.sorted()
    }
}

/// A small seeded generator, so the same seed always draws the same wall.
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
