import AppCore
import MapKit
import PlateKit
import PlateStore
import SwiftUI

/// One trip: every plate on the map where it was first seen, and in a list.
struct TripDetailView: View {
    let tripID: UUID
    @Environment(AppModel.self) private var model
    @Environment(RecognitionSession.self) private var session
    @State private var readAgainResult: Int?
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var sightings: [SightingSnapshot] = []
    @State private var selection: UUID?
    @State private var camera: MapCameraPosition = .automatic
    @State private var shareURL: ShareItem?
    @State private var confirmDelete = false

    private var located: [SightingSnapshot] { sightings.filter { $0.coordinate != nil } }

    var body: some View {
        VStack(spacing: 0) {
            if located.isEmpty {
                ContentUnavailableView("No locations", systemImage: "location.slash",
                                       description: Text("This trip's plates were recorded without a position."))
                    .frame(height: 180)
            } else {
                Map(position: $camera, selection: $selection) {
                    ForEach(located) { sighting in
                        Annotation(sighting.isPictureOnly ? String(localized: "Unread plate") : sighting.text, coordinate: coordinate(sighting), anchor: .bottom) {
                            Image(systemName: "mappin.circle.fill").font(.title)
                                .foregroundStyle(Color(theme.onAccent), Color(theme.accent))
                                .scaleEffect(selection == sighting.id ? 1.35 : 1)
                        }
                        .tag(sighting.id)
                    }
                }
                .frame(minHeight: 220, maxHeight: 320)
            }
            List(selection: $selection) {
                pictureStatus
                ForEach(sightings) { sighting in
                    NavigationLink { SightingDetailView(sighting: sighting, tripID: tripID) } label: { SightingRow(sighting: sighting) }
                        .listRowBackground(Color(selection == sighting.id ? theme.background : theme.panel))
                        .tag(sighting.id)
                        .swipeActions(edge: .leading) {
                            if sighting.coordinate != nil {
                                Button { show(sighting) } label: { Label("Show on map", systemImage: "map") }.tint(Color(theme.accent))
                            }
                        }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .background(Color(theme.background))
        .navigationTitle(Text("\(sightings.filter { !$0.isPictureOnly }.count) plates"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if TripLog.hasLog(for: tripID) {
                    Button { shareURL = (try? TripLog.exportFile(for: tripID)).map { ShareItem(url: $0) } } label: { Image(systemName: "stethoscope") }
                        .accessibilityLabel("Export debug log").accessibilityIdentifier("exportLog")
                }
                Button { Task { shareURL = await model.exportFile([tripID]) } } label: { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Export trip").accessibilityIdentifier("exportTrip")
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Delete trip").accessibilityIdentifier("deleteTrip")
            }
        }
        .sheet(item: $shareURL) { ShareSheet(url: $0.url) }
        .confirmationDialog("Delete this trip?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete trip", role: .destructive) { Task { await model.delete([tripID]); dismiss() } }
        } message: { Text("Its plates are removed from this iPhone. This can't be undone.") }
        .onChange(of: selection) { _, id in
            if let sighting = sightings.first(where: { $0.id == id }) { show(sighting) }
        }
        .task { sightings = await model.sightings(in: tripID) }
        .onChange(of: session.pendingReads) { _, _ in Task { sightings = await model.sightings(in: tripID) } }
        .onAppear { Task { sightings = await model.sightings(in: tripID) } }
    }

    /// Whether this trip's pictures are still being read, and, once they are not, a way to read the unread ones again.
    @ViewBuilder private var pictureStatus: some View {
        let unread = sightings.filter(\.isPictureOnly).count
        if session.pendingReads > 0, session.readingTrip == tripID {
            HStack(spacing: 10) {
                ProgressView()
                Text("Reading the last pictures (\(session.pendingReads))…").font(.subheadline).foregroundStyle(Color(theme.secondaryText))
            }
            .accessibilityIdentifier("readingPictures")
        } else if session.rereading == tripID {
            HStack(spacing: 10) {
                ProgressView()
                Text("Reading the pictures again…").font(.subheadline).foregroundStyle(Color(theme.secondaryText))
            }
        } else if unread > 0, session.liveTrip != tripID {
            Button {
                Task {
                    readAgainResult = await session.readAgain(tripID)
                    sightings = await model.sightings(in: tripID)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Read \(unread) pictures again", systemImage: "arrow.clockwise")
                    if let readAgainResult {
                        Text("Last time: \(readAgainResult) read").font(.caption).foregroundStyle(Color(theme.secondaryText))
                    } else {
                        Text("All reading is finished. Pictures not read stay as they are until read again.").font(.caption).foregroundStyle(Color(theme.secondaryText))
                    }
                }
            }
            .accessibilityIdentifier("readAgain")
        } else if unread == 0, !sightings.isEmpty, session.liveTrip != tripID {
            Label("All pictures read", systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                .accessibilityIdentifier("allRead")
        }
    }

    private func coordinate(_ sighting: SightingSnapshot) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: sighting.coordinate?.latitude ?? 0, longitude: sighting.coordinate?.longitude ?? 0)
    }

    private func show(_ sighting: SightingSnapshot) {
        guard sighting.coordinate != nil else { return }
        withAnimation { camera = .region(MKCoordinateRegion(center: coordinate(sighting), latitudinalMeters: 600, longitudinalMeters: 600)) }
    }
}

struct SightingRow: View {
    let sighting: SightingSnapshot
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            if sighting.isPictureOnly {
                // Kept as a picture: its number has not been read.
                if let data = sighting.image, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 76, height: 34).clipShape(RoundedRectangle(cornerRadius: 6))
                        .accessibilityHidden(true)
                }
                Text("Not read yet").font(.subheadline).foregroundStyle(Color(theme.secondaryText))
            } else {
                Text(sighting.text).font(.system(.title3, design: .monospaced).weight(.semibold)).foregroundStyle(Color(theme.primaryText))
            }
            if let state = sighting.state {
                Text(state).font(.system(.caption, design: .monospaced).weight(.semibold))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Color(theme.accent).opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(Color(theme.accent))
                    .accessibilityLabel(Text(USState.named(state)?.name ?? state))
            }
            if sighting.count > 1 {
                Text("×\(sighting.count)").font(.caption).foregroundStyle(Color(theme.secondaryText))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(sighting.firstSeenAt, format: .dateTime.hour().minute().second()).font(.subheadline)
                if !sighting.isPictureOnly {
                    Text(sighting.confidence, format: .percent.precision(.fractionLength(0))).font(.caption)
                }
            }
            .foregroundStyle(Color(theme.secondaryText))
            if sighting.coordinate == nil {
                Image(systemName: "location.slash").font(.caption).foregroundStyle(Color(theme.secondaryText))
                    .accessibilityLabel("No location")
            }
        }
        .padding(.vertical, 2)
    }
}

/// Everything kept about one plate.
struct SightingDetailView: View {
    let sighting: SightingSnapshot
    var tripID: UUID?
    @State private var elsewhere: [TripSummary] = []
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var editing = false
    @State private var typed = ""

    var body: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    if sighting.isPictureOnly {
                        Label("The number on this plate could not be read. The picture is kept so you can read it yourself.", systemImage: "photo")
                            .font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                    } else {
                        Text(sighting.text)
                            .font(.system(size: 46, weight: .bold, design: .monospaced)).minimumScaleFactor(0.5).lineLimit(1)
                            .padding(.horizontal, 22).padding(.vertical, 12)
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(theme.accent), lineWidth: 2))
                            .foregroundStyle(Color(theme.primaryText))
                            .textSelection(.enabled)
                    }
                    if let data = sighting.image, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: sighting.isPictureOnly ? 170 : 110)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .accessibilityLabel("Picture of the plate")
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .listRowBackground(Color(theme.panel))
            }
            Section {
                LabeledContent("First seen") { Text(sighting.firstSeenAt, format: .dateTime.month().day().hour().minute().second()) }
                if sighting.count > 1 {
                    LabeledContent("Last seen") { Text(sighting.lastSeenAt, format: .dateTime.hour().minute().second()) }
                    LabeledContent("Times seen") { Text("\(sighting.count)") }
                }
                if let state = sighting.state {
                    LabeledContent("State") { Text(USState.named(state)?.name ?? state) }
                }
                if sighting.enteredByHand {
                    LabeledContent("Number") { Text("Entered by you") }
                } else if !sighting.isPictureOnly {
                    LabeledContent("Confidence") { Text(sighting.confidence, format: .percent.precision(.fractionLength(0))) }
                }
                // The picture is the evidence; the number is only a reading of it, and a reading can be wrong.
                Button {
                    typed = sighting.text
                    editing = true
                } label: {
                    Label(sighting.isPictureOnly ? "Enter the number" : "Correct the number", systemImage: "pencil")
                }
                .accessibilityIdentifier("editNumber")
            }
            .listRowBackground(Color(theme.panel))
            if !elsewhere.isEmpty {
                // The same plate, met on other drives.
                Section("Also seen on") {
                    ForEach(elsewhere) { trip in
                        Text(trip.startedAt, format: .dateTime.weekday(.abbreviated).month().day().year().hour().minute())
                    }
                }
                .listRowBackground(Color(theme.panel))
            }
            if let coordinate = sighting.coordinate {
                let place = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
                Section("Where it was first seen") {
                    Map(initialPosition: .region(MKCoordinateRegion(center: place, latitudinalMeters: 500, longitudinalMeters: 500))) {
                        Marker(sighting.text, coordinate: place).tint(Color(theme.accent))
                    }
                    .frame(height: 220).listRowInsets(EdgeInsets())
                    Text("This is where your iPhone was, within about \(Int(coordinate.horizontalAccuracy.rounded())) m.")
                        .font(.footnote).foregroundStyle(Color(theme.secondaryText)).listRowBackground(Color(theme.panel))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(theme.background))
        .task { if let tripID, !sighting.isPictureOnly { elsewhere = await model.otherTrips(with: sighting.text, excluding: tripID) } }
        .navigationTitle(sighting.isPictureOnly ? String(localized: "Unread plate") : sighting.text)
        .navigationBarTitleDisplayMode(.inline)
        .alert(sighting.isPictureOnly ? "Enter the number" : "Correct the number", isPresented: $editing) {
            TextField("7ABC123", text: $typed)
                .textInputAutocapitalization(.characters).autocorrectionDisabled().font(.system(.body, design: .monospaced))
            Button("Save") { Task { if await model.correct(sighting.id, to: typed) { dismiss() } } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Type what the plate in the picture says.")
        }
        .alert(model.notice?.title ?? "", isPresented: .constant(model.notice != nil), presenting: model.notice) { _ in
            Button("OK") { model.notice = nil }
        } message: { Text($0.message) }
        .toolbar {
            if sighting.isPictureOnly {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) { Task { await model.deleteSighting(sighting.id); dismiss() } } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Delete picture").accessibilityIdentifier("deletePicture")
                }
            }
        }
    }
}
