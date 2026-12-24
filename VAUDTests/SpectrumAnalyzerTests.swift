import XCTest
import AVFoundation
@testable import VAUD

final class SpectrumAnalyzerTests: XCTestCase {
    private let barCount = 32
    private let sampleRate = 48_000.0

    func testDetectsToneAndPeaksInTheRightBand() throws {
        let analyzer = SpectrumAnalyzer(barCount: barCount)
        let buffer = try makeBuffer(frequency: 1000, amplitude: 0.8)

        var bars: [Float] = []
        for _ in 0..<8 {
            bars = analyzer.process(buffer)
        }

        XCTAssertEqual(bars.count, barCount)
        let peak = bars.max() ?? 0
        XCTAssertGreaterThan(peak, 0.35, "A loud 1 kHz tone should light up the bars")

        let peakIndex = bars.firstIndex(of: peak) ?? -1
        let expected = expectedBand(for: 1000)
        XCTAssertLessThanOrEqual(abs(peakIndex - expected), 2, "Peak should be in the ~1 kHz band (expected \(expected), got \(peakIndex))")
    }

    func testLowToneLightsLowBands() throws {
        let analyzer = SpectrumAnalyzer(barCount: barCount)
        let buffer = try makeBuffer(frequency: 80, amplitude: 0.8)

        var bars: [Float] = []
        for _ in 0..<8 {
            bars = analyzer.process(buffer)
        }

        let peakIndex = bars.firstIndex(of: bars.max() ?? 0) ?? -1
        // A 1024-point Hann FFT at 48 kHz spreads an 80 Hz tone over the lowest ~7 log bands.
        XCTAssertLessThanOrEqual(peakIndex, 8, "80 Hz should land in the lowest bands")
        XCTAssertGreaterThan(bars.max() ?? 0, 0.3)
    }

    func testSilenceDecaysToZero() throws {
        let analyzer = SpectrumAnalyzer(barCount: barCount)
        let tone = try makeBuffer(frequency: 1000, amplitude: 0.8)
        var bars: [Float] = []
        for _ in 0..<8 {
            bars = analyzer.process(tone)
        }
        XCTAssertGreaterThan(bars.max() ?? 0, 0.3)

        let silence = try makeBuffer(frequency: 1000, amplitude: 0)
        for _ in 0..<40 {
            bars = analyzer.process(silence)
        }
        XCTAssertLessThan(bars.max() ?? 1, 0.06, "Bars should fall back to zero after silence")
    }

    func testEmptyBufferIsSafe() throws {
        let analyzer = SpectrumAnalyzer(barCount: barCount)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024) else {
            return XCTFail("Could not create PCM buffer")
        }
        buffer.frameLength = 0
        let bars = analyzer.process(buffer)
        XCTAssertEqual(bars.count, barCount)
        XCTAssertEqual(bars.max() ?? 1, 0)
    }

    // MARK: - Helpers

    private func makeBuffer(frequency: Double, amplitude: Double) throws -> AVAudioPCMBuffer {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024) else {
            throw TestMediaError.bufferUnavailable
        }
        buffer.frameLength = 1024
        guard let channel = buffer.floatChannelData?[0] else { throw TestMediaError.bufferUnavailable }
        for index in 0..<1024 {
            let t = Double(index) / sampleRate
            channel[index] = Float(sin(2 * .pi * frequency * t) * amplitude)
        }
        return buffer
    }

    private func expectedBand(for frequency: Double) -> Int {
        let fMin = 45.0
        let fMax = min(15_000.0, sampleRate * 0.45)
        let ratio = fMax / fMin
        for index in 0..<barCount {
            let f0 = fMin * pow(ratio, Double(index) / Double(barCount))
            let f1 = fMin * pow(ratio, Double(index + 1) / Double(barCount))
            if frequency >= f0, frequency < f1 {
                return index
            }
        }
        return barCount - 1
    }
}
