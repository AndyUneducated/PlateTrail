import Foundation

/// Sounds being tried out before any is offered in the app. Each is synthesized here; nothing is sampled or copied from elsewhere.
public enum SoundSketches {
    public static let sampleRate = ConfirmationSound.sampleRate

    public struct Sketch: Sendable {
        public let name: String
        /// What it is meant to sound like.
        public let note: String
        public let samples: [Float]
    }

    /// One voice: a pitch that may glide, a loudness envelope and a tone colour.
    /// - Parameters:
    ///   - frequency: pitch in hertz at time `t` (seconds).
    ///   - loudness: 0...1 at time `t`.
    ///   - brightness: 0 is a pure tone; towards 1 adds overtones until it buzzes.
    static func voice(seconds: Double, brightness: Double = 0, frequency: (Double) -> Double, loudness: (Double) -> Double) -> [Float] {
        var phase = 0.0
        return (0..<Int(seconds * sampleRate)).map { index in
            let t = Double(index) / sampleRate
            phase += 2 * .pi * frequency(t) / sampleRate
            var value = sin(phase)
            if brightness > 0 {
                // A few overtones, each quieter than the last.
                value += brightness * (sin(2 * phase) / 2 + sin(3 * phase) / 3 + sin(4 * phase) / 4 + sin(5 * phase) / 5)
                value /= 1 + brightness
            }
            // A few milliseconds of fade in and out, so nothing clicks.
            let fade = min(1, t / 0.004) * min(1, (seconds - t) / 0.006)
            return Float(value * loudness(t) * fade)
        }
    }

    static func mix(_ parts: [Float]...) -> [Float] {
        let count = parts.map(\.count).max() ?? 0
        return (0..<count).map { i in parts.reduce(Float(0)) { $0 + ($1.indices.contains(i) ? $1[i] : 0) } }
    }

    static func silence(_ seconds: Double) -> [Float] { [Float](repeating: 0, count: Int(seconds * sampleRate)) }

    static func normalized(_ samples: [Float], peak: Float = 0.9) -> [Float] {
        let loudest = samples.map(abs).max() ?? 0
        return loudest > 0 ? samples.map { $0 / loudest * peak } : samples
    }

    public static let all: [Sketch] = [
        Sketch(name: "Drop", note: "one drop of water: short, clear, falling", samples: normalized(mix(
            voice(seconds: 0.13, frequency: { 1500 - 700 * min(1, $0 / 0.06) }, loudness: { exp(-$0 * 30) }),
            voice(seconds: 0.13, frequency: { 3000 - 1400 * min(1, $0 / 0.06) }, loudness: { 0.25 * exp(-$0 * 45) })))),

        Sketch(name: "Wood", note: "a wooden temple block: round and hollow", samples: normalized(mix(
            voice(seconds: 0.2, frequency: { _ in 540 }, loudness: { exp(-$0 * 34) }),
            voice(seconds: 0.2, frequency: { _ in 1310 }, loudness: { 0.45 * exp(-$0 * 70) }),
            voice(seconds: 0.03, frequency: { _ in 2900 }, loudness: { 0.3 * exp(-$0 * 220) })))),

        Sketch(name: "Two-tone", note: "two short rising notes", samples: normalized(
            voice(seconds: 0.1, frequency: { _ in 659.3 }, loudness: { exp(-$0 * 16) })
            + voice(seconds: 0.2, frequency: { _ in 987.8 }, loudness: { exp(-$0 * 12) }))),

        Sketch(name: "Bubble", note: "a bubble popping: a quick upward 'bwop'", samples: normalized(
            voice(seconds: 0.11, frequency: { 280 + 900 * pow($0 / 0.11, 1.6) }, loudness: { sin(.pi * min(1, $0 / 0.11)) * exp(-$0 * 6) }))),

        Sketch(name: "Coin", note: "picking something up: two quick high notes, the second ringing on", samples: normalized(
            voice(seconds: 0.07, brightness: 0.5, frequency: { _ in 987.8 }, loudness: { _ in 0.8 })
            + voice(seconds: 0.34, brightness: 0.5, frequency: { _ in 1318.5 }, loudness: { exp(-$0 * 9) }))),

        Sketch(name: "Boing", note: "a springy bounce: the pitch wobbles and settles", samples: normalized(
            // A spring let go: the pitch swings wide and fast at first, then the swing dies away while the note sinks a little.
            voice(seconds: 0.55, brightness: 0.25,
                  frequency: { t in (250 - 70 * t / 0.55) * (1 + 0.55 * exp(-t * 7) * sin(2 * .pi * 17 * t)) },
                  loudness: { exp(-$0 * 5.5) }))),

        Sketch(name: "Laser", note: "a toy ray gun: 'pew', falling fast", samples: normalized(
            voice(seconds: 0.2, brightness: 0.6, frequency: { 2600 * exp(-$0 * 13) + 180 }, loudness: { exp(-$0 * 9) }))),

        Sketch(name: "Whistle", note: "a slide whistle going up", samples: normalized(
            voice(seconds: 0.32, frequency: { t in (520 + 1100 * pow(t / 0.32, 1.3)) * (1 + 0.012 * sin(2 * .pi * 28 * t)) },
                  loudness: { sin(.pi * min(1, $0 / 0.32)) }))),

        Sketch(name: "Quack", note: "a duck, more or less: one nasal 'quack'", samples: normalized(
            // A buzzy note that dips in pitch, pulsed quickly to make it nasal, with a throatier copy underneath.
            mix(voice(seconds: 0.2, brightness: 1, frequency: { 520 - 190 * ($0 / 0.2) },
                      loudness: { t in (0.6 + 0.4 * sin(2 * .pi * 62 * t)) * sin(.pi * min(1, t / 0.2)) }),
                voice(seconds: 0.2, brightness: 1, frequency: { 1560 - 500 * ($0 / 0.2) },
                      loudness: { t in 0.35 * sin(.pi * min(1, t / 0.2)) })))),
    ]

    /// A sketch as a WAV file (16-bit mono).
    public static func wavData(_ samples: [Float]) -> Data {
        let pcm = (samples + [Float](repeating: 0, count: 2205)).map { Int16((max(-1, min(1, $0)) * 32767).rounded()) }
        let rate = UInt32(sampleRate), byteCount = UInt32(pcm.count * 2)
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
