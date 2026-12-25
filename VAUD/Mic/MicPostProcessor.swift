import AVFoundation
import Foundation

/// Offline microphone cleanup for the "Tinggi" noise-suppression level: a soft noise gate plus a
/// 90 Hz high-pass stage, applied to the recorded CAF before it is muxed into the take.
enum MicPostProcessor {
    /// Stateful gate / high-pass stage. Process blocks in order; the state carries the envelope
    /// and filter history between blocks so chunked processing equals whole-file processing.
    struct GateState {
        var envelope: Float = 0
        var gain: Float = 0
        var highPassIn: Float = 0
        var highPassOut: Float = 0

        /// Linear RMS thresholds (of the raw input block): open above `openThreshold`,
        /// close below `closeThreshold`, hold in between.
        static let openThreshold: Float = 0.02
        static let closeThreshold: Float = 0.008
        /// Block size for gain decisions (256 frames ≈ 5 ms at 48 kHz).
        static let blockSize = 256

        mutating func process(_ samples: inout [Float], sampleRate: Double) {
            guard sampleRate > 0, !samples.isEmpty else { return }
            let coefficient = Float(exp(-2.0 * Double.pi * 90.0 / sampleRate))
            var index = 0
            while index < samples.count {
                let end = min(index + Self.blockSize, samples.count)
                var sum: Float = 0
                for i in index..<end { sum += samples[i] * samples[i] }
                let rms = sqrt(sum / Float(end - index))
                envelope = max(rms, envelope * 0.9)

                let target: Float
                if rms > Self.openThreshold {
                    target = 1
                } else if rms < Self.closeThreshold {
                    target = 0
                } else {
                    target = gain
                }
                // Fast attack when opening, slow release when closing.
                let smoothing: Float = target > gain ? 0.5 : 0.05
                gain += (target - gain) * smoothing

                for i in index..<end {
                    let x = samples[i]
                    let filtered = x - highPassIn + coefficient * highPassOut
                    highPassIn = x
                    highPassOut = filtered
                    samples[i] = filtered * gain
                }
                index = end
            }
        }
    }

    /// Returns a gate-cleaned copy of the mic recording for `.high`; otherwise the original URL.
    static func processed(url: URL, mode: NoiseSuppression) throws -> URL {
        guard mode.usesExtraGate else { return url }
        let input = try AVAudioFile(forReading: url)
        let format = input.processingFormat
        guard format.sampleRate > 0, format.channelCount > 0 else { return url }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vaud-mic-gated-\(UUID().uuidString).caf")
        let output = try AVAudioFile(forWriting: outputURL,
                                     settings: input.fileFormat.settings,
                                     commonFormat: format.commonFormat,
                                     interleaved: format.isInterleaved)
        let capacity: AVAudioFrameCount = 4096
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return url }
        var state = GateState()
        var scratch = [Float](repeating: 0, count: Int(capacity))

        while true {
            try input.read(into: buffer, frameCount: capacity)
            let frames = Int(buffer.frameLength)
            if frames == 0 { break }
            guard let channels = buffer.floatChannelData else { break }
            let channelCount = Int(format.channelCount)
            for channel in 0..<channelCount {
                for i in 0..<frames { scratch[i] = channels[channel][i] }
                state.process(&scratch, sampleRate: format.sampleRate)
                for i in 0..<frames { channels[channel][i] = scratch[i] }
            }
            try output.write(from: buffer)
        }
        return outputURL
    }
}
