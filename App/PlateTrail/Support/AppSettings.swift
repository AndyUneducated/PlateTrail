import AppCore
import Foundation
import PlateKit
import Observation
import SwiftUI

/// Which camera and zoom to read plates with. Plates must be about 90 pixels wide to be read, so reach matters.
enum Lens: String, CaseIterable, Identifiable, Codable {
    case wide, wide2x, telephoto
    var id: String { rawValue }

    /// The figure on the round button.
    var factor: String {
        switch self {
        case .wide: "1"
        case .wide2x: "2"
        case .telephoto: "4"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .wide: "1× Wide"
        case .wide2x: "2× Standard"
        case .telephoto: "4× Telephoto"
        }
    }

    var hint: LocalizedStringKey {
        switch self {
        case .wide: "The widest view: sees the lanes beside you. Best in town and at lights."
        case .wide2x: "Reads the car ahead at a normal following distance, and still sees the next lane."
        case .telephoto: "Reads farthest. Best on the highway. Sees only straight ahead."
        }
    }

    /// Roughly how far ahead a plate can be read, in metres, from the M0 measurements.
    var reachMetres: Int {
        switch self {
        case .wide: 9
        case .wide2x: 18
        case .telephoto: 36
        }
    }

    /// Roughly how many lanes fit in the picture at that distance.
    var lanes: Int {
        switch self {
        case .wide: 3
        case .wide2x: 2
        case .telephoto: 1
        }
    }
}

/// How carefully plates are confirmed, and what happens to the ones that cannot be.
enum RecognitionMode: String, CaseIterable, Identifiable, Codable {
    /// Careful confirmation; plates not read in time are kept as pictures and read later.
    case steady
    /// Careful confirmation; plates not read are dropped.
    case confirmedOnly
    /// Quick confirmation; plates not read are kept as pictures.
    case most

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .steady: "Steady"
        case .confirmedOnly: "Confirmed only"
        case .most: "As many as possible"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .steady: "Only plates whose number was confirmed count. One that can't be read in time is kept as a picture and turned into text once it is read."
        case .confirmedOnly: "The cleanest list. A plate that can't be read is not kept."
        case .most: "Numbers appear sooner and more plates are recorded, but some will be wrong. Unread plates are kept as pictures."
        }
    }

    /// What actually happens, for the information button.
    var explanation: LocalizedStringKey {
        switch self {
        case .steady: "A plate is not read until it is large enough in the picture, because small plates are misread. Then each frame is read by a reader made only for plates, and a frame counts when that reader is sure of every character. The plate is recorded once four such frames agree and the phone's own text recognition, which works differently, has read the same number on three of them.\n\nThe phone's text recognition cannot read some plates at all. Those are recorded once eight frames running say the same, unless the number is all digits or has an I, O or Q in it: those are the ones most often wrong, and they always need the second opinion.\n\nA plate still unconfirmed after two seconds, or one that leaves the picture first, is saved as a picture. PlateTrail keeps trying to read it from its pictures; when two pictures give the same number, the picture becomes that number. Pictures are not counted as plates."
        case .confirmedOnly: "A plate is not read until it is large enough in the picture. Then each frame is read by a reader made only for plates, and a frame counts when that reader is sure of every character. The plate is recorded once four such frames agree and the phone's own text recognition has read the same number on three of them, or once eight frames running say the same (not for a number that is all digits or has an I, O or Q in it).\n\nA plate that never gets that far is dropped: no picture is saved. Use this when you want every entry to be a confirmed number and nothing else."
        case .most: "Plates are read from a little further away than in Steady. Each frame is read by a reader made only for plates, and a frame counts when that reader is sure of every character. The plate is recorded once three such frames agree. A number that is all digits or has an I, O or Q in it must also have been read the same by the phone's own text recognition once.\n\nThat is quicker, and on driving video it recorded about six plates for every five that Steady did.\n\nThe cost: the plate reader sometimes makes the same mistake on every frame, such as an X recorded as a W. In testing about five in a hundred records were wrong, against two in a hundred for Steady; this mode is held to no more than ten. Each record keeps its picture so you can check. Plates still unread are saved as pictures, and become numbers when two pictures agree."
        }
    }

    /// The name on the selector, where space is tight.
    var shortTitle: LocalizedStringKey {
        switch self {
        case .steady: "Steady"
        case .confirmedOnly: "Confirmed"
        case .most: "Most"
        }
    }

    // The figures below are the scoreboard's (docs/SCOREBOARD.md): driving clips, every plate a person can read, every
    // record checked against its picture. They are re-measured whenever the pipeline changes, and are kept here, in one place.

    /// Of the numbers recorded, the share that were right.
    var accuracyPercent: Int { self == .most ? Measured.relaxedAccuracy : Measured.steadyAccuracy }
    /// Of the plates that came into view, the share whose number was recorded.
    var recordedPercent: Int { self == .most ? Measured.relaxedRecorded : Measured.steadyRecorded }
    /// How soon a number appears once a plate is outlined, as a position on a bar: 0 slowest, 1 quickest.
    var speed: Double { self == .most ? 0.85 : 0.45 }
    var speedLabel: LocalizedStringKey { self == .most ? "Quicker" : "Slower" }

    enum Measured {
        // 25 driving clips replayed as the phone runs, in which a person can read 134 plates (docs/SCOREBOARD.md, 2026-12-26).
        // Steady: 80 of 82 judged records right; 68 of the 134 recorded.
        static let steadyAccuracy = 98, steadyRecorded = 51
        // Most: 118 of 125 judged records right; 88 of the 134 recorded.
        static let relaxedAccuracy = 94, relaxedRecorded = 66
        static let plates = 134
    }

    var collectsPictures: Bool { self != .confirmedOnly }
    var agreeingFrames: Int { self == .most ? 3 : 5 }
    /// What the mode comes to, shared with the bench (`SessionProfile`).
    var profile: SessionProfile {
        switch self {
        case .steady: .steady
        case .confirmedOnly: .confirmedOnly
        case .most: .most
        }
    }
}

/// The person's choices, kept across launches.
@Observable
final class AppSettings {
    var palette: Palette { didSet { defaults.set(palette.rawValue, forKey: "palette") } }
    var appearance: AppearanceMode { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    var sound: ConfirmationSound { didSet { defaults.set(sound.rawValue, forKey: "sound") } }
    var haptics: Bool { didSet { defaults.set(haptics, forKey: "haptics") } }
    var lens: Lens { didSet { defaults.set(lens.rawValue, forKey: "lens") } }
    var mode: RecognitionMode { didSet { defaults.set(mode.rawValue, forKey: "mode") } }
    /// Caps the camera's exposure time so that moving plates are not smeared. Off until it has been tried on the road:
    /// in poor light a short exposure gives a darker, noisier picture.
    var shortExposure: Bool { didSet { defaults.set(shortExposure, forKey: "shortExposure") } }
    /// Shows how far along a plate is, as a small percentage beside its outline. The outline closing in is always shown.
    var showLockProgress: Bool { didSet { defaults.set(showLockProgress, forKey: "showLockProgress") } }
    /// Shows frame rate and timings on the live screen, for tuning on a real phone.
    var showPerformance: Bool { didSet { defaults.set(showPerformance, forKey: "showPerformance") } }

    /// Keep the camera's pictures of each trip as films beside its log, for testing. Takes about 8 GB an hour.
    var keepsFootage: Bool { didSet { defaults.set(keepsFootage, forKey: "keepsFootage") } }
    /// Keeps a debug log with every trip from now on: what each frame cost and what each look at a plate read.
    /// On while the app is in pre-release, so that a drive that went badly can be looked into afterwards.
    var saveDebugLogs: Bool { didSet { defaults.set(saveDebugLogs, forKey: "saveDebugLogs") } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        palette = defaults.string(forKey: "palette").flatMap(Palette.init) ?? .amber
        appearance = defaults.string(forKey: "appearance").flatMap(AppearanceMode.init) ?? .system
        sound = defaults.string(forKey: "sound").flatMap(ConfirmationSound.init) ?? .tick
        haptics = defaults.object(forKey: "haptics") as? Bool ?? true
        lens = defaults.string(forKey: "lens").flatMap(Lens.init) ?? .wide2x
        mode = defaults.string(forKey: "mode").flatMap(RecognitionMode.init) ?? .steady
        shortExposure = defaults.object(forKey: "shortExposure") as? Bool ?? false
        showLockProgress = defaults.object(forKey: "showLockProgress") as? Bool ?? true
        showPerformance = defaults.object(forKey: "showPerformance") as? Bool ?? true
        keepsFootage = defaults.bool(forKey: "keepsFootage")
        saveDebugLogs = defaults.object(forKey: "saveDebugLogs") as? Bool ?? true
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension Color {
    init(_ rgb: RGB) {
        self.init(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

extension EnvironmentValues {
    @Entry var theme: Theme = Palette.amber.theme(dark: true)
}

/// Resolves the theme from the chosen palette and the effective light or dark appearance.
struct ThemedRoot<Content: View>: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content

    var body: some View {
        let theme = settings.palette.theme(dark: scheme == .dark)
        content
            .environment(\.theme, theme)
            .tint(Color(theme.accent))
            .foregroundStyle(Color(theme.primaryText))
    }
}
