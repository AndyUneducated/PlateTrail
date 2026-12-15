import AppCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Feedback.self) private var feedback
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Colours") {
                ForEach(Palette.allCases) { palette in
                    Button { settings.palette = palette } label: {
                        HStack(spacing: 12) {
                            Swatch(theme: palette.theme(dark: scheme == .dark))
                            Text(LocalizedStringKey(palette.displayName)).foregroundStyle(Color(theme.primaryText))
                            Spacer()
                            if settings.palette == palette { Image(systemName: "checkmark").foregroundStyle(Color(theme.accent)) }
                        }
                    }
                    .accessibilityIdentifier("palette-\(palette.rawValue)")
                    .accessibilityAddTraits(settings.palette == palette ? .isSelected : [])
                }
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppearanceMode.allCases) { Text(LocalizedStringKey($0.displayName)).tag($0) }
                }
            }
            .listRowBackground(Color(theme.panel))

            Section {
                // Buttons rather than a picker, so tapping the sound already chosen plays it again.
                ForEach(ConfirmationSound.allCases) { sound in
                    Button {
                        settings.sound = sound
                        feedback.play(sound)
                    } label: {
                        HStack {
                            Image(systemName: sound == .off ? "speaker.slash" : "speaker.wave.2")
                                .frame(width: 26).foregroundStyle(Color(theme.secondaryText))
                            Text(LocalizedStringKey(sound.displayName)).foregroundStyle(Color(theme.primaryText))
                            Spacer()
                            if settings.sound == sound { Image(systemName: "checkmark").foregroundStyle(Color(theme.accent)) }
                        }
                    }
                    .accessibilityIdentifier("sound-\(sound.rawValue)")
                    .accessibilityAddTraits(settings.sound == sound ? .isSelected : [])
                }
                if let problem = feedback.lastProblem {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Color(theme.warning))
                }
                Toggle("Vibrate", isOn: $settings.haptics)
            } header: { Text("When a plate is recorded") } footer: {
                Text("Tap a sound to hear it. It plays alongside music and follows the silent switch: when the phone is on silent you will hear nothing, here or while driving.")
            }
            .listRowBackground(Color(theme.panel))

            Section {
                Picker("Camera", selection: $settings.lens) {
                    ForEach(Lens.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.inline).labelsHidden()
            } header: { Text("Camera") } footer: {
                Text("A plate has to be large enough in the picture to be read. More zoom reads cars farther ahead but sees fewer lanes.")
            }
            .listRowBackground(Color(theme.panel))

            Section {
                Toggle("Show confirmation percentage", isOn: $settings.showLockProgress)
                    .accessibilityIdentifier("showLockProgress")
            } header: { Text("While a plate is being confirmed") } footer: {
                Text("A plate is recorded once several frames in a row read the same. Its outline closes in as they agree; this adds the figure beside it. The figure can drop back when frames disagree.")
            }
            .listRowBackground(Color(theme.panel))

            Section {
                Toggle("Show performance", isOn: $settings.showPerformance)
            } footer: {
                Text("Shows frame rate and timings on the live screen.")
            }
            .listRowBackground(Color(theme.panel))

            Section {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                Text("Plates are read on this iPhone. Nothing is uploaded. Looking at a map asks Apple for map tiles of that area.")
                    .font(.footnote).foregroundStyle(Color(theme.secondaryText))
            } header: { Text("About") }
            .listRowBackground(Color(theme.panel))
        }
        .scrollContentBackground(.hidden)
        .background(Color(theme.background))
        .navigationTitle("Settings")
    }
}

private struct Swatch: View {
    let theme: Theme
    var body: some View {
        HStack(spacing: 0) {
            Color(theme.background)
            Color(theme.panel)
            Color(theme.accent)
        }
        .frame(width: 54, height: 26)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.gray.opacity(0.4), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}
