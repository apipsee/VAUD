import XCTest
import AVFoundation
@testable import VAUD

@MainActor
final class LibraryStoreTests: XCTestCase {
    private func makeRoot() -> (root: URL, defaults: UserDefaults) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vaud-store-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: "vaud.tests.\(UUID().uuidString)") ?? .standard
        return (root, defaults)
    }

    func testImportTrackCopiesFileAndSelectsIt() async throws {
        let (root, defaults) = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = LibraryStore(rootURL: root, defaults: defaults)
        let source = root.appendingPathComponent("Lagu Uji.wav")
        try TestMedia.makeSineWaveFile(duration: 1.25, to: source)

        let track = try await store.importTrack(from: source)

        XCTAssertEqual(store.tracks.count, 1)
        XCTAssertEqual(store.selectedTrackID, track.id)
        XCTAssertEqual(store.selectedTrack?.id, track.id)
        XCTAssertEqual(track.title, "Lagu Uji")
        XCTAssertEqual(track.duration, 1.25, accuracy: 0.08)
        XCTAssertGreaterThan(track.sizeBytes, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.trackURL(for: track).path))
        XCTAssertEqual(store.selectedTrackURL, store.trackURL(for: track))
    }

    func testImportRejectsUnreadableFile() async throws {
        let (root, defaults) = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = LibraryStore(rootURL: root, defaults: defaults)
        let bogus = root.appendingPathComponent("bukan-audio.wav")
        try Data("hello".utf8).write(to: bogus)

        do {
            _ = try await store.importTrack(from: bogus)
            XCTFail("Expected unreadableAudio")
        } catch {
            XCTAssertTrue(store.tracks.isEmpty)
        }
    }

    func testRemoveTrackDeletesFileAndUpdatesSelection() async throws {
        let (root, defaults) = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = LibraryStore(rootURL: root, defaults: defaults)
        let first = root.appendingPathComponent("pertama.wav")
        let second = root.appendingPathComponent("kedua.wav")
        try TestMedia.makeSineWaveFile(duration: 1.0, to: first)
        try TestMedia.makeSineWaveFile(duration: 1.0, to: second)

        let trackA = try await store.importTrack(from: first)
        let trackB = try await store.importTrack(from: second)
        XCTAssertEqual(store.selectedTrackID, trackB.id)

        let trackAURL = store.trackURL(for: trackA)
        store.removeTrack(trackA)
        XCTAssertEqual(store.tracks.map(\.id), [trackB.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: trackAURL.path))

        store.removeTrack(trackB)
        XCTAssertTrue(store.tracks.isEmpty)
        XCTAssertNil(store.selectedTrackID)
    }

    func testTracksPersistAcrossInstances() async throws {
        let (root, defaults) = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = LibraryStore(rootURL: root, defaults: defaults)
        let source = root.appendingPathComponent("persist.wav")
        try TestMedia.makeSineWaveFile(duration: 0.75, to: source)
        let track = try await store.importTrack(from: source)

        let reloaded = LibraryStore(rootURL: root, defaults: defaults)
        XCTAssertEqual(reloaded.tracks.map(\.id), [track.id])
        XCTAssertEqual(reloaded.selectedTrackID, track.id)
        XCTAssertEqual(reloaded.tracks.first?.duration ?? 0, track.duration, accuracy: 0.001)
    }

    func testTakesRegisterMoveAndDelete() throws {
        let (root, defaults) = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = LibraryStore(rootURL: root, defaults: defaults)
        let takeURL = store.makeTakeURL()
        try Data(repeating: 7, count: 2048).write(to: takeURL)

        let take = store.registerTake(at: takeURL, duration: 3.5, trackTitle: "Lagu")
        XCTAssertEqual(store.takes.count, 1)
        XCTAssertEqual(take.sizeBytes, 2048)
        XCTAssertEqual(take.folder, .none)
        XCTAssertEqual(take.trackTitle, "Lagu")

        store.move(take, to: .good)
        XCTAssertEqual(store.takes(in: .good).map(\.id), [take.id])
        XCTAssertEqual(store.takes(in: .none).count, 0)
        XCTAssertEqual(store.totalTakeDuration, 3.5, accuracy: 0.001)

        // Folders persist in the JSON index.
        let reloaded = LibraryStore(rootURL: root, defaults: defaults)
        XCTAssertEqual(reloaded.takes.first?.folder, .good)

        store.move(take, to: .junk)
        XCTAssertEqual(store.takes(in: .junk).count, 1)

        store.deleteTake(take)
        XCTAssertTrue(store.takes.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: takeURL.path))
    }

    func testChooseTakesOnlyKeepsExistingFiles() throws {
        let (root, defaults) = makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = LibraryStore(rootURL: root, defaults: defaults)
        let takeURL = store.makeTakeURL()
        try Data(repeating: 1, count: 16).write(to: takeURL)
        _ = store.registerTake(at: takeURL, duration: 1, trackTitle: nil)

        // Simulate the file disappearing from disk.
        try FileManager.default.removeItem(at: takeURL)

        let reloaded = LibraryStore(rootURL: root, defaults: defaults)
        XCTAssertTrue(reloaded.takes.isEmpty)
    }
}
