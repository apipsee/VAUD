import Foundation
import Accelerate
import AVFoundation

private let kFFTSize = 1024
private let kFFTHalf = 512
private let kFFTLog2 = vDSP_Length(10)

/// Real-time FFT spectrum analyser for the audio that is being played back.
///
/// Feed it the tap buffers of `AVAudioEngine.mainMixerNode` and it returns
/// `barCount` values between 0 and 1 (log-spaced bands from ~45 Hz to ~15 kHz).
/// Used only from the audio render thread (and from tests on the main thread).
final class SpectrumAnalyzer {
    let barCount: Int

    private let fftSetup: FFTSetup?
    private var window: [Float]
    private var samples: [Float]
    private var realp: [Float]
    private var imagp: [Float]
    private var magnitudes: [Float]
    private var bandLow: [Int]
    private var bandHigh: [Int]
    private var smoothed: [Float]
    private var lastSampleRate: Double = 0

    init(barCount: Int) {
        let count = max(1, barCount)
        self.barCount = count
        self.fftSetup = vDSP_create_fftsetup(kFFTLog2, FFTRadix(kFFTRadix2))
        self.window = [Float](repeating: 0, count: kFFTSize)
        self.samples = [Float](repeating: 0, count: kFFTSize)
        self.realp = [Float](repeating: 0, count: kFFTHalf)
        self.imagp = [Float](repeating: 0, count: kFFTHalf)
        self.magnitudes = [Float](repeating: 0, count: kFFTHalf)
        self.bandLow = [Int](repeating: 0, count: count)
        self.bandHigh = [Int](repeating: 1, count: count)
        self.smoothed = [Float](repeating: 0, count: count)

        vDSP_hann_window(&window, vDSP_Length(kFFTSize), Int32(vDSP_HANN_NORM))
        updateBands(sampleRate: 48_000)
    }

    deinit {
        if let fftSetup {
            vDSP_destroy_fftsetup(fftSetup)
        }
    }

    // MARK: - Band layout

    private func updateBands(sampleRate: Double) {
        guard sampleRate > 0 else { return }
        lastSampleRate = sampleRate
        let fMin = 45.0
        let fMax = min(15_000.0, sampleRate * 0.45)
        guard fMax > fMin else { return }
        let ratio = fMax / fMin
        for index in 0..<barCount {
            let f0 = fMin * pow(ratio, Double(index) / Double(barCount))
            let f1 = fMin * pow(ratio, Double(index + 1) / Double(barCount))
            var low = Int(f0 * Double(kFFTSize) / sampleRate)
            var high = Int(f1 * Double(kFFTSize) / sampleRate)
            low = min(max(1, low), kFFTHalf - 1)
            high = min(max(low + 1, high), kFFTHalf)
            bandLow[index] = low
            bandHigh[index] = high
        }
    }

    // MARK: - Processing

    /// Returns `barCount` levels in 0...1. Fast attack, exponential release.
    func process(_ buffer: AVAudioPCMBuffer) -> [Float] {
        guard let fftSetup else { return smoothed }
        let frames = Int(buffer.frameLength)
        guard frames > 0, let channel = buffer.floatChannelData?[0] else { return smoothed }

        let sampleRate = buffer.format.sampleRate
        if sampleRate > 0, abs(sampleRate - lastSampleRate) > 1.0 {
            updateBands(sampleRate: sampleRate)
        }

        let count = min(frames, kFFTSize)
        let offset = frames - count

        // Windowed copy of the latest samples (zero padded when the tap is smaller than 1024).
        samples.withUnsafeMutableBufferPointer { destination in
            guard let base = destination.baseAddress else { return }
            vDSP_vclr(base, 1, vDSP_Length(kFFTSize))
            memcpy(base, channel + offset, count * MemoryLayout<Float>.size)
            vDSP_vmul(base, 1, window, 1, base, 1, vDSP_Length(kFFTSize))
        }

        // Forward real FFT (in-place on split complex buffers).
        realp.withUnsafeMutableBufferPointer { realBuffer in
            imagp.withUnsafeMutableBufferPointer { imagBuffer in
                guard let realBase = realBuffer.baseAddress, let imagBase = imagBuffer.baseAddress else { return }
                var split = DSPSplitComplex(realp: realBase, imagp: imagBase)
                samples.withUnsafeBytes { raw in
                    if let complexBase = raw.bindMemory(to: DSPComplex.self).baseAddress {
                        vDSP_ctoz(complexBase, 2, &split, 1, vDSP_Length(kFFTHalf))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, kFFTLog2, FFTDirection(FFT_FORWARD))
                magnitudes.withUnsafeMutableBufferPointer { magnitudeBuffer in
                    if let magnitudeBase = magnitudeBuffer.baseAddress {
                        vDSP_zvmags(&split, 1, magnitudeBase, 1, vDSP_Length(kFFTHalf))
                    }
                }
            }
        }

        // Convert bins to dB and distribute them over log-spaced bars.
        var output = [Float](repeating: 0, count: barCount)
        let scale: Float = 2.0 / Float(kFFTSize)
        let floorDB: Float = -58
        let rangeDB: Float = 58

        for index in 0..<barCount {
            let low = bandLow[index]
            let high = min(max(low + 1, bandHigh[index]), kFFTHalf)
            var sum: Float = 0
            if low < kFFTHalf {
                for bin in low..<high {
                    sum += magnitudes[bin]
                }
            }
            let mean = sum / Float(max(1, high - low))
            let amplitude = sqrt(max(0, mean)) * scale
            let db = 20 * log10(max(amplitude, 1e-7))
            var level = (db - floorDB) / rangeDB
            level = min(1, max(0, level))
            level = powf(level, 1.45)
            let tilt = 0.85 + 0.55 * Float(index) / Float(max(1, barCount - 1))
            let target = min(1, max(0, level * tilt))

            let previous = smoothed[index]
            smoothed[index] = target > previous ? target : max(target, previous * 0.82)
            output[index] = smoothed[index]
        }
        return output
    }
}
