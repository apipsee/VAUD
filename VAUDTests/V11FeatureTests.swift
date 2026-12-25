import XCTest
import AVFoundation
import UIKit
@testable import VAUD

// MARK: - Camera modes (v1.1 rear 3-lens logic)

final class CameraModeTests: XCTestCase {
    func testCycleOrderIsSelfieUltraWideWideTeleSelfie() {
        var order: [CameraMode] = [.front]
        var current = CameraMode.front
        for _ in 0..<3 {
            current = current.next
            order.append(current)
        }
        XCTAssertEqual(order, [.front, .ultraWide, .wide, .tele])
        XCTAssertEqual(CameraMode.tele.next, .front)
        XCTAssertEqual(CameraMode.allCases, [.front, .ultraWide, .wide, .tele])
    }

    func testLensTitlesLabelsAndOpticalZoom() {
        XCTAssertEqual(CameraMode.allCases.map(\.title), ["Selfie", "Ultra-Wide", "Wide", "Tele"])
        XCTAssertEqual(CameraMode.allCases.map(\.shortLabel), ["Selfie", "0.5×", "1×", "2×"])
        XCTAssertEqual(CameraMode.ultraWide.opticalZoom, 0.5)
        XCTAssertEqual(CameraMode.wide.opticalZoom, 1.0)
        XCTAssertEqual(CameraMode.tele.opticalZoom, 2.0)
        XCTAssertEqual(CameraMode.front.opticalZoom, 1.0)
    }

    func testVisualizerScaleFollowsFieldOfView() {
        XCTAssertEqual(CameraMode.front.visualizerScale, 1.0)
        XCTAssertEqual(CameraMode.wide.visualizerScale, 1.0)
        XCTAssertLessThan(CameraMode.ultraWide.visualizerScale, 1.0, "Ultra-wide spreads the spectrum")
        XCTAssertGreaterThan(CameraMode.tele.visualizerScale, 1.0, "Tele tightens the spectrum")
    }

    func testPositionsAndMirroring() {
        XCTAssertEqual(CameraMode.front.position, .front)
        XCTAssertEqual(CameraMode.ultraWide.position, .back)
        XCTAssertEqual(CameraMode.wide.position, .back)
        XCTAssertEqual(CameraMode.tele.position, .back)
        XCTAssertTrue(CameraMode.front.isMirrored)
        XCTAssertFalse(CameraMode.wide.isMirrored)
    }
}

// MARK: - Photo options

final class CaptureOptionsTests: XCTestCase {
    func testFlashCyclesAutoOnOff() {
        XCTAssertEqual(FlashSetting.auto.next, .on)
        XCTAssertEqual(FlashSetting.on.next, .off)
        XCTAssertEqual(FlashSetting.off.next, .auto)
        XCTAssertEqual(FlashSetting.allCases.map(\.label), ["AUTO", "ON", "OFF"])
        XCTAssertEqual(FlashSetting.auto.avFlashMode, .auto)
        XCTAssertEqual(FlashSetting.on.avFlashMode, .on)
        XCTAssertEqual(FlashSetting.off.avFlashMode, .off)
        XCTAssertTrue(FlashSetting.allCases.allSatisfy { !$0.icon.isEmpty })
    }

    func testTimerOptions() {
        XCTAssertEqual(TimerSetting.allCases.map(\.seconds), [0, 3, 10])
        XCTAssertEqual(TimerSetting.allCases.map(\.label), ["OFF", "3s", "10s"])
        XCTAssertEqual(TimerSetting.off.next, .three)
        XCTAssertEqual(TimerSetting.three.next, .ten)
        XCTAssertEqual(TimerSetting.ten.next, .off)
    }

    func testAspectRatios() {
        XCTAssertEqual(PhotoAspect.allCases.map(\.label), ["4:3", "16:9", "1:1", "9:16"])
        XCTAssertEqual(PhotoAspect.ratio4x3.ratio, 0.75, accuracy: 0.0001)
        XCTAssertEqual(PhotoAspect.ratio16x9.ratio, 16.0 / 9.0, accuracy: 0.0001)
        XCTAssertEqual(PhotoAspect.ratio1x1.ratio, 1.0, accuracy: 0.0001)
        XCTAssertEqual(PhotoAspect.ratio9x16.ratio, 9.0 / 16.0, accuracy: 0.0001)
        XCTAssertEqual(PhotoAspect.ratio9x16.next, .ratio4x3)
    }

    func testCaptureModes() {
        XCTAssertEqual(CaptureMode.allCases, [.photo, .video])
    }
}

// MARK: - Photo cropping

final class ImageProcessingTests: XCTestCase {
    private func makeImage(width: Int, height: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        }
    }

    func testSquareCrop() throws {
        let image = makeImage(width: 400, height: 300)
        let cropped = image.cropped(toAspect: PhotoAspect.ratio1x1.ratio)
        let cg = try XCTUnwrap(cropped.cgImage)
        XCTAssertEqual(cg.width, 300)
        XCTAssertEqual(cg.height, 300)
    }

    func testPortrait9x16Crop() throws {
        let image = makeImage(width: 400, height: 300)
        let cropped = image.cropped(toAspect: PhotoAspect.ratio9x16.ratio)
        let cg = try XCTUnwrap(cropped.cgImage)
        XCTAssertEqual(cg.height, 300)
        let ratio = CGFloat(cg.width) / CGFloat(cg.height)
        XCTAssertEqual(ratio, 9.0 / 16.0, accuracy: 0.01)
    }

    func testLandscape16x9Crop() throws {
        let image = makeImage(width: 400, height: 300)
        let cropped = image.cropped(toAspect: PhotoAspect.ratio16x9.ratio)
        let cg = try XCTUnwrap(cropped.cgImage)
        XCTAssertEqual(cg.width, 400)
        let ratio = CGFloat(cg.width) / CGFloat(cg.height)
        XCTAssertEqual(ratio, 16.0 / 9.0, accuracy: 0.01)
    }
}

// MARK: - Microphone post processing / gate math

final class MicPostProcessorTests: XCTestCase {
    private func tone(peak: Float, frequency: Float = 440, frames: Int = 1024, sampleRate: Float = 44100) -> [Float] {
        (0..<frames).map { index in
            peak * sin(Float(index) * 2 * .pi * frequency / sampleRate)
        }
    }

    private func rms(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(Float(0)) { $0 + $1 * $1 }
        return sqrt(sum / Float(samples.count))
    }

    func testHighPassRemovesDCOffset() {
        var state = MicPostProcessor.GateState()
        var block = [Float](repeating: 0.1, count: 2048)
        state.process(&block, sampleRate: 44100)
        let tail = Array(block.suffix(512))
        let mean = tail.reduce(0, +) / Float(tail.count)
        XCTAssertLessThan(abs(mean), 0.01, "A constant 0.1 offset should be filtered out by the 90 Hz high-pass")
    }

    func testGateOpensOnLoudToneAndClosesOnSilence() {
        var state = MicPostProcessor.GateState()
        // Fresh blocks: the state carries gain across calls.
        var last = tone(peak: 0.4)
        for _ in 0..<8 {
            var block = tone(peak: 0.4)
            state.process(&block, sampleRate: 44100)
            last = block
        }
        XCTAssertGreaterThan(rms(last), 0.15, "Loud tone keeps the gate open (rms > openThreshold 0.02)")

        // Long silence: release is slow (0.05 per block), so 200 blocks close the gate.
        for _ in 0..<200 {
            var silent = [Float](repeating: 0, count: 1024)
            state.process(&silent, sampleRate: 44100)
        }

        // A quiet room-noise tone sits between closeThreshold and openThreshold, so the gate
        // holds the closed gain instead of reopening.
        var quiet = tone(peak: 0.015)
        let raw = rms(quiet)
        state.process(&quiet, sampleRate: 44100)
        XCTAssertLessThan(rms(quiet), raw * 0.5, "Closed gate should cut quiet noise by more than half")
    }

    func testProcessedReturnsOriginalUnlessHigh() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vaud-mic-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("mic.wav")
        try TestMedia.makeSineWaveFile(duration: 0.4, to: source)

        XCTAssertEqual(try MicPostProcessor.processed(url: source, mode: .off), source)
        XCTAssertEqual(try MicPostProcessor.processed(url: source, mode: .voice), source)

        let gated = try MicPostProcessor.processed(url: source, mode: .high)
        XCTAssertNotEqual(gated, source)
        XCTAssertTrue(FileManager.default.fileExists(atPath: gated.path))
        let written = try AVAudioFile(forReading: gated)
        XCTAssertGreaterThan(written.length, 0)
    }
}

// MARK: - Photo takes in the library

@MainActor
final class PhotoTakeTests: XCTestCase {
    private func makeRoot() -> (root: URL, defaults: UserDefaults) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vaud-photo-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: "vaud.photo.tests.\(UUID().uuidString)") ?? .standard
        return (root, defaults)
    }

    private func jpeg(width: Int, height: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let image = renderer.image { context in
            UIColor.systemPurple.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
    }

    func testRegisterPhotoStoresJPEGTakeAtFrontAndPersists() throws {
        let (root, defaults) = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = LibraryStore(rootURL: root, defaults: defaults)
        let data = try jpeg(width: 300, height: 400)
        let take = try store.registerPhoto(data: data, trackTitle: "Lagu Uji")

        XCTAssertTrue(take.isPhoto)
        XCTAssertEqual(take.kind, .photo)
        XCTAssertEqual(take.duration, 0)
        XCTAssertEqual(take.trackTitle, "Lagu Uji")
        XCTAssertEqual(take.sizeBytes, Int64(data.count))
        XCTAssertEqual(store.takes.first?.id, take.id, "Newest take goes to the front of the gallery")
        XCTAssertTrue(take.fileName.hasSuffix(".jpg"))
        let url = store.takeURL(for: take)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(take.displayTitle.hasPrefix("Foto "))
        XCTAssertTrue(take.detailLine.hasPrefix("Foto · "))

        let reloaded = LibraryStore(rootURL: root, defaults: defaults)
        XCTAssertEqual(reloaded.takes.first?.id, take.id)
        XCTAssertEqual(reloaded.takes.first?.kind, .photo)
        XCTAssertEqual(reloaded.takes.first?.trackTitle, "Lagu Uji")
    }

    func testPhotoThumbnailIsDownsampledAndCached() async throws {
        let (root, defaults) = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LibraryStore(rootURL: root, defaults: defaults)
        let take = try store.registerPhoto(data: try jpeg(width: 900, height: 1200), trackTitle: nil)
        let url = store.takeURL(for: take)

        let image = await ThumbnailLoader.load(url: url)
        let unwrapped = try XCTUnwrap(image)
        XCTAssertLessThanOrEqual(max(unwrapped.size.width, unwrapped.size.height), 720)
        XCTAssertNotNil(ThumbnailLoader.cached(url))
    }

    func testLegacyTakeWithoutKindDecodesAsVideo() throws {
        let json = """
        {"id":"\(UUID().uuidString)","fileName":"clip.mp4","duration":1.5,"createdAt":700000000,
         "trackTitle":"Lagu","folder":"none","sizeBytes":100}
        """
        let take = try JSONDecoder().decode(Take.self, from: Data(json.utf8))
        XCTAssertNil(take.kind)
        XCTAssertFalse(take.isPhoto)
        XCTAssertTrue(take.displayTitle.hasPrefix("Rekaman "))
    }
}
