import Foundation
import AVFoundation
import UIKit

enum CameraError: LocalizedError {
    case notReady
    case photoFailed

    var errorDescription: String? {
        switch self {
        case .notReady: return "Kamera belum siap."
        case .photoFailed: return "Foto tidak bisa diproses."
        }
    }
}

/// Owns the capture session: four lenses (Selfie / Ultra-Wide / Wide / Tele),
/// video recording (video-only file, soundtrack is muxed later), photo capture,
/// zoom, focus/exposure point and torch.
final class CameraController: NSObject, ObservableObject {
    enum Status: Equatable {
        case idle
        case requesting
        case ready
        case denied
        case unavailable
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var mode: CameraMode = .front
    @Published private(set) var captureMode: CaptureMode = .video
    @Published private(set) var isRecording = false
    @Published private(set) var isSwitching = false
    @Published private(set) var isCapturingPhoto = false
    @Published private(set) var zoomFactor: CGFloat = 1.0
    @Published private(set) var maxZoomFactor: CGFloat = 3.0
    @Published private(set) var hasFlash = false
    @Published private(set) var lastSwitchDuration: TimeInterval = 0

    let session = AVCaptureSession()

    var onRecordingStarted: (() -> Void)?
    var onRecordingFinished: ((URL?, Error?) -> Void)?

    private let sessionQueue = DispatchQueue(label: "com.apipsee.vaud.camera")
    private let movieOutput = AVCaptureMovieFileOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var currentDevice: AVCaptureDevice?

    private var isConfigured = false
    private var sessionMode: CameraMode = .front
    private var sessionCaptureMode: CaptureMode = .video
    private var recordingStartedAt: Date?
    private var stopRequested = false
    private var photoCompletions: [Int64: (Result<Data, Error>) -> Void] = [:]

    // MARK: - Lifecycle

    func prepare() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureIfNeeded()
        case .notDetermined:
            setStatus(.requesting)
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureIfNeeded()
                    } else {
                        self?.setStatus(.denied)
                    }
                }
            }
        case .denied, .restricted:
            setStatus(.denied)
        @unknown default:
            setStatus(.denied)
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning || self.isConfigured else { return }
            if self.movieOutput.isRecording {
                self.movieOutput.stopRecording()
            }
            self.session.stopRunning()
            self.isConfigured = false
        }
    }

    // MARK: - Configuration

    private func configureIfNeeded() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.isConfigured {
                if !self.session.isRunning {
                    self.session.startRunning()
                }
                self.setStatus(.ready)
                return
            }

            guard let device = CameraMode.front.device ?? CameraMode.wide.device,
                  let input = try? AVCaptureDeviceInput(device: device) else {
                self.setStatus(.unavailable)
                return
            }

            self.session.beginConfiguration()
            if self.session.canSetSessionPreset(.hd1920x1080) {
                self.session.sessionPreset = .hd1920x1080
            }
            if self.session.canAddInput(input) {
                self.session.addInput(input)
                self.videoInput = input
                self.currentDevice = device
                self.sessionMode = device.position == .front ? .front : .wide
            }
            if self.session.canAddOutput(self.movieOutput) {
                self.session.addOutput(self.movieOutput)
            }
            if self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
            }
            self.session.commitConfiguration()
            self.configureConnections()

            self.isConfigured = true
            self.session.startRunning()

            let flashAvailable = self.sessionCaptureMode == .photo
                ? self.photoOutput.supportedFlashModes.contains(.on)
                : device.hasTorch
            let maxZoom = min(3.0, device.maxAvailableVideoZoomFactor)

            self.publish {
                $0.status = .ready
                $0.mode = self.sessionMode
                $0.hasFlash = flashAvailable
                $0.maxZoomFactor = maxZoom
                $0.zoomFactor = 1.0
            }
        }
    }

    /// Orientation + mirroring for the movie and photo connections. Must run on `sessionQueue`.
    private func configureConnections() {
        let mirrored = sessionMode.isMirrored

        for connection in [movieOutput.connection(with: .video), photoOutput.connection(with: .video)] {
            guard let connection else { continue }
            Self.applyPortrait(connection)
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = mirrored
            }
        }
    }

    private static func applyPortrait(_ connection: AVCaptureConnection) {
        if #available(iOS 17.0, *) {
            if connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
                return
            }
        }
        if connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
    }

    private func preset(for captureMode: CaptureMode) -> AVCaptureSession.Preset {
        if captureMode == .photo, session.canSetSessionPreset(.photo) {
            return .photo
        }
        if session.canSetSessionPreset(.hd1920x1080) {
            return .hd1920x1080
        }
        return .high
    }

    // MARK: - Lens switching

    /// Selfie -> Ultra-Wide -> Wide -> Tele -> Selfie.
    func cycleMode() {
        guard !isRecording, !isSwitching else { return }
        setMode(mode.next)
    }

    func setMode(_ requested: CameraMode) {
        guard requested != mode, !isRecording, !isSwitching else { return }
        let requestedAt = Date()
        publish { $0.isSwitching = true }
        sessionQueue.async { [weak self] in
            self?.performSwitch(to: requested, requestedAt: requestedAt)
        }
    }

    private func performSwitch(to requested: CameraMode, requestedAt: Date) {
        guard isConfigured else {
            publish { $0.isSwitching = false }
            return
        }
        let resolved = resolveMode(requested)
        guard let device = resolved.device,
              let input = try? AVCaptureDeviceInput(device: device) else {
            publish { $0.isSwitching = false }
            return
        }

        let oldInput = videoInput
        session.beginConfiguration()
        if let oldInput {
            session.removeInput(oldInput)
        }
        var applied = resolved
        if session.canAddInput(input) {
            session.addInput(input)
            videoInput = input
            currentDevice = device
        } else if let oldInput, session.canAddInput(oldInput) {
            session.addInput(oldInput)
            applied = sessionMode
        }
        let preset = preset(for: sessionCaptureMode)
        if session.canSetSessionPreset(preset) {
            session.sessionPreset = preset
        }
        session.commitConfiguration()

        sessionMode = applied
        configureConnections()
        applyZoom(1.0)

        let flashAvailable = sessionCaptureMode == .photo
            ? photoOutput.supportedFlashModes.contains(.on)
            : device.hasTorch
        let maxZoom = min(3.0, device.maxAvailableVideoZoomFactor)
        let duration = Date().timeIntervalSince(requestedAt)

        publish {
            $0.mode = applied
            $0.isSwitching = false
            $0.zoomFactor = 1.0
            $0.maxZoomFactor = maxZoom
            $0.hasFlash = flashAvailable
            $0.lastSwitchDuration = duration
        }
    }

    private func resolveMode(_ requested: CameraMode) -> CameraMode {
        if requested.device != nil { return requested }
        if CameraMode.wide.device != nil { return .wide }
        if CameraMode.front.device != nil { return .front }
        return requested
    }

    // MARK: - Capture mode (photo / video)

    func setCaptureMode(_ newMode: CaptureMode) {
        guard newMode != captureMode, !isRecording else { return }
        publish { $0.captureMode = newMode }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.sessionCaptureMode = newMode
            guard self.isConfigured else { return }
            self.session.beginConfiguration()
            let preset = self.preset(for: newMode)
            if self.session.canSetSessionPreset(preset) {
                self.session.sessionPreset = preset
            }
            self.session.commitConfiguration()
            self.configureConnections()
            let flashAvailable = newMode == .photo
                ? self.photoOutput.supportedFlashModes.contains(.on)
                : (self.currentDevice?.hasTorch ?? false)
            self.publish { $0.hasFlash = flashAvailable }
        }
    }

    // MARK: - Zoom

    func setZoom(_ factor: CGFloat) {
        let clamped = max(1.0, min(factor, maxZoomFactor))
        publish { $0.zoomFactor = clamped }
        sessionQueue.async { [weak self] in
            self?.applyZoom(clamped)
        }
    }

    private func applyZoom(_ factor: CGFloat) {
        guard let device = currentDevice else { return }
        let limit = min(3.0, device.maxAvailableVideoZoomFactor)
        let clamped = max(1.0, min(factor, limit))
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = clamped
            device.unlockForConfiguration()
        } catch {
            // Zoom is best-effort; ignore configuration failures.
        }
    }

    // MARK: - Focus / exposure

    func focus(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExposure) {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .autoExposure
                }
                device.unlockForConfiguration()
            } catch {
                // Focus lock failed; the previous point stays active.
            }
        }
    }

    // MARK: - Flash / torch

    private var videoFlash: FlashSetting = .off
    private var autoTorchTask: Task<Void, Never>?

    /// Video flash is the torch: `.on` keeps it lit while recording, `.off` keeps it dark and
    /// `.auto` follows the sensor gain (high ISO = dark scene → torch on). Also stored while not
    /// recording so the next take honours the chip value.
    func setVideoFlash(_ flash: FlashSetting) {
        videoFlash = flash
        guard isRecording else { return }
        beginVideoFlash()
    }

    /// Main thread. Applies the stored flash setting for the recording that just started.
    private func beginVideoFlash() {
        autoTorchTask?.cancel()
        autoTorchTask = nil
        switch videoFlash {
        case .on:
            setTorch(true)
        case .off:
            setTorch(false)
        case .auto:
            evaluateAutoTorch()
            autoTorchTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    if Task.isCancelled { break }
                    self?.evaluateAutoTorch()
                }
            }
        }
    }

    /// Main thread. Kills the torch when the recording ends.
    private func endVideoFlash() {
        autoTorchTask?.cancel()
        autoTorchTask = nil
        setTorch(false)
    }

    func setTorch(_ on: Bool) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice else { return }
            self.applyTorch(on, to: device)
        }
    }

    /// sessionQueue only.
    private func applyTorch(_ on: Bool, to device: AVCaptureDevice) {
        guard device.hasTorch, device.isTorchAvailable else { return }
        do {
            try device.lockForConfiguration()
            if on {
                try? device.setTorchModeOn(level: 1.0)
            } else {
                device.torchMode = .off
            }
            device.unlockForConfiguration()
        } catch {
            // Torch not available right now.
        }
    }

    /// sessionQueue only. Auto flash in video: torch on when the sensor gain is near its ceiling.
    private func evaluateAutoTorch() {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentDevice, device.hasTorch, device.isTorchAvailable else { return }
            let dark = device.iso >= device.activeFormat.maxISO * 0.55
            self.applyTorch(dark, to: device)
        }
    }

    // MARK: - Photo capture

    func capturePhoto(flash: FlashSetting, completion: @escaping (Result<Data, Error>) -> Void) {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, !self.isRecording,
                  let connection = self.photoOutput.connection(with: .video), connection.isEnabled else {
                DispatchQueue.main.async { completion(.failure(CameraError.notReady)) }
                return
            }
            self.configureConnections()
            let settings = AVCapturePhotoSettings()
            settings.photoQualityPrioritization = .balanced
            let wanted = flash.avFlashMode
            if self.photoOutput.supportedFlashModes.contains(wanted) {
                settings.flashMode = wanted
            }
            self.photoCompletions[settings.uniqueID] = completion
            self.publish { $0.isCapturingPhoto = true }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    // MARK: - Video recording

    func startRecording() {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, self.session.isRunning, !self.movieOutput.isRecording,
                  self.movieOutput.connection(with: .video)?.isEnabled == true else {
                self?.publish { $0.isRecording = false }
                return
            }
            self.stopRequested = false
            self.recordingStartedAt = Date()
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("vaud-clip-\(UUID().uuidString).mov")
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
            self.publish { $0.isRecording = true }
        }
    }

    func stopRecording() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.stopRequested = true
            if self.movieOutput.isRecording {
                self.movieOutput.stopRecording()
            }
        }
    }

    // MARK: - Helpers

    private func setStatus(_ newStatus: Status) {
        DispatchQueue.main.async {
            if self.status != newStatus {
                self.status = newStatus
                self.objectWillChange.send()
            }
        }
    }

    private func publish(_ update: @escaping (CameraController) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            update(self)
        }
    }
}

// MARK: - AVCaptureFileOutputRecordingDelegate

extension CameraController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput,
                    didStartRecordingTo fileURL: URL,
                    from connections: [AVCaptureConnection]) {
        DispatchQueue.main.async { [weak self] in
            self?.onRecordingStarted?()
            self?.beginVideoFlash()
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput,
                    didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection],
                    error: Error?) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let started = self.recordingStartedAt
            let elapsed = started.map { Date().timeIntervalSince($0) } ?? 0
            self.recordingStartedAt = nil

            var failure: Error? = error
            if let error = error as NSError?,
               error.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true {
                failure = nil
            }
            if failure == nil, elapsed < 0.35, !self.stopRequested {
                failure = NSError(domain: "com.apipsee.vaud.camera", code: -1,
                                  userInfo: [NSLocalizedDescriptionKey: "Rekaman terlalu singkat."])
            }

            self.publish { $0.isRecording = false }
            DispatchQueue.main.async {
                self.endVideoFlash()
                if let failure {
                    self.onRecordingFinished?(nil, failure)
                } else {
                    self.onRecordingFinished?(outputFileURL, nil)
                }
            }
        }
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        let uniqueID = photo.resolvedSettings.uniqueID
        let data = error == nil ? photo.fileDataRepresentation() : nil
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let completion = self.photoCompletions.removeValue(forKey: uniqueID)
            self.publish { $0.isCapturingPhoto = false }
            DispatchQueue.main.async {
                if let error {
                    completion?(.failure(error))
                } else if let data {
                    completion?(.success(data))
                } else {
                    completion?(.failure(CameraError.photoFailed))
                }
            }
        }
    }
}
