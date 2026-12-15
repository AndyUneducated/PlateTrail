import AppCore
import CoreGraphics
import CoreImage
import CoreML
import Foundation
import ImageIO
import Observation
import PlateKit
import PlateStore
import RecognitionPipeline
import UIKit
import UniformTypeIdentifiers

/// One plate outline on screen.
struct OverlayItem: Identifiable, Equatable {
    enum Phase: Equatable {
        /// Not settled yet; 0...1.
        case locking(Double)
        /// Already in the trip.
        case recorded
    }
    let id: TrackID
    var quad: Quad
    var phase: Phase
}

/// A just-confirmed plate on its way from the picture to the list.
struct Flight: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let quad: Quad
}

/// Runs recognition for one trip: feeds frames through the pipeline, records what is confirmed and publishes what to draw.
@Observable
final class RecognitionSession {
    enum State: Equatable { case idle, starting, running, failed(String) }

    private(set) var state: State = .idle
    private(set) var overlays: [OverlayItem] = []
    private(set) var flights: [Flight] = []
    /// Newest first.
    private(set) var recent: [String] = []
    private(set) var plateCount = 0
    private(set) var startedAt: Date?
    private(set) var frameSize = CGSize(width: 16, height: 9)
    /// Set only when frames come from a file; the camera has its own preview layer.
    private(set) var previewImage: CGImage?
    private(set) var cameraSession: AVCaptureSessionBox?
    private(set) var thermalThrottled = false
    private(set) var tooDark = false
    private(set) var lensSmudged = false
    private(set) var detectorName = ""

    /// Smoothed cost of recent frames, shown when the performance display is on.
    struct Performance: Equatable {
        var framesPerSecond = 0.0
        var detectMilliseconds = 0.0
        var readMilliseconds = 0.0
        var regions = 0
        var reads = 0
    }
    private(set) var performance = Performance()
    @ObservationIgnored private var lastFrameInstant: ContinuousClock.Instant?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var tripID: UUID?
    @ObservationIgnored private var smoothers: [TrackID: QuadSmoother] = [:]
    /// What each outline currently shows; eased toward the true progress so it glides instead of jumping.
    @ObservationIgnored private var shownProgress: [TrackID: Double] = [:]
    @ObservationIgnored private let store: PlateStore
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let location: LocationProvider
    @ObservationIgnored private let feedback: Feedback
    @ObservationIgnored private var camera: CameraSource?
    @ObservationIgnored private let imageContext = CIContext()

    init(store: PlateStore, settings: AppSettings, location: LocationProvider, feedback: Feedback) {
        self.store = store
        self.settings = settings
        self.location = location
        self.feedback = feedback
    }

    var isActive: Bool { state == .starting || state == .running }

    /// A movie to read instead of the camera: for the simulator, tests and demos.
    static var debugVideoURL: URL? {
        ProcessInfo.processInfo.environment["PLATETRAIL_VIDEO"].map { URL(fileURLWithPath: $0) }
    }

    func start() {
        guard !isActive else { return }
        state = .starting
        overlays = []; flights = []; recent = []; plateCount = 0; smoothers = [:]; shownProgress = [:]; performance = Performance(); lastFrameInstant = nil
        task = Task { await run() }
    }

    func stop() {
        task?.cancel()
        task = nil
        camera?.stop()
        camera = nil
        cameraSession = nil
        location.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        let trip = tripID
        tripID = nil
        if state != .idle, case .failed = state {} else { state = .idle }
        overlays = []
        Task { if let trip { try? await store.endTrip(trip) } }
    }

    func dismissFailure() {
        state = .idle
    }

    func removeFlight(_ id: UUID) {
        flights.removeAll { $0.id == id }
    }

    private func run() async {
        do {
            let source: any FrameSource
            let paced: Bool
            if let url = Self.debugVideoURL {
                source = VideoFileSource(url: url)
                paced = true
            } else {
                guard CameraSource.isAvailable else { throw CameraSource.Failure.noCamera }
                guard await CameraSource.requestAccess() else { throw CameraSource.Failure.notAuthorized }
                let camera = CameraSource()
                switch settings.lens {
                case .wide: try camera.configure(telephoto: false, zoom: 1)
                case .wide2x: try camera.configure(telephoto: false, zoom: 2)
                case .telephoto: try camera.configure(telephoto: true, zoom: 1)
                }
                self.camera = camera
                cameraSession = AVCaptureSessionBox(camera.session)
                source = camera
                paced = false
            }

            let (detector, name, config) = await Self.makeDetector()
            detectorName = name
            let pipeline = Pipeline<AnyRegionDetector, PlateTextRecognizer, PlateVoter, String>(
                detector: detector, recognizer: PlateTextRecognizer(config: config), key: \.text)
            let trip = try await store.startTrip(detector: name)
            tripID = trip
            startedAt = .now
            if !ProcessInfo.processInfo.arguments.contains("-noLocation") { location.start() }
            UIApplication.shared.isIdleTimerDisabled = true
            state = .running

            let began = ContinuousClock.now
            let everyFrame = ProcessInfo.processInfo.arguments.contains("-videoEveryFrame")
            var lastConditionCheck = -10.0
            for try await frame in source.frames() {
                if Task.isCancelled { break }
                if paced {
                    // A file plays at its own speed, like the camera would. Tests ask for every frame instead,
                    // so their outcome does not depend on how fast the machine is.
                    let due = began + .milliseconds(Int(frame.time * 1000))
                    if everyFrame {
                    } else if due > .now {
                        try await Task.sleep(until: due, clock: .continuous)
                    } else if ContinuousClock.now - due > .milliseconds(120) {
                        // Behind schedule: drop this frame, as the camera would, instead of falling further behind.
                        continue
                    }
                    previewImage = imageContext.createCGImage(CIImage(cvPixelBuffer: frame.pixelBuffer), from: CGRect(origin: .zero, size: frame.size))
                }
                frameSize = frame.size
                let hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
                if hot != thermalThrottled {
                    thermalThrottled = hot
                    await pipeline.setMaximumReadsPerFrame(hot ? 1 : 4)
                }
                if frame.time - lastConditionCheck >= 2 {
                    lastConditionCheck = frame.time
                    let conditions = await FrameConditions.measure(frame)
                    tooDark = conditions.isDark
                    lensSmudged = conditions.isSmudged
                }
                let events = try await pipeline.process(frame)
                await apply(events, frame: frame, trip: trip)
                let stats = await pipeline.lastStats
                let now = ContinuousClock.now
                if let last = lastFrameInstant {
                    let seconds = Double((now - last).components.attoseconds) / 1e18 + Double((now - last).components.seconds)
                    let rate = seconds > 0 ? 1 / seconds : 0
                    // Smoothed, so the numbers can be read.
                    performance.framesPerSecond += (rate - performance.framesPerSecond) * 0.15
                    performance.detectMilliseconds += (stats.detectMilliseconds - performance.detectMilliseconds) * 0.15
                    performance.readMilliseconds += (stats.readMilliseconds - performance.readMilliseconds) * 0.15
                }
                performance.regions = stats.regions
                performance.reads = stats.reads
                lastFrameInstant = now
                // When hot, leave gaps between frames so the phone can cool.
                if hot { try await Task.sleep(for: .milliseconds(120)) }
            }
            if !Task.isCancelled { stop() }
        } catch {
            // Ending the trip cancels whatever was in flight; that is not a failure, whatever error it surfaces as.
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            camera?.stop()
            UIApplication.shared.isIdleTimerDisabled = false
            if let trip = tripID { try? await store.endTrip(trip) }
            tripID = nil
            state = .failed((error as? LocalizedError)?.errorDescription ?? String(describing: error))
        }
    }

    private func apply(_ events: [PipelineEvent<ConfirmedPlate>], frame: Frame, trip: UUID) async {
        var next: [OverlayItem] = []
        for event in events {
            switch event {
            case let .locking(id, quad, progress):
                // Progress can fall when a new frame disagrees with the earlier ones. That is shown, but eased.
                let shown = (shownProgress[id] ?? 0) + (progress - (shownProgress[id] ?? 0)) * 0.35
                shownProgress[id] = shown
                next.append(OverlayItem(id: id, quad: smooth(id, quad), phase: .locking(shown)))
            case let .recorded(id, quad, _):
                next.append(OverlayItem(id: id, quad: smooth(id, quad), phase: .recorded))
            case let .confirmed(id, quad, plate):
                let shown = smooth(id, quad)
                next.append(OverlayItem(id: id, quad: shown, phase: .recorded))
                let image = PerspectiveCropper.crop(quad, from: frame.pixelBuffer, outputHeight: 160).flatMap(Self.jpeg)
                let outcome = try? await store.record(text: plate.text, confidence: plate.confidence, image: image,
                                                      coordinate: location.coordinate, in: trip)
                if outcome == .added {
                    plateCount += 1
                    recent.insert(plate.text, at: 0)
                    if recent.count > 6 { recent.removeLast() }
                    flights.append(Flight(text: plate.text, quad: shown))
                    feedback.confirm(sound: settings.sound, haptics: settings.haptics)
                }
            case let .lost(id):
                smoothers[id] = nil
                shownProgress[id] = nil
            }
        }
        overlays = next
    }

    private func smooth(_ id: TrackID, _ quad: Quad) -> Quad {
        var smoother = smoothers[id] ?? QuadSmoother()
        let value = smoother.update(toward: quad)
        smoothers[id] = smoother
        return value
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The trained plate detector when the app has one, searching the part of the picture where vehicles are.
    /// Without it, the system rectangle detector with its strict shape rules.
    private static func makeDetector() async -> (AnyRegionDetector, String, PlateConfig) {
        if let url = Bundle.main.url(forResource: "PlateDetector", withExtension: "mlmodelc"),
           let model = try? await ModelRegionDetector(modelURL: url, minimumConfidence: 0.35) {
            // Vehicles are in the lower three quarters of the picture; the sky is not searched.
            let tiled = model.attentive(CGRect(x: 0, y: 0.2, width: 1, height: 0.78))
            return (AnyRegionDetector(tiled), ModelRegionDetector.identifier, .forModel)
        }
        return (AnyRegionDetector(RectangleRegionDetector(config: .initial)), RectangleRegionDetector.identifier, .initial)
    }
}

/// Lets the capture session be held by observable state.
struct AVCaptureSessionBox: Equatable {
    let session: AVCaptureSession
    init(_ session: AVCaptureSession) { self.session = session }
    static func == (a: Self, b: Self) -> Bool { a.session === b.session }
}

import AVFoundation
