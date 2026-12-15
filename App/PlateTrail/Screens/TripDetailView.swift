import AppCore
import MapKit
import PlateStore
import SwiftUI

/// One trip: every plate on the map where it was first seen, and in a list.
struct TripDetailView: View {
    let tripID: UUID
    @Environment(AppModel.self) private var model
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
                        Annotation(sighting.text, coordinate: coordinate(sighting), anchor: .bottom) {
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
                ForEach(sightings) { sighting in
                    NavigationLink { SightingDetailView(sighting: sighting) } label: { SightingRow(sighting: sighting) }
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
        .navigationTitle(Text("\(sightings.count) plates"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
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
            Text(sighting.text).font(.system(.title3, design: .monospaced).weight(.semibold)).foregroundStyle(Color(theme.primaryText))
            if sighting.count > 1 {
                Text("×\(sighting.count)").font(.caption).foregroundStyle(Color(theme.secondaryText))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(sighting.firstSeenAt, format: .dateTime.hour().minute().second()).font(.subheadline)
                Text(sighting.confidence, format: .percent.precision(.fractionLength(0))).font(.caption)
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
    @Environment(\.theme) private var theme

    var body: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    Text(sighting.text)
                        .font(.system(size: 46, weight: .bold, design: .monospaced)).minimumScaleFactor(0.5).lineLimit(1)
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(theme.accent), lineWidth: 2))
                        .foregroundStyle(Color(theme.primaryText))
                        .textSelection(.enabled)
                    if let data = sighting.image, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 110)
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
                LabeledContent("Confidence") { Text(sighting.confidence, format: .percent.precision(.fractionLength(0))) }
            }
            .listRowBackground(Color(theme.panel))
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
        .navigationTitle(sighting.text)
        .navigationBarTitleDisplayMode(.inline)
    }
}
