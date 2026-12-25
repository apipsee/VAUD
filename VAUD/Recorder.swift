import Foundation
import SwiftUI
import UIKit

/// Coordinates the whole record → mux → preview flow plus photo capture and microphone control.
///
/// Owns the library store, the audio engine, the camera controller and the mic controller, and is
/// injected into the SwiftUI tree as an environment object (together with its children).
@MainActor
final class Recorder: ObservableObject {
    let library: LibraryStore
    let audio: AudioEngine
    let camera: CameraController
    let mic: MicInputController

    @Published private(set) var isRecording = false
    @Published private(set) var isProcessing = false
    @Published private(set) var isCapturingPhoto = false
    @Published private(set) var elapsed: TimeInterval = 0
    /// Remaining seconds of the photo self-timer; nil while not counting down.
    @Published private(set) var countdown: Int?
    /// Increments on every shutter press so the UI can flash the preview.
    @Published private(set) var shutterTick = 0
    @Published var result: TakeResult?
    @Published var alert: RecorderAlert?

    private var timerTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    private var processingWatchdog: Task<Void, Never>?
    private var startWatchdog: Task<Void, Never>?
    private var recordStart: Date?
    private var activeTrack: Track?

    init() {
        let library = LibraryStore()
        let audio = AudioEngine()
        let camera = CameraController()
        let mic = MicInputController(audio: audio)
        self.library = library
        self.audio = audio
        self.camera = camera
        self.mic = mic

        camera.onRecordingStarted = { [weak self] in
            self?.recordingDidStart()
        }
        camera.onRecordingFinished = { [weak self] url, error in
            self?.recordingDidFinish(url: url, error: error)
        }
        audio.onPlaybackEnded = { [weak self] in
            guard let self, self.isRecording else { return }
            // Soundtrack finished → close the take automatically.
            self.stopRecording()
        }
    }

    // MARK: - Derived state

    var selectedTrack: Track? { library.selectedTrack }

    var recordProgress: Double {
        guard audio.duration > 0 else { return 0 }
        return min(1, max(0, elapsed / audio.duration))
    }

    /// True while a take (video or photo) or its self-timer is in flight.
    var isBusy: Bool { isRecording || isCapturingPhoto || countdown != nil }

    // MARK: - Soundtrack selection

    func selectTrack(_ track: Track, toggleIfSame: Bool = false) {
        let url = library.trackURL(for: track)
        if toggleIfSame, library.selectedTrackID == track.id, audio.loadedURL == url {
            audio.togglePlayPause()
            return
        }
        library.select(track.id)
        if audio.loadedURL != url { audio.load(url: url) }
        audio.playFromStart()
    }

    /// Imports an audio file, selects it and starts playback. Returns an error message on failure.
    func importTrack(from url: URL, title: String? = nil, artist: String? = nil) async -> String? {
        do {
            let track = try await library.importTrack(from: url, title: title, artist: artist)
            selectTrack(track)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Make sure the audio engine holds the currently selected track (without playing by default).
    func syncSelection(autoplay: Bool = false) {
        guard let track = library.selectedTrack else {
            audio.unload()
            return
        }
        let url = library.trackURL(for: track)
        if audio.loadedURL != url { audio.load(url: url) }
        if autoplay { audio.playFromStart() }
    }

    func togglePlayback() {
        guard let track = library.selectedTrack else { return }
        let url = library.trackURL(for: track)
        if audio.loadedURL != url { audio.load(url: url) }
        audio.togglePlayPause()
    }

    // MARK: - Lens & capture mode

    /// Selfie → Ultra-Wide → Wide → Tele → Selfie.
    func cycleLens() {
        guard !isBusy else { return }
        camera.cycleMode()
    }

    func setLens(_ mode: CameraMode) {
        guard !isBusy else { return }
        camera.setMode(mode)
    }

    func setCaptureMode(_ mode: CaptureMode) {
        guard mode != camera.captureMode, !isRecording, !isProcessing, !isCapturingPhoto else { return }
        cancelCountdown()
        camera.setCaptureMode(mode)
        Haptics.tap()
    }

    /// Photo flash + video torch share one setting (Auto → On → Off).
    func setFlash(_ flash: FlashSetting) {
        camera.setVideoFlash(flash)
    }

    // MARK: - Microphone

    func setMic(_ enabled: Bool) {
        guard enabled != mic.isEnabled else { return }
        mic.setEnabled(enabled)
        if let error = mic.lastError {
            alert = RecorderAlert(title: "Mikrofon tidak aktif", message: error)
        }
    }

    // MARK: - Shutter

    /// Single entry point for the record button: photo → capture (with optional self-timer),
    /// video → start / stop.
    func shutter(flash: FlashSetting, aspect: PhotoAspect, timer: TimerSetting) {
        switch camera.captureMode {
        case .photo:
            beginPhotoCountdown(flash: flash, aspect: aspect, seconds: timer.seconds)
        case .video:
            if isRecording {
                stopRecording()
            } else {
                camera.setVideoFlash(flash)
                startRecording()
            }
        }
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
    }

    private func beginPhotoCountdown(flash: FlashSetting, aspect: PhotoAspect, seconds: Int) {
        guard !isRecording, !isProcessing, !isCapturingPhoto, countdown == nil else { return }
        if let problem = cameraProblem() {
            alert = problem
            return
        }
        guard seconds > 0 else {
            performPhotoCapture(flash: flash, aspect: aspect)
            return
        }
        countdownTask?.cancel()
        countdown = seconds
        Haptics.impact(.light)
        countdownTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var remaining = seconds
            while remaining > 0 {
                if Task.isCancelled { return }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                remaining -= 1
                if remaining > 0 {
                    self.countdown = remaining
                    Haptics.tap()
                } else {
                    self.countdown = nil
                }
            }
            self.countdownTask = nil
            self.performPhotoCapture(flash: flash, aspect: aspect)
        }
    }

    private func performPhotoCapture(flash: FlashSetting, aspect: PhotoAspect) {
        guard camera.status == .ready, !isCapturingPhoto else {
            if let problem = cameraProblem() { alert = problem }
            return
        }
        isCapturingPhoto = true
        shutterTick += 1
        Haptics.impact(.medium)
        let trackTitle = library.selectedTrack?.title
        camera.capturePhoto(flash: flash) { [weak self] result in
            guard let self else { return }
            self.isCapturingPhoto = false
            switch result {
            case .failure(let error):
                self.alert = RecorderAlert(title: "Foto gagal diambil", message: error.localizedDescription)
            case .success(let data):
                self.finishPhoto(data: data, aspect: aspect, trackTitle: trackTitle)
            }
        }
    }

    private func finishPhoto(data: Data, aspect: PhotoAspect, trackTitle: String?) {
        guard !data.isEmpty else {
            alert = RecorderAlert(title: "Foto gagal diproses", message: "Data foto tidak bisa dibaca.")
            return
        }
        Task { @MainActor [weak self] in
            // Crop + JPEG encode a 12 MP photo off the main thread.
            let jpeg = await Task.detached(priority: .userInitiated) {
                Self.preparedJPEG(from: data, aspect: aspect)
            }.value
            guard let self else { return }
            guard let jpeg else {
                self.alert = RecorderAlert(title: "Foto gagal diproses", message: "Foto tidak bisa diolah.")
                return
            }
            do {
                let take = try self.library.registerPhoto(data: jpeg, trackTitle: trackTitle)
                self.result = TakeResult(take: take, url: self.library.takeURL(for: take))
                Haptics.notify(.success)
            } catch {
                self.alert = RecorderAlert(title: "Foto gagal disimpan", message: error.localizedDescription)
            }
        }
    }

    nonisolated private static func preparedJPEG(from data: Data, aspect: PhotoAspect) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        return image.cropped(toAspect: aspect.ratio).jpegData(compressionQuality: 0.92)
    }

    // MARK: - Video recording

    func startRecording() {
        guard !isRecording, !isProcessing, !isCapturingPhoto, countdown == nil else { return }
        guard let track = library.selectedTrack else {
            alert = RecorderAlert(title: "Belum ada soundtrack", message: "Pilih soundtrack dulu sebelum merekam.")
            return
        }
        if let problem = cameraProblem() {
            alert = problem
            return
        }

        let url = library.trackURL(for: track)
        if audio.loadedURL != url { audio.load(url: url) }
        guard audio.loadedURL == url, audio.duration > 0.25 else {
            alert = RecorderAlert(title: "Audio tidak bisa diputar", message: "Pilih soundtrack lain atau impor ulang filenya.")
            return
        }

        activeTrack = track
        recordStart = nil
        elapsed = 0
        isProcessing = false
        isRecording = true
        Haptics.impact(.medium)
        camera.startRecording()
        armStartWatchdog()
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        isProcessing = true
        timerTask?.cancel()
        timerTask = nil
        startWatchdog?.cancel()
        startWatchdog = nil
        audio.stop()
        camera.stopRecording()
        Haptics.impact(.light)
    }

    /// Stop everything when the app is backgrounded (the take is still muxed and kept).
    func handleBackground() {
        cancelCountdown()
        audio.stop()
        if isRecording { stopRecording() }
    }

    private func cameraProblem() -> RecorderAlert? {
        switch camera.status {
        case .denied:
            return RecorderAlert(
                title: "Izin kamera diperlukan",
                message: "Aktifkan akses kamera untuk VAUD di Pengaturan.",
                showSettings: true
            )
        case .unavailable:
            return RecorderAlert(title: "Kamera tidak tersedia", message: "VAUD butuh kamera iPhone untuk merekam.")
        case .idle, .requesting:
            return RecorderAlert(title: "Kamera belum siap", message: "Tunggu sebentar sampai pratinjau kamera muncul.")
        case .ready:
            return nil
        }
    }

    // MARK: - Camera callbacks

    private func recordingDidStart() {
        guard isRecording, let track = activeTrack else { return }
        startWatchdog?.cancel()
        startWatchdog = nil
        recordStart = Date()
        mic.beginCapture()
        let url = library.trackURL(for: track)
        if audio.loadedURL != url { audio.load(url: url) }
        audio.playFromStart()
        startTimer()
    }

    private func recordingDidFinish(url: URL?, error: Error?) {
        startWatchdog?.cancel()
        startWatchdog = nil
        timerTask?.cancel()
        timerTask = nil

        let micURL = mic.finishCapture()
        let wasActive = isRecording || isProcessing

        func discard() {
            try? FileManager.default.removeItem(at: url ?? URL(fileURLWithPath: "/dev/null"))
            if let micURL { try? FileManager.default.removeItem(at: micURL) }
        }

        guard let url, error == nil else {
            discard()
            resetAfterFailure()
            if wasActive {
                alert = RecorderAlert(title: "Rekaman gagal", message: error?.localizedDescription ?? "Kamera berhenti mendadak.")
            }
            return
        }

        let recorded = recordStart.map { Date().timeIntervalSince($0) } ?? 0
        guard let track = activeTrack, recorded >= 0.35 else {
            // Too short (or the camera never really started): drop it silently.
            discard()
            resetAfterFailure()
            return
        }

        let trackURL = library.trackURL(for: track)
        let trackTitle = track.title
        let outputURL = library.makeTakeURL()
        let micMode = mic.noiseSuppression
        armProcessingWatchdog()

        Task { [weak self] in
            guard let self else { return }
            do {
                // "Tinggi" noise suppression adds an offline gate + high-pass on the mic track.
                let exportMicURL = await Task.detached(priority: .userInitiated) { () -> URL? in
                    guard let micURL else { return nil }
                    return (try? MicPostProcessor.processed(url: micURL, mode: micMode)) ?? micURL
                }.value

                let output = try await VideoExporter.mux(videoURL: url,
                                                        audioURL: trackURL,
                                                        micURL: exportMicURL,
                                                        to: outputURL)
                try? FileManager.default.removeItem(at: url)
                if let micURL { try? FileManager.default.removeItem(at: micURL) }
                if let exportMicURL, exportMicURL != micURL { try? FileManager.default.removeItem(at: exportMicURL) }
                let take = self.library.registerTake(at: output.url, duration: output.duration, trackTitle: trackTitle)
                self.processingWatchdog?.cancel()
                self.processingWatchdog = nil
                self.isProcessing = false
                self.isRecording = false
                self.elapsed = 0
                self.activeTrack = nil
                self.result = TakeResult(take: take, url: output.url)
                Haptics.notify(.success)
            } catch {
                try? FileManager.default.removeItem(at: outputURL)
                if let micURL { try? FileManager.default.removeItem(at: micURL) }
                self.processingWatchdog?.cancel()
                self.processingWatchdog = nil
                self.resetAfterFailure()
                self.alert = RecorderAlert(title: "Gagal mengekspor video", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Watchdogs & timers

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self, self.isRecording, let start = self.recordStart else { return }
                self.elapsed = Date().timeIntervalSince(start)
                if self.elapsed > 600 {
                    self.stopRecording()
                    return
                }
            }
        }
    }

    private func armStartWatchdog() {
        startWatchdog?.cancel()
        startWatchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, !Task.isCancelled, self.isRecording, self.recordStart == nil else { return }
            self.resetAfterFailure()
            self.camera.stopRecording()
            self.mic.cancelCapture()
            self.alert = RecorderAlert(title: "Kamera tidak merespons", message: "Coba mulai merekam lagi.")
        }
    }

    private func armProcessingWatchdog() {
        processingWatchdog?.cancel()
        processingWatchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard let self, !Task.isCancelled, self.isProcessing else { return }
            self.resetAfterFailure()
            self.alert = RecorderAlert(title: "Rekaman gagal diproses", message: "Coba rekam lagi.")
        }
    }

    private func resetAfterFailure() {
        timerTask?.cancel()
        timerTask = nil
        startWatchdog?.cancel()
        startWatchdog = nil
        processingWatchdog?.cancel()
        processingWatchdog = nil
        isRecording = false
        isProcessing = false
        elapsed = 0
        recordStart = nil
        activeTrack = nil
    }
}
