import Foundation
import SwiftUI

/// Coordinates the whole record → mux → preview flow.
///
/// Owns the library store, the audio engine and the camera controller, and is injected
/// into the SwiftUI tree as an environment object (together with its three children).
@MainActor
final class Recorder: ObservableObject {
    let library: LibraryStore
    let audio: AudioEngine
    let camera: CameraController

    @Published private(set) var isRecording = false
    @Published private(set) var isProcessing = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published var result: TakeResult?
    @Published var alert: RecorderAlert?

    private var timerTask: Task<Void, Never>?
    private var processingWatchdog: Task<Void, Never>?
    private var startWatchdog: Task<Void, Never>?
    private var recordStart: Date?
    private var activeTrack: Track?

    init() {
        let library = LibraryStore()
        let audio = AudioEngine()
        let camera = CameraController()
        self.library = library
        self.audio = audio
        self.camera = camera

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

    // MARK: - Recording

    func startRecording() {
        guard !isRecording, !isProcessing else { return }
        guard let track = library.selectedTrack else {
            alert = RecorderAlert(title: "Belum ada soundtrack", message: "Pilih soundtrack dulu sebelum merekam.")
            return
        }
        switch camera.status {
        case .denied:
            alert = RecorderAlert(
                title: "Izin kamera diperlukan",
                message: "Aktifkan akses kamera untuk VAUD di Pengaturan.",
                showSettings: true
            )
            return
        case .unavailable:
            alert = RecorderAlert(title: "Kamera tidak tersedia", message: "VAUD butuh kamera depan iPhone untuk merekam.")
            return
        case .idle, .requesting:
            alert = RecorderAlert(title: "Kamera belum siap", message: "Tunggu sebentar sampai pratinjau kamera muncul.")
            return
        case .ready:
            break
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
        audio.stop()
        if isRecording { stopRecording() }
    }

    // MARK: - Camera callbacks

    private func recordingDidStart() {
        guard isRecording, let track = activeTrack else { return }
        startWatchdog?.cancel()
        startWatchdog = nil
        recordStart = Date()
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

        let wasActive = isRecording || isProcessing

        guard let url, error == nil else {
            if let url { try? FileManager.default.removeItem(at: url) }
            resetAfterFailure()
            if wasActive {
                alert = RecorderAlert(title: "Rekaman gagal", message: error?.localizedDescription ?? "Kamera berhenti mendadak.")
            }
            return
        }

        let recorded = recordStart.map { Date().timeIntervalSince($0) } ?? 0
        guard let track = activeTrack, recorded >= 0.35 else {
            // Too short (or the camera never really started): drop it silently.
            try? FileManager.default.removeItem(at: url)
            resetAfterFailure()
            return
        }

        let trackURL = library.trackURL(for: track)
        let trackTitle = track.title
        let outputURL = library.makeTakeURL()
        armProcessingWatchdog()

        Task { [weak self] in
            guard let self else { return }
            do {
                let output = try await VideoExporter.mux(videoURL: url, audioURL: trackURL, to: outputURL)
                try? FileManager.default.removeItem(at: url)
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
