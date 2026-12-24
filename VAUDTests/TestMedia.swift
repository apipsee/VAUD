import Foundation
import AVFoundation
import CoreVideo

enum TestMediaError: Error {
    case poolUnavailable
    case bufferUnavailable
    case writerFailed
}

/// Helpers that synthesise audio and video files for the unit tests.
enum TestMedia {
    static func makeSineWaveFile(duration: TimeInterval, frequency: Double = 440, sampleRate: Double = 44100, to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw TestMediaError.bufferUnavailable
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frameCount = AVAudioFrameCount(duration * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw TestMediaError.bufferUnavailable
        }
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { throw TestMediaError.bufferUnavailable }
        for index in 0..<Int(frameCount) {
            let t = Double(index) / sampleRate
            channel[index] = Float(sin(2 * .pi * frequency * t) * 0.6)
        }
        try file.write(from: buffer)
    }

    static func makeVideoFile(duration: TimeInterval, size: CGSize = CGSize(width: 540, height: 960), to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height)
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height)
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attributes)
        guard writer.canAdd(input) else { throw TestMediaError.writerFailed }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? TestMediaError.writerFailed }
        writer.startSession(atSourceTime: .zero)

        let fps: Int32 = 30
        let frames = Int(duration * Double(fps))
        for frame in 0..<frames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            guard let pool = adaptor.pixelBufferPool else { throw TestMediaError.poolUnavailable }
            var pixelBuffer: CVPixelBuffer?
            let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
            guard status == kCVReturnSuccess, let buffer = pixelBuffer else { throw TestMediaError.bufferUnavailable }
            fill(buffer, red: 120, green: 60, blue: 200)
            let time = CMTime(value: CMTimeValue(frame), timescale: fps)
            adaptor.append(buffer, withPresentationTime: time)
        }
        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        if writer.status != .completed {
            throw writer.error ?? TestMediaError.writerFailed
        }
    }

    private static func fill(_ buffer: CVPixelBuffer, red: UInt8, green: UInt8, blue: UInt8) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)

        var row = [UInt8](repeating: 0, count: bytesPerRow)
        for column in 0..<width {
            row[column * 4 + 0] = blue
            row[column * 4 + 1] = green
            row[column * 4 + 2] = red
            row[column * 4 + 3] = 255
        }

        let basePointer = base.assumingMemoryBound(to: UInt8.self)
        row.withUnsafeBytes { raw in
            guard let source = raw.baseAddress else { return }
            for line in 0..<height {
                memcpy(basePointer + line * bytesPerRow, source, bytesPerRow)
            }
        }
    }
}
