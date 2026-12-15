import AppCore
import AVFAudio
import Observation
import UIKit

/// Plays the confirmation sound and the tap that goes with it.
@Observable
final class Feedback {
    @ObservationIgnored private var players: [ConfirmationSound: AVAudioPlayer] = [:]
    @ObservationIgnored private let haptic = UINotificationFeedbackGenerator()
    @ObservationIgnored private var sessionReady = false
    /// Why the last attempt to play made no sound, if it did not. Shown in Settings so a silent phone is not a mystery.
    private(set) var lastProblem: String?

    init() {
        for sound in ConfirmationSound.allCases {
            guard let data = sound.wavData(), let player = try? AVAudioPlayer(data: data) else { continue }
            player.prepareToPlay()
            players[sound] = player
        }
    }

    /// The sound is something the person chose to hear while driving, so it plays even with the ring switch on silent;
    /// choosing "Off" is how to silence it. It mixes with music and navigation from other apps instead of stopping them.
    private func prepareSession() {
        guard !sessionReady else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            sessionReady = true
        } catch {
            lastProblem = error.localizedDescription
        }
    }

    func play(_ sound: ConfirmationSound) {
        guard sound != .off else { lastProblem = nil; return }
        guard let player = players[sound] else { lastProblem = "No sound data for \(sound.rawValue)"; return }
        prepareSession()
        player.currentTime = 0
        if player.play() {
            lastProblem = AVAudioSession.sharedInstance().outputVolume == 0 ? String(localized: "The volume is turned all the way down.") : nil
        } else {
            sessionReady = false
            lastProblem = String(localized: "The sound could not be played.")
        }
    }

    func confirm(sound: ConfirmationSound, haptics: Bool) {
        play(sound)
        if haptics { haptic.notificationOccurred(.success) }
    }
}
