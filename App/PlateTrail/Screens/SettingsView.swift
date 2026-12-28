import AppCore
import SwiftUI

/// Settings on two levels. What might change before a drive (how plates are recorded, which lens) is on the first
/// page, as it always was; what is chosen once is one tap further in, under three plain names.
struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.theme) private var theme
    @State private var explaining: RecognitionMode?

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Recording plates") {
                ModePicker(selection: $settings.mode) { explaining = settings.mode }
                    .listRowInsets(EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
            }
            .listRowBackground(Color(theme.panel))

            Section("Camera") {
                LensPicker(selection: $settings.lens)
                    .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 14, trailing: 16))
                Toggle("Short exposure", isOn: $settings.shortExposure)
                    .accessibilityIdentifier("shortExposure")
            }
            .listRowBackground(Color(theme.panel))

            Section("More") {
                NavigationLink { AlertsSettings() } label: {
                    row("Alerts", symbol: "bell", value: Text(LocalizedStringKey(settings.sound.displayName)))
                }
                .accessibilityIdentifier("settings-alerts")
                NavigationLink { DisplaySettings() } label: {
                    row("Display", symbol: "paintpalette", value: Text(LocalizedStringKey(settings.palette.displayName)))
                }
                .accessibilityIdentifier("settings-display")
                NavigationLink { AboutSettings() } label: {
                    row("About", symbol: "info.circle", value: Text(verbatim: AppVersion.short))
                }
                .accessibilityIdentifier("settings-about")
            }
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

    private func row(_ title: LocalizedStringKey, symbol: String, value: Text) -> some View {
        HStack {
            Label { Text(title).foregroundStyle(Color(theme.primaryText)) } icon: { Image(systemName: symbol).foregroundStyle(Color(theme.secondaryText)) }
            Spacer()
            value.foregroundStyle(Color(theme.secondaryText))
        }
    }
}

/// The app's version as shown to a person: "0.10.0", and with the build, "0.10.0 (16)".
enum AppVersion {
    static var short: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    static var full: String { "\(short) (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))" }
}

/// What tells you a plate was recorded: a sound and a tap.
private struct AlertsSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Feedback.self) private var feedback
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Sound") {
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
            }
            .listRowBackground(Color(theme.panel))

            Section {
                Toggle("Vibrate", isOn: $settings.haptics)
            }
            .listRowBackground(Color(theme.panel))
        }
        .scrollContentBackground(.hidden)
        .background(Color(theme.background))
        .navigationTitle("Alerts")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// What is drawn over the camera picture, and the app's colours.
private struct DisplaySettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("On the camera picture") {
                Toggle("Confirmation percentage", isOn: $settings.showLockProgress)
                    .accessibilityIdentifier("showLockProgress")
                Toggle("Performance", isOn: $settings.showPerformance)
                    .accessibilityIdentifier("showPerformance")
            }
            .listRowBackground(Color(theme.panel))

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
        }
        .scrollContentBackground(.hidden)
        .background(Color(theme.background))
        .navigationTitle("Display")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The version, what stays on the phone, and the debug logs.
private struct AboutSettings: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.theme) private var theme
    @State private var saved = TripLog.saved()
    @State private var confirmDelete = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                LabeledContent("Version", value: AppVersion.full)
                    .accessibilityIdentifier("version")
                LabeledContent("Privacy") { Text("Read on this iPhone, never uploaded") }
            }
            .listRowBackground(Color(theme.panel))

            Section("Diagnostics") {
                Toggle("Save debug logs", isOn: $settings.saveDebugLogs)
                    .accessibilityIdentifier("saveDebugLogs")
                Toggle("Keep camera footage", isOn: $settings.keepsFootage)
                    .accessibilityIdentifier("keepsFootage")
                LabeledContent("Saved logs") {
                    if saved.trips == 0 { Text("None") } else {
                        Text("\(saved.trips) trips · \(Int64(saved.bytes).formatted(.byteCount(style: .file)))")
                    }
                }
                Button("Delete logs", role: .destructive) { confirmDelete = true }
                    .disabled(saved.trips == 0)
                    .accessibilityIdentifier("deleteLogs")
            }
            .listRowBackground(Color(theme.panel))
        }
        .scrollContentBackground(.hidden)
        .background(Color(theme.background))
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { saved = TripLog.saved() }
        .confirmationDialog("Delete all debug logs?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete logs", role: .destructive) {
                TripLog.removeAll()
                saved = TripLog.saved()
            }
        } message: { Text("The trips themselves stay. This can't be undone.") }
    }
}

/// The three ways of recording, side by side, with what the chosen one gives and costs shown as bars underneath.
private struct ModePicker: View {
    @Binding var selection: RecognitionMode
    let explain: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                ForEach(RecognitionMode.allCases) { mode in
                    let chosen = mode == selection
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { selection = mode }
                    } label: {
                        Text(mode.shortTitle)
                            .font(.subheadline.weight(chosen ? .semibold : .regular))
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(Color(chosen ? theme.onAccent : theme.primaryText))
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(Color(theme.accent).opacity(chosen ? 1 : 0), in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(mode.title))
                    .accessibilityIdentifier("mode-\(mode.rawValue)")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 12))

            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(selection.title).font(.body.weight(.medium)).foregroundStyle(Color(theme.primaryText))
                    Text(selection.summary).font(.footnote).foregroundStyle(Color(theme.secondaryText))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(action: explain) { Image(systemName: "info.circle").font(.title3) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("How this works"))
                    .accessibilityIdentifier("info-\(selection.rawValue)")
            }
            .frame(minHeight: 74, alignment: .top)

            // Every bar reads the same way: longer is better.
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                bar("Numbers right", fraction: Double(selection.accuracyPercent) / 100, value: Text("about \(selection.accuracyPercent)%"))
                bar("Plates recorded", fraction: Double(selection.recordedPercent) / 100, value: Text("about \(selection.recordedPercent)%"))
                bar("Speed", fraction: selection.speed, value: Text(selection.speedLabel))
            }
            .accessibilityElement(children: .combine)

            Divider()
            HStack(spacing: 8) {
                Image(systemName: selection.collectsPictures ? "photo" : "trash").foregroundStyle(Color(theme.primaryText))
                Text("A plate that can't be read").foregroundStyle(Color(theme.secondaryText))
                Spacer()
                Text(selection.collectsPictures ? "is kept as a picture" : "is dropped").foregroundStyle(Color(theme.primaryText))
            }
            .font(.caption)
            .accessibilityElement(children: .combine)
        }
    }

    private func bar(_ label: LocalizedStringKey, fraction: Double, value: Text) -> some View {
        GridRow {
            Text(label).font(.caption).foregroundStyle(Color(theme.secondaryText))
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(theme.background))
                    Capsule().fill(Color(theme.accent)).frame(width: max(6, proxy.size.width * fraction))
                }
            }
            .frame(height: 6)
            .animation(.snappy(duration: 0.25), value: fraction)
            value.font(.system(.caption, design: .monospaced)).foregroundStyle(Color(theme.primaryText)).gridColumnAlignment(.trailing)
        }
    }
}

/// Three round buttons, as in the Camera app, with what each choice trades away shown underneath.
private struct LensPicker: View {
    @Binding var selection: Lens
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                ForEach(Lens.allCases) { lens in
                    let chosen = lens == selection
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { selection = lens }
                    } label: {
                        Text(chosen ? "\(lens.factor)×" : lens.factor)
                            .font(.system(size: chosen ? 19 : 15, weight: chosen ? .semibold : .regular, design: .monospaced))
                            .foregroundStyle(Color(chosen ? theme.onAccent : theme.primaryText))
                            .frame(width: chosen ? 62 : 46, height: chosen ? 62 : 46)
                            .background(Color(chosen ? theme.accent : theme.background), in: Circle())
                            .overlay(Circle().strokeBorder(Color(theme.secondaryText).opacity(chosen ? 0 : 0.35), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(lens.title))
                    .accessibilityIdentifier("lens-\(lens.rawValue)")
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            .frame(height: 64)

            VStack(spacing: 4) {
                Text(selection.title).font(.body.weight(.medium)).foregroundStyle(Color(theme.primaryText))
                Text(selection.hint).font(.footnote).foregroundStyle(Color(theme.secondaryText))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 34, alignment: .top)
            }

            // The trade made plain: more reach, less width.
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Reading distance").font(.caption).foregroundStyle(Color(theme.secondaryText))
                    Meter(fraction: Double(selection.reachMetres) / 36)
                    Text("about \(selection.reachMetres) m").font(.system(.caption, design: .monospaced)).foregroundStyle(Color(theme.primaryText))
                        .gridColumnAlignment(.trailing)
                }
                GridRow {
                    Text("Width of view").font(.caption).foregroundStyle(Color(theme.secondaryText))
                    Meter(fraction: [1: 0.3, 2: 0.62, 3: 1.0][selection.lanes] ?? 1)
                    Text("\(selection.lanes) lanes").font(.system(.caption, design: .monospaced)).foregroundStyle(Color(theme.primaryText))
                        .gridColumnAlignment(.trailing)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity)
    }

    private struct Meter: View {
        let fraction: Double
        @Environment(\.theme) private var theme
        var body: some View {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(theme.background))
                    Capsule().fill(Color(theme.accent)).frame(width: max(6, proxy.size.width * fraction))
                }
            }
            .frame(height: 6)
            .animation(.snappy(duration: 0.25), value: fraction)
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
                    Divider()
                    Text("Figures come from 25 driving clips in which a person could read \(RecognitionMode.Measured.plates) plates, replayed at fifteen frames a second. A phone on a real road will record fewer. Takes effect on the next trip.")
                        .font(.footnote).foregroundStyle(Color(theme.secondaryText))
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
