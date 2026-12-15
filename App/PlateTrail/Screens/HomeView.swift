import AppCore
import PlateStore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let plateTrailArchive = UTType(exportedAs: "com.andyuneducated.platetrail.archive", conformingTo: .json)
}

/// Where the app opens: one button to start a trip, and the trips already made.
struct HomeView: View {
    @Environment(RecognitionSession.self) private var session
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var importing = false
    @State private var shareURL: ShareItem?
    @State private var confirmDeleteAll = false
    @State private var query = ""
    @State private var matches: [PlateMatch] = []

    var body: some View {
        List {
            if !query.isEmpty {
                // Searching looks through every trip at once.
                Section {
                    if matches.isEmpty {
                        Text("No plate contains “\(query)”.").foregroundStyle(Color(theme.secondaryText)).listRowBackground(Color(theme.panel))
                    }
                    ForEach(matches) { match in
                        NavigationLink(value: match.tripID) {
                            HStack {
                                Text(match.sighting.text).font(.system(.title3, design: .monospaced).weight(.semibold)).foregroundStyle(Color(theme.primaryText))
                                if let state = match.sighting.state {
                                    Text(state).font(.system(.caption, design: .monospaced).weight(.semibold)).foregroundStyle(Color(theme.accent))
                                }
                                Spacer()
                                Text(match.sighting.firstSeenAt, format: .dateTime.month().day().hour().minute())
                                    .font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                            }
                        }
                        .listRowBackground(Color(theme.panel))
                        .accessibilityIdentifier("searchResult")
                    }
                } header: { Text("Plates in all trips") }
            } else {
                tripsAndStart
            }
        }
        .searchable(text: $query, prompt: Text("Search plates"))
        .textInputAutocapitalization(.characters)
        .autocorrectionDisabled()
        .task(id: query) { matches = await model.search(query) }
        .scrollContentBackground(.hidden)
        .background(Color(theme.background))
        .navigationTitle("PlateTrail")
        .navigationDestination(for: UUID.self) { TripDetailView(tripID: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink { SettingsView() } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings").accessibilityIdentifier("settings")
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { StatesView() } label: { Image(systemName: "map") }
                    .accessibilityLabel("States collected").accessibilityIdentifier("states")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { importing = true } label: { Label("Import trips", systemImage: "square.and.arrow.down") }
                    Button { Task { shareURL = await model.exportFile(nil) } } label: { Label("Export all trips", systemImage: "square.and.arrow.up") }
                        .disabled(model.trips.isEmpty)
                    Button(role: .destructive) { confirmDeleteAll = true } label: { Label("Delete all trips", systemImage: "trash") }
                        .disabled(model.trips.isEmpty)
                } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("More").accessibilityIdentifier("more")
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plateTrailArchive, .json]) { result in
            if case let .success(url) = result { Task { await model.importFile(url) } }
        }
        .sheet(item: $shareURL) { ShareSheet(url: $0.url) }
        .confirmationDialog("Delete every trip?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("Delete all trips", role: .destructive) { Task { await model.deleteAll() } }
        } message: { Text("This removes all recorded plates from this iPhone. It can't be undone.") }
        .alert(model.notice?.title ?? "", isPresented: .constant(model.notice != nil), presenting: model.notice) { _ in
            Button("OK") { model.notice = nil }
        } message: { Text($0.message) }
        .task { await model.refresh() }
    }

    @ViewBuilder private var tripsAndStart: some View {
            Section {
                Button { session.start() } label: {
                    HStack {
                        Image(systemName: "camera.viewfinder").font(.title2)
                        Text("Start trip").font(.title3.weight(.semibold))
                        Spacer()
                    }
                    .padding(.vertical, 12).padding(.horizontal, 6)
                    .foregroundStyle(Color(theme.onAccent))
                }
                .listRowBackground(Color(theme.accent))
                .accessibilityIdentifier("startTrip")
            } footer: {
                Text("Mount the phone before you set off. PlateTrail needs nothing from you while you drive.")
                    .foregroundStyle(Color(theme.secondaryText))
            }

            Section("Trips") {
                if model.trips.isEmpty {
                    Text("Your trips will appear here.").foregroundStyle(Color(theme.secondaryText))
                        .listRowBackground(Color(theme.panel))
                }
                ForEach(model.trips) { trip in
                    NavigationLink(value: trip.id) { TripRow(trip: trip) }
                        .listRowBackground(Color(theme.panel))
                        .accessibilityIdentifier("tripRow")
                }
                .onDelete { offsets in
                    let ids = offsets.map { model.trips[$0].id }
                    Task { await model.delete(ids) }
                }
            }
    }
}

struct TripRow: View {
    let trip: TripSummary
    @Environment(\.theme) private var theme

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(trip.startedAt, format: .dateTime.weekday(.abbreviated).month().day().hour().minute())
                    .font(.headline).foregroundStyle(Color(theme.primaryText))
                HStack(spacing: 8) {
                    Text(duration)
                    if trip.pictureCount > 0 { Label("\(trip.pictureCount) to read", systemImage: "photo") }
                }
                .font(.subheadline).foregroundStyle(Color(theme.secondaryText))
            }
            Spacer()
            Text("\(trip.plateCount)").font(.system(.title2, design: .monospaced).weight(.semibold)).foregroundStyle(Color(theme.accent))
        }
        .padding(.vertical, 4)
    }

    private var duration: String {
        guard let end = trip.endedAt else { return String(localized: "In progress") }
        return Duration.seconds(end.timeIntervalSince(trip.startedAt)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
