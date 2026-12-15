import AppCore
import Foundation
import Observation
import SwiftUI

/// Which camera and zoom to read plates with. Plates must be about 90 pixels wide to be read, so reach matters.
enum Lens: String, CaseIterable, Identifiable, Codable {
    case wide, wide2x, telephoto
    var id: String { rawValue }
    var displayName: LocalizedStringKey {
        switch self {
        case .wide: "1× — widest view, reads to about 9 m"
        case .wide2x: "2× — reads to about 18 m"
        case .telephoto: "Telephoto — reads farthest, narrow view"
        }
    }
    var shortName: String {
        switch self {
        case .wide: "1×"
        case .wide2x: "2×"
        case .telephoto: "Tele"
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
    /// Shows how far along a plate is, as a small percentage beside its outline. The outline closing in is always shown.
    var showLockProgress: Bool { didSet { defaults.set(showLockProgress, forKey: "showLockProgress") } }
    /// Shows frame rate and timings on the live screen, for tuning on a real phone.
    var showPerformance: Bool { didSet { defaults.set(showPerformance, forKey: "showPerformance") } }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        palette = defaults.string(forKey: "palette").flatMap(Palette.init) ?? .amber
        appearance = defaults.string(forKey: "appearance").flatMap(AppearanceMode.init) ?? .system
        sound = defaults.string(forKey: "sound").flatMap(ConfirmationSound.init) ?? .tick
        haptics = defaults.object(forKey: "haptics") as? Bool ?? true
        lens = defaults.string(forKey: "lens").flatMap(Lens.init) ?? .wide2x
        showLockProgress = defaults.object(forKey: "showLockProgress") as? Bool ?? true
        showPerformance = defaults.object(forKey: "showPerformance") as? Bool ?? true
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
