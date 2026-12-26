@preconcurrency import AVFoundation
import Foundation
import RecognitionPipeline

/// The live camera as a source of upright frames. Only the newest frame is kept: a slow consumer skips frames, it never falls behind.
nonisolated final class CameraSource: NSObject, FrameSource, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Failure: Error, LocalizedError {
        case noCamera, notAuthorized, cannotConfigure

        var errorDescription: String? {
            switch self {
            case .noCamera: String(localized: "This device has no camera PlateTrail can use.")
            case .notAuthorized: String(localized: "PlateTrail needs the camera to read plates. Allow it in Settings.")
            case .cannotConfigure: String(localized: "The camera could not be set up.")
            }
        }
    }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera.frames", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private var device: AVCaptureDevice?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var continuation: AsyncThrowingStream<Frame, Error>.Continuation?
    private var startTime: CMTime?

    static var isAvailable: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    }

    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
    }

    /// - Parameters:
    ///   - telephoto: use the telephoto camera when the phone has one.
    ///   - zoom: zoom factor on the chosen camera.
    ///   - shortExposure: keep each frame's exposure to 1/500 s or less. Plate cameras use 1/1000 s at highway speed;
    ///     a phone's automatic exposure goes far longer in shade, and a plate moving across the frame smears.
    func configure(telephoto: Bool, zoom: CGFloat, shortExposure: Bool = false) throws {
        let type: AVCaptureDevice.DeviceType = telephoto ? .builtInTelephotoCamera : .builtInWideAngleCamera
        guard let device = AVCaptureDevice.default(type, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { throw Failure.noCamera }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach(session.removeInput)
        session.sessionPreset = session.canSetSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .hd1920x1080
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { throw Failure.cannotConfigure }
        session.addInput(input)
        if !session.outputs.contains(output) {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddOutput(output) else { throw Failure.cannotConfigure }
            session.addOutput(output)
        }
        if (try? device.lockForConfiguration()) != nil {
            device.videoZoomFactor = min(max(zoom, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            // Exposure stays automatic; only how long it may take is capped. `.invalid` hands the limit back to the system.
            let cap = CMTime(value: 1, timescale: 500), shortest = device.activeFormat.minExposureDuration
            device.activeMaxExposureDuration = shortExposure ? max(cap, shortest) : .invalid
            device.unlockForConfiguration()
        }
        self.device = device
        // Keep frames upright however the phone is held, so the rest of the pipeline never thinks about rotation.
        let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        self.rotation = rotation
        applyRotation(rotation.videoRotationAngleForHorizonLevelCapture)
        rotationObservation = rotation.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.new]) { [weak self] coordinator, _ in
            self?.applyRotation(coordinator.videoRotationAngleForHorizonLevelCapture)
        }
    }

    private func applyRotation(_ angle: CGFloat) {
        guard let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    /// Touched only on `queue`.
    private var observers: [any NSObjectProtocol] = []
    /// Told when the camera is taken away, with the reason, and with nil when it is back. Set before `frames()`.
    var onPause: (@Sendable (String?) -> Void)?
    /// Keeps the camera's frames as films, when asked to. Set before `frames()`.
    var recorder: FootageRecorder?

    private static func reason(_ note: Notification) -> String {
        guard let value = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue,
              let reason = AVCaptureSession.InterruptionReason(rawValue: value) else { return "unknown" }
        return switch reason {
        case .videoDeviceNotAvailableInBackground: "app in background"
        case .audioDeviceInUseByAnotherClient: "sound in use elsewhere"
        case .videoDeviceInUseByAnotherClient: "camera in use elsewhere"
        case .videoDeviceNotAvailableWithMultipleForegroundApps: "several apps on screen"
        case .videoDeviceNotAvailableDueToSystemPressure: "phone too hot or too busy"
        default: "reason \(value)"
        }
    }

    func frames() -> AsyncThrowingStream<Frame, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            self.queue.async {
                self.continuation = continuation
                self.startTime = nil
                // The camera can stop underneath the app: a media-services reset, or a call taking it over. When it can run
                // again it is started again, so a trip does not sit there with a frozen picture.
                self.observers = [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.interruptionEndedNotification, AVCaptureSession.wasInterruptedNotification].map { name in
                    NotificationCenter.default.addObserver(forName: name, object: self.session, queue: nil) { [weak self] note in
                        guard let self else { return }
                        if name == AVCaptureSession.wasInterruptedNotification { self.recorder?.pause(); self.onPause?(Self.reason(note)); return }
                        self.restart()
                    }
                }
                if !self.session.isRunning { self.session.startRunning() }
            }
            continuation.onTermination = { [weak self] _ in self?.stop() }
        }
    }

    /// Starts the camera again, and once more a few seconds later as long as it will not: until it runs, the trip says so.
    private func restart() {
        queue.async {
            guard self.continuation != nil else { return }
            if !self.session.isRunning { self.session.startRunning() }
            if self.session.isRunning { self.recorder?.resume(); self.onPause?(nil); return }
            self.recorder?.pause()
            self.onPause?("camera stopped")
            self.queue.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, !self.session.isRunning, !self.session.isInterrupted else { return }
                self.restart()
            }
        }
    }

    func stop() {
        queue.async {
            self.observers.forEach(NotificationCenter.default.removeObserver)
            self.observers = []
            self.recorder?.finish()
            self.continuation?.finish()
            self.continuation = nil
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let stamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if startTime == nil { startTime = stamp }
        let time = (stamp - startTime!).seconds
        continuation?.yield(Frame(pixelBuffer: buffer, time: time))
        recorder?.add(buffer, at: time)
    }
}
