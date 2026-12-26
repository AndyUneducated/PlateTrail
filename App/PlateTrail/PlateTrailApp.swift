import PlateStore
import SwiftUI

@main
struct PlateTrailApp: App {
    @State private var settings = AppSettings()
    @State private var feedback = Feedback()
    @State private var location = LocationProvider()
    @State private var environment: Result<(AppModel, RecognitionSession), StartupFailure>?

    var body: some Scene {
        WindowGroup {
            Group {
                switch environment {
                case let .success((model, session)):
                    RootView()
                        .environment(model)
                        .environment(session)
                case let .failure(failure):
                    ContentUnavailableView("PlateTrail can't open its storage", systemImage: "externaldrive.badge.exclamationmark",
                                           description: Text(failure.message))
                case nil:
                    ProgressView()
                }
            }
            .environment(settings)
            .environment(feedback)
            .environment(location)
            .preferredColorScheme(settings.colorScheme)
            .task { await setUp() }
        }
    }

    private func setUp() async {
        guard environment == nil else { return }
        do {
            let store = try Storage.makeStore()
            // A trip left open by a crash or a kill is closed before anything is shown.
            try await store.closeUnfinishedTrips()
            let model = AppModel(store: store)
            let session = RecognitionSession(store: store, settings: settings, location: location, feedback: feedback)
            environment = .success((model, session))
        } catch {
            environment = .failure(StartupFailure(message: String(describing: error)))
        }
    }
}

struct StartupFailure: Error {
    let message: String
}

struct RootView: View {
    @Environment(RecognitionSession.self) private var session
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ThemedRoot {
            NavigationStack {
                HomeView()
            }
            .fullScreenCover(isPresented: .constant(session.state != .idle)) {
                ThemedRoot { LiveView() }
                    .onDisappear { Task { await model.refresh() } }
                    // The trip is closed, and its pictures read, a moment after the screen goes; the list follows.
                    .task { session.onTripChanged = { Task { await model.refresh() } } }
            }
            .onOpenURL { url in Task { await model.importFile(url) } }
            .onChange(of: scenePhase) { _, phase in if phase == .background { session.enteredBackground() } }
        }
    }
}
