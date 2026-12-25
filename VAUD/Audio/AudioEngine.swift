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
                // Re-wiring a live graph can throw inside AVAudioEngine, so hold the engine while
                // the player is reconnected (this also keeps the microphone tap installed).
                let wasRunning = engine.isRunning
                if wasRunning { engine.pause() }
                engine.disconnectNodeOutput(player)
                engine.connect(player, to: engine.mainMixerNode, format: audioFile.processingFormat)
                if wasRunning { try? engine.start() }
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

    /// Set by `MicInputController`; runs on the audio render thread with each microphone buffer.
    var micTapHandler: ((AVAudioPCMBuffer) -> Void)?

    private(set) var isMicTapInstalled = false
    /// Format the microphone tap was installed with (the writer uses it to open its CAF).
    private(set) var micBufferFormat: AVAudioFormat?
    private var wantsMicrophone = false
    private var voiceProcessingApplied = false

    // MARK: - Microphone input (shares this engine so playback keeps running)

    /// Starts microphone capture on the shared engine. Returns nil on success, or an error message.
    func startMicInput(voiceProcessing: Bool) -> String? {
        wantsMicrophone = true
        if !engineConfigured {
            setSessionCategory()
            configureEngineIfNeeded()
        } else if !isMicTapInstalled {
            // The session may still be .playback; upgrade it to playAndRecord before capturing.
            setSessionCategory()
        }
        applyVoiceProcessing(voiceProcessing)
        if let error = installMicTap() {
            wantsMicrophone = false
            return error
        }
        restartEngineIfNeeded()
        guard engine.isRunning else {
            removeMicTap()
            wantsMicrophone = false
            return "Mikrofon gagal dimulai."
        }
        return nil
    }

    /// Switches hardware voice processing while capturing. Voice processing changes the input
    /// format, so the tap is reinstalled on the new format.
    func updateMicVoiceProcessing(_ enabled: Bool) -> String? {
        guard wantsMicrophone else { return nil }
        applyVoiceProcessing(enabled)
        return refreshMicTap()
    }

    /// Reinstalls the microphone tap after the input format changed (source / channel count).
    func refreshMicTap() -> String? {
        guard wantsMicrophone else { return nil }
        if let error = installMicTap() {
            return error
        }
        restartEngineIfNeeded()
        return engine.isRunning ? nil : "Mikrofon gagal dimulai."
    }

    func stopMicInput() {
        wantsMicrophone = false
        removeMicTap()
        if voiceProcessingApplied {
            try? engine.inputNode.setVoiceProcessingEnabled(false)
            voiceProcessingApplied = false
        }
        guard engineConfigured else { return }
        let idle = !isPlaying && !isPaused
        if idle && engine.isRunning {
            engine.pause()
        }
        if idle {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        } else {
            setSessionCategory()
            restartEngineIfNeeded()
        }
    }

    private func applyVoiceProcessing(_ enabled: Bool) {
        let input = engine.inputNode
        guard input.isVoiceProcessingEnabled != enabled else {
            voiceProcessingApplied = enabled
            return
        }
        do {
            try input.setVoiceProcessingEnabled(enabled)
        } catch {
            // Enhancement only; capture continues with whatever the node supports.
        }
        voiceProcessingApplied = input.isVoiceProcessingEnabled
    }

    private func installMicTap() -> String? {
        let input = engine.inputNode
        if isMicTapInstalled {
            input.removeTap(onBus: 0)
            isMicTapInstalled = false
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            return "Mikrofon tidak tersedia di perangkat ini."
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.micTapHandler?(buffer)
        }
        isMicTapInstalled = true
        micBufferFormat = format
        return nil
    }

    private func removeMicTap() {
        guard isMicTapInstalled else { return }
        engine.inputNode.removeTap(onBus: 0)
        isMicTapInstalled = false
        micBufferFormat = nil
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
        if engineConfigured && engine.isRunning && !wantsMicrophone {
            engine.pause()
        }
        if engineConfigured && !wantsMicrophone {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    @discardableResult
    private func ensureEngine() -> Bool {
        setSessionCategory()
        configureEngineIfNeeded()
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

    /// playAndRecord while the microphone is in use (playback + capture on one session),
    /// plain playback otherwise.
    private func setSessionCategory() {
        let session = AVAudioSession.sharedInstance()
        let recordMode = wantsMicrophone || isMicTapInstalled
        do {
            try session.setCategory(
                recordMode ? .playAndRecord : .playback,
                mode: .default,
                options: recordMode ? [.defaultToSpeaker, .allowBluetooth] : []
            )
            try session.setActive(true)
        } catch {
            lastError = "Sesi audio gagal disiapkan."
        }
    }

    private func configureEngineIfNeeded() {
        guard !engineConfigured else { return }
        engine.attach(player)
        // No file yet (microphone enabled before a soundtrack was picked): connect with the
        // hardware format so the graph is valid, then re-connect in `load(url:)` once a file exists.
        var format = file?.processingFormat
        if format == nil {
            let hardware = engine.mainMixerNode.outputFormat(forBus: 0)
            format = hardware.sampleRate > 0
                ? hardware
                : AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)
        }
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            self?.handleTap(buffer)
        }
        engine.prepare()
        engineConfigured = true
    }

    private func restartEngineIfNeeded() {
        guard engineConfigured, !engine.isRunning else { return }
        do {
            try engine.start()
        } catch {
            lastError = "Engine audio gagal dijalankan."
        }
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
