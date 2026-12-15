import Foundation

/// The short sound played when a plate is confirmed. Each is synthesized here; no audio files are shipped.
public enum ConfirmationSound: String, CaseIterable, Identifiable, Sendable, Codable {
    case off, tick, chime, radar, shutter

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .tick: "Tick"
        case .chime: "Chime"
        case .radar: "Radar"
        case .shutter: "Shutter"
        }
    }

    public static let sampleRate = 44_100.0

    /// Mono samples in -1...1 at `sampleRate`. Empty for `.off`.
    public func samples() -> [Float] {
        let rate = Self.sampleRate
        func tone(_ frequency: Double, seconds: Double, decay: Double, gain: Double = 0.8, sweepTo: Double? = nil) -> [Float] {
            let count = Int(seconds * rate)
            var phase = 0.0
            return (0..<count).map { index in
                let t = Double(index) / rate
                let f = sweepTo.map { frequency + ($0 - frequency) * t / seconds } ?? frequency
                phase += 2 * .pi * f / rate
                let attack = min(1, t / 0.004)
                return Float(sin(phase) * exp(-t * decay) * attack * gain)
            }
        }
        func silence(_ seconds: Double) -> [Float] { [Float](repeating: 0, count: Int(seconds * rate)) }
        func noise(seconds: Double, decay: Double, gain: Double) -> [Float] {
            // A fixed generator, so the sound is the same every time.
            var state: UInt64 = 0x9E3779B97F4A7C15
            return (0..<Int(seconds * rate)).map { index in
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let unit = Double(state >> 33) / Double(1 << 31) * 2 - 1
                let t = Double(index) / rate
                return Float(unit * exp(-t * decay) * gain)
            }
        }
        func mix(_ a: [Float], _ b: [Float]) -> [Float] {
            (0..<max(a.count, b.count)).map { (a.indices.contains($0) ? a[$0] : 0) + (b.indices.contains($0) ? b[$0] : 0) }
        }
        let raw: [Float]
        switch self {
        case .off: return []
        case .tick: raw = tone(1900, seconds: 0.06, decay: 70)
        case .chime: raw = mix(tone(880, seconds: 0.45, decay: 7, gain: 0.5), silence(0.09) + tone(1318.5, seconds: 0.4, decay: 7, gain: 0.5))
        case .radar: raw = tone(1500, seconds: 0.22, decay: 14, gain: 0.7, sweepTo: 900)
        case .shutter: raw = noise(seconds: 0.03, decay: 120, gain: 0.7) + silence(0.035) + noise(seconds: 0.05, decay: 80, gain: 0.6)
        }
        let peak = raw.map(abs).max() ?? 1
        return peak > 0.95 ? raw.map { $0 / peak * 0.95 } : raw
    }
}
