import AppCore
import AVFAudio
import Observation
import UIKit

/// Plays the confirmation sound and the tap that goes with it.
@Observable
final class Feedback {
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private let format = AVAudioFormat(standardFormatWithSampleRate: ConfirmationSound.sampleRate, channels: 1)!
    @ObservationIgnored private var buffers: [ConfirmationSound: AVAudioPCMBuffer] = [:]
    @ObservationIgnored private let haptic = UINotificationFeedbackGenerator()

    init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        for sound in ConfirmationSound.allCases where sound != .off {
            let samples = sound.samples()
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { continue }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            samples.withUnsafeBufferPointer { source in
                buffer.floatChannelData![0].update(from: source.baseAddress!, count: samples.count)
            }
            buffers[sound] = buffer
        }
    }

    /// Mixes with music or navigation from other apps and stays quiet when the ring switch is off.
    private func startIfNeeded() {
        guard !engine.isRunning else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()
    }

    func play(_ sound: ConfirmationSound) {
        guard let buffer = buffers[sound] else { return }
        startIfNeeded()
        guard engine.isRunning else { return }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
        player.play()
    }

    func confirm(sound: ConfirmationSound, haptics: Bool) {
        play(sound)
        if haptics { haptic.notificationOccurred(.success) }
    }
}
