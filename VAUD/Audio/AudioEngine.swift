import Foundation
import AVFoundation
import Combine

/// Plays an audio file through `AVAudioEngine` and publishes FFT bars taken from the
/// mixer output, so the visualiser always follows the file — never the microphone.
final class AudioEngine: ObservableObject {
    static let barCount = 32

    @Published private(set) var isPlaying = false
    @Published private(set) var bars: [Float] = Array(repeating: 0, count: AudioEngine.barCount)
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var loadedURL: URL?
    @Published private(set) var lastError: String?

    /// Called on the main thread when the file reaches its end by itself.
    var onPlaybackEnded: (() -> Void)?

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let analyzer = SpectrumAnalyzer(barCount: AudioEngine.barCount)
    private var file: AVAudioFile?
    private var engineConfigured = false
    private var isPaused = false
    private var generation = 0
    private var timeTask: Task<Void, Never>?
    private let silentBars = [Float](repeating: 0, count: AudioEngine.barCount)

    deinit {
        timeTask?.cancel()
    }

    // MARK: - Loading

    func load(url: URL) {
        if loadedURL == url, file != nil { return }
        hardStop()
        do {
            let audioFile = try AVAudioFile(forReading: url)
            guard audioFile.length > 0, audioFile.processingFormat.sampleRate > 0 else {
                throw LibraryError.unreadableAudio
            }
            file = audioFile
            loadedURL = url
            duration = Double(audioFile.length) / audioFile.processingFormat.sampleRate
            currentTime = 0
            lastError = nil
            if engineConfigured {
                engine.disconnectNodeOutput(player)
                engine.connect(player, to: engine.mainMixerNode, format: audioFile.processingFormat)
            }
        } catch {
            file = nil
            loadedURL = nil
            duration = 0
            currentTime = 0
            lastError = "Audio tidak bisa diputar."
        }
    }

    func unload() {
        hardStop()
        file = nil
        loadedURL = nil
        duration = 0
        currentTime = 0
    }

    // MARK: - Transport

    func playFromStart() {
        guard let file else { return }
        guard ensureEngine() else { return }
        generation += 1
        let token = generation
        player.stop()
        player.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                self.isPlaying = false
                self.isPaused = false
                self.currentTime = self.duration
                self.onPlaybackEnded?()
            }
        }
        player.play()
        isPlaying = true
        isPaused = false
        currentTime = 0
        startTimeTask()
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else if isPaused {
            resume()
        } else {
            playFromStart()
        }
    }

    func pause() {
        guard isPlaying else { return }
        player.pause()
        isPlaying = false
        isPaused = true
        timeTask?.cancel()
        timeTask = nil
        updateCurrentTime()
    }

    func resume() {
        guard isPaused, file != nil else { return }
        guard ensureEngine() else { return }
        player.play()
        isPlaying = true
        isPaused = false
        startTimeTask()
    }

    /// Stops playback but keeps the file loaded (so the visualiser panel still shows the track).
    func stop() {
        guard loadedURL != nil || isPlaying || isPaused else { return }
        hardStop()
        currentTime = 0
    }

    // MARK: - Engine

    private func hardStop() {
        generation += 1
        player.stop()
        timeTask?.cancel()
        timeTask = nil
        isPlaying = false
        isPaused = false
        bars = silentBars
        if engineConfigured && engine.isRunning {
            engine.pause()
        }
        if engineConfigured {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    @discardableResult
    private func ensureEngine() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            lastError = "Sesi audio gagal disiapkan."
        }

        if !engineConfigured {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: file?.processingFormat)
            engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
                self?.handleTap(buffer)
            }
            engine.prepare()
            engineConfigured = true
        }

        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                lastError = "Engine audio gagal dijalankan."
                return false
            }
        }
        return true
    }

    /// Audio render thread.
    private func handleTap(_ buffer: AVAudioPCMBuffer) {
        let levels = analyzer.process(buffer)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isPlaying else { return }
            self.bars = levels
        }
    }

    // MARK: - Clock

    private func startTimeTask() {
        timeTask?.cancel()
        timeTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 80_000_000)
                guard let self, self.isPlaying else { return }
                self.updateCurrentTime()
            }
        }
    }

    private func updateCurrentTime() {
        guard let nodeTime = player.lastRenderTime,
              let playerTime = player.playerTime(forNodeTime: nodeTime),
              playerTime.sampleRate > 0 else { return }
        let seconds = Double(playerTime.sampleTime) / playerTime.sampleRate
        currentTime = min(max(0, seconds), duration)
    }
}
