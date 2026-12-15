import Foundation

/// The short sound played when a plate is confirmed. Each is synthesized here; no audio files are shipped.
public enum ConfirmationSound: String, CaseIterable, Identifiable, Sendable, Codable {
    case off, tick, chime, radar, shutter
    case drop, wood, twoTone, bubble, coin, boing, laser, whistle, quack

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .tick: "Tick"
        case .chime: "Chime"
        case .radar: "Radar"
        case .shutter: "Shutter"
        case .drop: "Drop"
        case .wood: "Wood"
        case .twoTone: "Two-tone"
        case .bubble: "Bubble"
        case .coin: "Coin"
        case .boing: "Boing"
        case .laser: "Laser"
        case .whistle: "Whistle"
        case .quack: "Quack"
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
        case .drop, .wood, .twoTone, .bubble, .coin, .boing, .laser, .whistle, .quack:
            // The playful ones are built from gliding, wobbling voices: see SoundSketches.
            return SoundSketches.all.first { $0.name == displayName }?.samples ?? []
        // Two partials and a slower fade: the first version was over in 20 ms and easy to miss in a car.
        case .tick: raw = mix(tone(1900, seconds: 0.11, decay: 32, gain: 0.7), tone(950, seconds: 0.11, decay: 40, gain: 0.35))
        case .chime: raw = mix(tone(880, seconds: 0.45, decay: 7, gain: 0.5), silence(0.09) + tone(1318.5, seconds: 0.4, decay: 7, gain: 0.5))
        case .radar: raw = tone(1500, seconds: 0.22, decay: 14, gain: 0.7, sweepTo: 900)
        case .shutter: raw = noise(seconds: 0.03, decay: 120, gain: 0.7) + silence(0.035) + noise(seconds: 0.05, decay: 80, gain: 0.6)
        }
        let peak = raw.map(abs).max() ?? 1
        return peak > 0.95 ? raw.map { $0 / peak * 0.95 } : raw
    }
}

extension ConfirmationSound {
    /// The sound as a complete WAV file (16-bit mono), ready for any audio player. Nil for `.off`.
    public func wavData() -> Data? {
        let samples = samples()
        guard !samples.isEmpty else { return nil }
        // A little silence at the end, so players that stop a hair early do not clip the tail.
        let pcm = (samples + [Float](repeating: 0, count: 2205)).map { Int16((max(-1, min(1, $0)) * 32767).rounded()) }
        let rate = UInt32(Self.sampleRate), byteCount = UInt32(pcm.count * 2)
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); append(36 + byteCount)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(rate); append(rate * 2); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(byteCount)
        for sample in pcm { append(sample) }
        return data
    }
}
