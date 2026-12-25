import Foundation
import AVFoundation

/// Manual microphone control: on/off switch (independent from recording), live input level,
/// input source preference and noise suppression. Owns the mic CAF written during a take.
final class MicInputController: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var isActive = false
    @Published private(set) var isCapturing = false
    /// Smoothed input level, 0...1 (-60 dB ... 0 dBFS).
    @Published private(set) var level: Float = 0
    @Published private(set) var lastError: String?

    @Published var source: MicSource = .front {
        didSet { if oldValue != source { applySource() } }
    }

    @Published var noiseSuppression: NoiseSuppression = .voice {
        didSet { if oldValue != noiseSuppression { applyNoiseSuppression() } }
    }

    private let audio: AudioEngine
    private let lock = NSLock()
    private var writer: AVAudioFile?
    private var captureURL: URL?
    private var smoothedLevel: Float = 0
    private var buffersSincePublish = 0

    init(audio: AudioEngine) {
        self.audio = audio
        audio.micTapHandler = { [weak self] buffer in
            self?.consume(buffer)
        }
    }

    // MARK: - Manual switch

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        if enabled {
            if let error = audio.startMicInput(voiceProcessing: noiseSuppression.usesVoiceProcessing) {
                isEnabled = false
                isActive = false
                lastError = error
                return
            }
            isActive = true
            lastError = nil
            applySource()
        } else {
            isActive = false
            isCapturing = false
            level = 0
            smoothedLevel = 0
            lock.lock()
            writer = nil
            captureURL = nil
            lock.unlock()
            audio.stopMicInput()
        }
    }

    func toggle() {
        setEnabled(!isEnabled)
    }

    // MARK: - Source & suppression

    private func applySource() {
        guard isActive else { return }
        let session = AVAudioSession.sharedInstance()
        let wanted = source.prefersStereoInput ? max(1, min(2, session.maximumInputNumberOfChannels)) : 1
        try? session.setPreferredInputNumberOfChannels(wanted)
        if source.prefersStereoInput, #available(iOS 16.0, *) {
            if session.isPreferredInputOrientationSupported(.portrait) {
                try? session.setPreferredInputOrientation(.portrait)
            }
        }
        // Channel count changes the input format, so the tap must be rebuilt on the new one.
        if let error = audio.refreshMicTap() {
            lastError = error
        }
    }

    private func applyNoiseSuppression() {
        guard isActive else { return }
        if let error = audio.updateMicVoiceProcessing(noiseSuppression.usesVoiceProcessing) {
            lastError = error
        }
    }

    // MARK: - Take capture

    /// Starts writing the live microphone signal for the take that is about to record.
    /// Returns the CAF URL that `finishCapture` hands back, or nil when the mic is off.
    @discardableResult
    func beginCapture() -> URL? {
        guard isEnabled, isActive, let format = audio.micBufferFormat else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("vaud-mic-\(UUID().uuidString).caf")
        do {
            let file = try AVAudioFile(forWriting: url,
                                       settings: format.settings,
                                       commonFormat: format.commonFormat,
                                       interleaved: format.isInterleaved)
            lock.lock()
            writer = file
            captureURL = url
            lock.unlock()
            isCapturing = true
            lastError = nil
            return url
        } catch {
            lastError = "Mic tidak bisa merekam."
            return nil
        }
    }

    /// Closes the CAF and returns it, or nil when nothing usable was captured.
    func finishCapture() -> URL? {
        lock.lock()
        let url = captureURL
        writer = nil
        captureURL = nil
        lock.unlock()
        isCapturing = false
        guard let url else { return nil }
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard size > 4096 else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return url
    }

    /// Aborts a capture in progress and deletes the partial file.
    func cancelCapture() {
        lock.lock()
        let url = captureURL
        writer = nil
        captureURL = nil
        lock.unlock()
        isCapturing = false
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: - Audio thread

    /// Runs on the audio render thread: appends the buffer to the CAF, measures RMS, throttles
    /// the published level to roughly 15 updates per second.
    private func consume(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        if let writer {
            do {
                try writer.write(from: buffer)
            } catch {
                self.writer = nil
            }
        }
        lock.unlock()

        let rms = Self.rms(of: buffer)
        let db = 20 * log10(max(rms, 0.00001))
        let normalized = Float(min(1, max(0, (db + 60) / 60)))
        smoothedLevel = smoothedLevel * 0.7 + normalized * 0.3
        buffersSincePublish += 1
        guard buffersSincePublish >= 3 else { return }
        buffersSincePublish = 0
        let value = smoothedLevel
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isActive else { return }
            self.level = value
        }
    }

    private static func rms(of buffer: AVAudioPCMBuffer) -> Float {
        guard let channels = buffer.floatChannelData else { return 0 }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return 0 }
        let channelCount = max(1, Int(buffer.format.channelCount))
        var sum: Float = 0
        for channel in 0..<channelCount {
            let data = channels[channel]
            for frame in 0..<frames {
                let sample = data[frame]
                sum += sample * sample
            }
        }
        return sqrt(max(0, sum / Float(frames * channelCount)))
    }
}
