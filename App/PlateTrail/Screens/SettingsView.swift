import AppCore
import SwiftUI

/// Settings, ordered by how often each thing is changed: what you might switch before a drive comes first,
/// what you pick once and forget comes last.
struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Feedback.self) private var feedback
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var explaining: RecognitionMode?

    var body: some View {
        @Bindable var settings = settings
        Form {
            // 1. How plates are recorded: the choice most likely to change from one drive to the next.
            Section {
                ForEach(RecognitionMode.allCases) { mode in
                    HStack(alignment: .top, spacing: 10) {
                        Button { settings.mode = mode } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: settings.mode == mode ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(Color(settings.mode == mode ? theme.accent : theme.secondaryText))
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(mode.title).font(.body.weight(.medium)).foregroundStyle(Color(theme.primaryText))
                                    Text(mode.summary).font(.footnote).foregroundStyle(Color(theme.secondaryText))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("mode-\(mode.rawValue)")
                        .accessibilityAddTraits(settings.mode == mode ? .isSelected : [])
                        Button { explaining = mode } label: {
                            Image(systemName: "info.circle").font(.title3)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("How this works"))
                        .accessibilityIdentifier("info-\(mode.rawValue)")
                    }
                    .padding(.vertical, 2)
                }
            } header: { Text("Recording plates") } footer: {
                Text("Takes effect on the next trip.")
            }
            .listRowBackground(Color(theme.panel))

            // 2. Which camera: changes between town and highway.
            Section {
                Picker("Camera", selection: $settings.lens) {
                    ForEach(Lens.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.inline).labelsHidden()
            } header: { Text("Camera") } footer: {
                Text("A plate has to be large enough in the picture to be read. More zoom reads cars farther ahead but sees fewer lanes.")
            }
            .listRowBackground(Color(theme.panel))

            // 3. Sound and vibration.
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

            // 4. What is drawn over the camera picture.
            Section {
                Toggle("Show confirmation percentage", isOn: $settings.showLockProgress)
                    .accessibilityIdentifier("showLockProgress")
                Toggle("Show performance", isOn: $settings.showPerformance)
            } header: { Text("On the camera picture") } footer: {
                Text("A plate's outline closes in as frames agree on its number; the percentage says the same in figures and can drop back when frames disagree. Performance shows frame rate and timings.")
            }
            .listRowBackground(Color(theme.panel))

            // 5. Looks: chosen once.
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

            // 6. About.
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
        .sheet(item: $explaining) { mode in
            ModeExplanation(mode: mode)
                .presentationDetents([.medium, .large])
        }
    }
}

/// What a recording mode really does, in a few sentences.
private struct ModeExplanation: View {
    let mode: RecognitionMode
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(mode.summary).font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                    Divider()
                    Text("What happens").font(.headline)
                    Text(mode.explanation).font(.body)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle(Text(mode.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .accessibilityIdentifier("modeExplanation")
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
