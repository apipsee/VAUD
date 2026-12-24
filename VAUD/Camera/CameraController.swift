import Foundation
import AVFoundation
import UIKit

/// Owns the front-facing capture session and records silent video into a temporary .mov file.
/// The soundtrack is added later by `VideoExporter` (video-only capture, no microphone).
final class CameraController: NSObject, ObservableObject {
    enum Status: Equatable {
        case idle
        case requesting
        case ready
        case denied
        case unavailable
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var isRecording = false

    let session = AVCaptureSession()

    /// Called on the main thread when the file output has really started writing.
    var onRecordingStarted: (() -> Void)?
    /// Called on the main thread when the file output finished (URL or error).
    var onRecordingFinished: ((URL?, Error?) -> Void)?

    private let sessionQueue = DispatchQueue(label: "com.apipsee.vaud.camera")
    private let movieOutput = AVCaptureMovieFileOutput()
    private var isConfigured = false
    private var startRequestedAt: Date?
    private var stopRequested = false

    /// UI tests and unit tests host the app without a camera: never trigger the permission alert.
    private var isTestEnvironment: Bool {
        ProcessInfo.processInfo.arguments.contains("-uitest") || NSClassFromString("XCTestCase") != nil
    }

    // MARK: - Permissions & configuration

    /// Ask for camera access if needed and start the session.
    func prepare() {
        if isTestEnvironment {
            setStatus(.unavailable)
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureIfNeeded()
        case .notDetermined:
            guard status != .requesting else { return }
            status = .requesting
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.configureIfNeeded()
                    } else {
                        self.status = .denied
                    }
                }
            }
        case .denied, .restricted:
            setStatus(.denied)
        @unknown default:
            setStatus(.denied)
        }
    }

    private func setStatus(_ newStatus: Status) {
        if Thread.isMainThread {
            if status != newStatus { status = newStatus }
        } else {
            DispatchQueue.main.async {
                if self.status != newStatus { self.status = newStatus }
            }
        }
    }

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

            self.session.beginConfiguration()
            if self.session.canSetSessionPreset(.hd1920x1080) {
                self.session.sessionPreset = .hd1920x1080
            }

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
                    ?? AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else {
                self.session.commitConfiguration()
                self.setStatus(.unavailable)
                return
            }
            self.session.addInput(input)

            if self.session.canAddOutput(self.movieOutput) {
                self.session.addOutput(self.movieOutput)
            }
            self.session.commitConfiguration()

            self.configureOutputConnections()
            self.isConfigured = true
            self.session.startRunning()
            self.setStatus(.ready)
        }
    }

    /// Session lifecycle (called from HomeView.onAppear / onDisappear).
    func startSession() {
        prepare()
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    // MARK: - Recording

    func startRecording() {
        sessionQueue.async { [weak self] in
            guard let self, self.isConfigured else { return }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            self.configureOutputConnections()
            guard !self.movieOutput.isRecording else { return }
            self.startRequestedAt = Date()
            self.stopRequested = false
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("vaud-\(UUID().uuidString).mov")
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopRecording() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.movieOutput.isRecording {
                self.movieOutput.stopRecording()
            } else if self.startRequestedAt != nil {
                // Start is still in flight — remember to stop as soon as it begins.
                self.stopRequested = true
            }
        }
    }

    private func configureOutputConnections() {
        guard let connection = movieOutput.connection(with: .video) else { return }
        Self.applyPortrait(connection)
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }

    /// Portrait output, with the modern rotation API on iOS 17+.
    static func applyPortrait(_ connection: AVCaptureConnection) {
        if #available(iOS 17.0, *) {
            if connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        } else if connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
    }
}

// MARK: - AVCaptureFileOutputRecordingDelegate

extension CameraController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.stopRequested {
                self.stopRequested = false
                self.movieOutput.stopRecording()
                return
            }
            DispatchQueue.main.async {
                self.isRecording = true
                self.onRecordingStarted?()
            }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        sessionQueue.async { [weak self] in
            self?.startRequestedAt = nil
            self?.stopRequested = false
        }
        let nsError = error as NSError?
        let finishedOK = error == nil || (nsError?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false)
        DispatchQueue.main.async {
            self.isRecording = false
            if finishedOK {
                self.onRecordingFinished?(outputFileURL, nil)
            } else {
                self.onRecordingFinished?(nil, error)
            }
        }
    }
}
