import XCTest
import AVFoundation
@testable import VAUD

final class VideoExporterTests: XCTestCase {
    private func makeTempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vaud-exporter-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testMuxUsesShortestStreamAndProducesPortraitMP4() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let videoURL = dir.appendingPathComponent("video.mov")
        let audioURL = dir.appendingPathComponent("audio.wav")
        let outputURL = dir.appendingPathComponent("out.mp4")

        try await TestMedia.makeVideoFile(duration: 1.5, to: videoURL)
        try TestMedia.makeSineWaveFile(duration: 2.0, to: audioURL)

        let output = try await VideoExporter.mux(videoURL: videoURL, audioURL: audioURL, to: outputURL)
        XCTAssertEqual(output.duration, 1.5, accuracy: 0.15)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))

        let asset = AVURLAsset(url: outputURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1, "MP4 should contain the recorded video")
        XCTAssertEqual(audioTracks.count, 1, "MP4 should contain the soundtrack")

        let duration = CMTimeGetSeconds(try await asset.load(.duration))
        XCTAssertEqual(duration, 1.5, accuracy: 0.2)

        let naturalSize = try await videoTracks[0].load(.naturalSize)
        let transform = try await videoTracks[0].load(.preferredTransform)
        let displayed = naturalSize.applying(transform)
        let width = abs(displayed.width)
        let height = abs(displayed.height)
        XCTAssertGreaterThan(height, width, "Output should stay portrait (9:16)")
        XCTAssertEqual(width / height, 9.0 / 16.0, accuracy: 0.02, "Aspect ratio should be 9:16")
        XCTAssertGreaterThanOrEqual(min(width, height), 540, "Output should not be downscaled")
    }

    func testMuxStopsWhenAudioIsShorterThanVideo() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let videoURL = dir.appendingPathComponent("video.mov")
        let audioURL = dir.appendingPathComponent("audio.wav")
        let outputURL = dir.appendingPathComponent("short.mp4")

        try await TestMedia.makeVideoFile(duration: 2.0, to: videoURL)
        try TestMedia.makeSineWaveFile(duration: 1.0, to: audioURL)

        let output = try await VideoExporter.mux(videoURL: videoURL, audioURL: audioURL, to: outputURL)
        XCTAssertEqual(output.duration, 1.0, accuracy: 0.15)

        let duration = CMTimeGetSeconds(try await AVURLAsset(url: outputURL).load(.duration))
        XCTAssertEqual(duration, 1.0, accuracy: 0.2)
    }

    func testMuxRejectsTooShortAudio() async throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let videoURL = dir.appendingPathComponent("video.mov")
        let audioURL = dir.appendingPathComponent("tiny.wav")
        let outputURL = dir.appendingPathComponent("fail.mp4")

        try await TestMedia.makeVideoFile(duration: 1.0, to: videoURL)
        try TestMedia.makeSineWaveFile(duration: 0.08, to: audioURL)

        do {
            _ = try await VideoExporter.mux(videoURL: videoURL, audioURL: audioURL, to: outputURL)
            XCTFail("Expected tooShort error")
        } catch let error as VideoExportError {
            if case .tooShort = error {
                // expected
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        }
    }
}
