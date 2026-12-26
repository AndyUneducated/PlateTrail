import AppCore
import RecognitionPipeline
import SwiftUI

/// The screen shown while driving: camera, plate outlines and a small status panel. Nothing here needs a touch except ending the trip.
struct LiveView: View {
    @Environment(RecognitionSession.self) private var session
    @Environment(LocationProvider.self) private var location
    @Environment(AppSettings.self) private var settings
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let landscape = proxy.size.width > proxy.size.height
            let mapping = AspectFillMapping(frameSize: session.frameSize, viewSize: proxy.size)
            ZStack {
                Color.black
                picture.frame(width: proxy.size.width, height: proxy.size.height).clipped()
                PlateOverlay(items: session.overlays, mapping: mapping, theme: theme, showPercentage: settings.showLockProgress)
                ForEach(session.flights) { flight in
                    FlightView(flight: flight, mapping: mapping,
                               destination: landscape ? CGPoint(x: proxy.size.width - 90, y: 150) : CGPoint(x: 90, y: proxy.size.height - 110),
                               theme: theme, reduceMotion: reduceMotion) { session.removeFlight(flight.id) }
                }
                hud(landscape: landscape)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .alert("Recognition stopped", isPresented: .constant(failure != nil), presenting: failure) { _ in
            Button("OK") { session.dismissFailure() }
        } message: { Text($0) }
    }

    private var failure: String? {
        if case let .failed(message) = session.state { return message }
        return nil
    }

    @ViewBuilder private var picture: some View {
        if let box = session.cameraSession {
            CameraPreview(session: box.session)
        } else if let image = session.previewImage {
            Image(decorative: image, scale: 1).resizable().scaledToFill()
        } else {
            ProgressView().tint(.white)
        }
    }

    private func hud(landscape: Bool) -> some View {
        let panel = StatusPanel(landscape: landscape)
        return Group {
            if landscape {
                HStack { Spacer(); panel.frame(width: 190).padding(.vertical, 14).padding(.trailing, 14) }
            } else {
                VStack { Spacer(); panel.padding(.horizontal, 14).padding(.bottom, 24) }
            }
        }
    }
}

/// Timer, count, warnings, the latest plates and the one button.
private struct StatusPanel: View {
    let landscape: Bool
    @Environment(RecognitionSession.self) private var session
    @Environment(LocationProvider.self) private var location
    @Environment(AppSettings.self) private var settings
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(.red).frame(width: 8, height: 8)
                if let start = session.startedAt {
                    Text(start, style: .timer).font(.system(.subheadline, design: .monospaced)).monospacedDigit()
                }
                Spacer()
                Label(gpsText, systemImage: gpsIcon).labelStyle(.titleAndIcon).font(.caption)
                    .foregroundStyle(Color(location.status == .good ? theme.secondaryText : theme.warning))
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(session.plateCount)").font(.system(size: 40, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(theme.accent)).contentTransition(.numericText()).accessibilityIdentifier("plateCount")
                Text("plates").font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                if session.pictureCount > 0 {
                    Spacer(minLength: 4)
                    Label("\(session.pictureCount) to read", systemImage: "photo")
                        .font(.caption).foregroundStyle(Color(theme.secondaryText)).accessibilityIdentifier("pictureCount")
                }
            }
            if settings.showPerformance {
                let p = session.performance
                Text(String(format: "%.0f fps · find %.0f ms · read %.0f ms\n%d regions · %d reads · %@", p.framesPerSecond, p.detectMilliseconds, p.readMilliseconds, p.regions, p.reads, session.detectorName))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(theme.secondaryText))
                    .accessibilityIdentifier("performance")
            }
            if session.storeFailing {
                Label("Plates can't be saved, the phone may be full", systemImage: "externaldrive.badge.exclamationmark").font(.caption).foregroundStyle(Color(theme.warning))
                    .accessibilityIdentifier("storeFailing")
            }
            if session.cameraPaused {
                Label("Camera paused", systemImage: "video.slash.fill").font(.caption).foregroundStyle(Color(theme.warning))
                    .accessibilityIdentifier("cameraPaused")
            }
            if session.basicDetection {
                Label("Plate detector unavailable, most plates will be missed", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Color(theme.warning))
                    .accessibilityIdentifier("basicDetection")
            }
            if session.thermalThrottled {
                Label("Phone is warm, reading slower", systemImage: "thermometer.high").font(.caption).foregroundStyle(Color(theme.warning))
            }
            if session.lensSmudged {
                Label("The lens may be dirty", systemImage: "camera.badge.ellipsis").font(.caption).foregroundStyle(Color(theme.warning))
            }
            if session.tooDark {
                Label("Too dark, plates may be missed", systemImage: "moon.fill").font(.caption).foregroundStyle(Color(theme.warning))
            }
            let layout = landscape ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                ForEach(Array(session.recent.prefix(landscape ? 5 : 3).enumerated()), id: \.element.id) { index, item in
                    switch item {
                    case let .text(text): PlateChip(text: text, emphasized: index == 0, metBefore: session.metBefore.contains(text)).transition(.opacity)
                    case let .picture(_, image): PictureChip(image: image, emphasized: index == 0).transition(.opacity)
                    }
                }
            }
            .animation(.snappy, value: session.recent.map(\.id))
            if landscape { Spacer(minLength: 0) }
            Button(role: .destructive) { session.stop() } label: {
                Text("End trip").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            .buttonStyle(.bordered).tint(Color(theme.primaryText)).accessibilityIdentifier("endTrip")
        }
        .padding(14)
        .background(Color(theme.panel).opacity(0.86), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .foregroundStyle(Color(theme.primaryText))
    }

    private var gpsText: LocalizedStringKey {
        switch location.status {
        case .good: "GPS"
        case .weak: "Weak GPS"
        case .searching, .unknown: "Finding GPS"
        case .denied: "No location"
        }
    }

    private var gpsIcon: String {
        location.status == .denied ? "location.slash" : "location.fill"
    }
}

/// A plate number set like a small plate.
struct PlateChip: View {
    let text: String
    var emphasized = false
    /// The same plate was recorded on an earlier drive.
    var metBefore = false
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 4) {
            if metBefore {
                Image(systemName: "arrow.triangle.2.circlepath").font(.caption2).foregroundStyle(Color(theme.accent))
                    .accessibilityLabel(Text("Seen on an earlier trip"))
            }
            Text(text)
        }
            .font(.system(.callout, design: .monospaced).weight(.semibold))
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Color(theme.background).opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(emphasized ? theme.accent : theme.secondaryText).opacity(emphasized ? 1 : 0.4), lineWidth: 1))
            .foregroundStyle(Color(emphasized ? theme.primaryText : theme.secondaryText))
    }
}

/// A plate kept as a picture until its number is read.
struct PictureChip: View {
    let image: CGImage
    var emphasized = false
    @Environment(\.theme) private var theme

    var body: some View {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
            .frame(width: 66, height: 30)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(emphasized ? theme.accent : theme.secondaryText).opacity(emphasized ? 1 : 0.4), lineWidth: 1))
            // Its number is still being read, from the frames while the car is in view and from these pictures after.
            .overlay(alignment: .bottomTrailing) {
                ProgressView().controlSize(.mini).tint(Color(theme.primaryText))
                    .padding(2).background(Color(theme.panel).opacity(0.8), in: Circle()).offset(x: 4, y: 4)
            }
            .accessibilityLabel(Text("Picture of a plate, number being read"))
    }
}

/// Outlines that hug each plate's four corners, so they tilt with the plate.
///
/// While a plate is being confirmed the outline starts as four short corners and grows along each edge
/// as the frames agree, until the ends meet and the plate is recorded. A small percentage says the same in numbers.
private struct PlateOverlay: View {
    let items: [OverlayItem]
    let mapping: AspectFillMapping
    let theme: Theme
    let showPercentage: Bool

    var body: some View {
        Canvas { context, _ in
            for item in items {
                let corners = mapping.corners(of: item.quad)
                switch item.phase {
                case .recorded:
                    var path = Path()
                    path.addLines(corners)
                    path.closeSubpath()
                    context.stroke(path, with: .color(Color(theme.outlineEdge).opacity(0.7)), lineWidth: 3)
                    context.stroke(path, with: .color(Color(theme.outline).opacity(0.9)), lineWidth: 1.5)
                case let .locking(progress):
                    let progress = min(1, max(0, progress))
                    // Each corner reaches along its two edges: a short tick at 0%, half the edge at 100%, where neighbours meet.
                    let reach = 0.14 + 0.36 * progress
                    var path = Path()
                    for index in 0..<4 {
                        let corner = corners[index], previous = corners[(index + 3) % 4], next = corners[(index + 1) % 4]
                        path.move(to: CGPoint(x: corner.x + (previous.x - corner.x) * reach, y: corner.y + (previous.y - corner.y) * reach))
                        path.addLine(to: corner)
                        path.addLine(to: CGPoint(x: corner.x + (next.x - corner.x) * reach, y: corner.y + (next.y - corner.y) * reach))
                    }
                    context.stroke(path, with: .color(Color(theme.outlineEdge).opacity(0.7)), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                    context.stroke(path, with: .color(Color(theme.outline)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                    if showPercentage {
                        // Just outside the top-right corner, small, with an edge so it reads against any road.
                        let anchor = CGPoint(x: corners[1].x + 4, y: corners[1].y - 3)
                        let label = "\(Int((progress * 100).rounded()))%"
                        let font = Font.system(size: 11, weight: .semibold, design: .monospaced)
                        for offset in [CGPoint(x: -1, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: -1), CGPoint(x: 0, y: 1)] {
                            context.draw(Text(label).font(font).foregroundStyle(Color(theme.outlineEdge).opacity(0.85)),
                                         at: CGPoint(x: anchor.x + offset.x, y: anchor.y + offset.y), anchor: .bottomLeading)
                        }
                        context.draw(Text(label).font(font).foregroundStyle(Color(theme.outline)), at: anchor, anchor: .bottomLeading)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The moment of confirmation: the number lifts off the plate, glows, and flies into the list.
private struct FlightView: View {
    let flight: Flight
    let mapping: AspectFillMapping
    let destination: CGPoint
    let theme: Theme
    let reduceMotion: Bool
    let finished: () -> Void
    @State private var stage = 0

    var body: some View {
        let start = mapping.point(flight.quad.center)
        Group {
            if let image = flight.image {
                // A plate that could not be read in time flies in as its picture.
                Image(decorative: image, scale: 1).resizable().scaledToFill()
                    .frame(width: 132, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(theme.accent), lineWidth: 2.5))
                    .accessibilityLabel(Text("Kept a picture of a plate"))
            } else {
                Text(flight.text)
                    .font(.system(size: 26, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color(theme.accent), in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(Color(theme.onAccent))
                    .accessibilityLabel(Text("Recorded \(flight.text)"))
            }
        }
            .scaleEffect(stage == 0 ? 0.6 : stage == 1 ? 1.15 : 0.55)
            .opacity(stage == 0 ? 0 : stage == 1 ? 1 : (reduceMotion ? 0 : 0.2))
            .position(stage < 2 || reduceMotion ? CGPoint(x: start.x, y: start.y - (stage == 1 ? 26 : 0)) : destination)
            .allowsHitTesting(false)
            .task {
                withAnimation(.spring(duration: 0.22)) { stage = 1 }
                try? await Task.sleep(for: .milliseconds(330))
                withAnimation(.easeIn(duration: 0.38)) { stage = 2 }
                try? await Task.sleep(for: .milliseconds(400))
                finished()
            }
    }
}
