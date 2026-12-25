import Foundation
import AVFoundation

enum LibraryError: LocalizedError {
    case copyFailed
    case unreadableAudio

    var errorDescription: String? {
        switch self {
        case .copyFailed: return "Gagal menyalin file ke penyimpanan VAUD."
        case .unreadableAudio: return "File audio tidak bisa dibaca. Coba file lain (MP3, M4A, WAV, AIFF, CAF)."
        }
    }
}

/// Copies a picked audio file into the app sandbox and reads its duration / size.
enum TrackFileReader {
    struct Info {
        let duration: TimeInterval
        let size: Int64
    }

    static func importAudio(from source: URL, to destination: URL) async throws -> Info {
        try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            do {
                try? fm.removeItem(at: destination)
                try fm.copyItem(at: source, to: destination)
            } catch {
                throw LibraryError.copyFailed
            }

            let asset = AVURLAsset(url: destination)
            do {
                let duration = try await asset.load(.duration)
                let audioTracks = try await asset.loadTracks(withMediaType: .audio)
                let seconds = CMTimeGetSeconds(duration)
                guard !audioTracks.isEmpty, seconds.isFinite, seconds > 0.05 else {
                    try? fm.removeItem(at: destination)
                    throw LibraryError.unreadableAudio
                }
                let attributes = try? fm.attributesOfItem(atPath: destination.path)
                let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
                return Info(duration: seconds, size: size)
            } catch let error as LibraryError {
                throw error
            } catch {
                try? fm.removeItem(at: destination)
                throw LibraryError.unreadableAudio
            }
        }.value
    }
}

/// Single source of truth for imported soundtracks and recorded takes (JSON index + files on disk).
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var tracks: [Track] = []
    @Published private(set) var takes: [Take] = []
    @Published var selectedTrackID: UUID? {
        didSet {
            guard oldValue != selectedTrackID else { return }
            persistSelection()
        }
    }

    private static let selectionKey = "vaud.selectedTrackID"

    let rootURL: URL
    let soundtracksURL: URL
    let takesURL: URL
    private let tracksIndexURL: URL
    private let takesIndexURL: URL
    private let defaults: UserDefaults

    init(rootURL: URL? = nil, defaults: UserDefaults = .standard) {
        let fm = FileManager.default
        let root = rootURL ?? fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        self.rootURL = root
        self.defaults = defaults
        self.soundtracksURL = root.appendingPathComponent("Soundtracks", isDirectory: true)
        self.takesURL = root.appendingPathComponent("Takes", isDirectory: true)
        self.tracksIndexURL = root.appendingPathComponent("tracks.json")
        self.takesIndexURL = root.appendingPathComponent("takes.json")

        try? fm.createDirectory(at: soundtracksURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: takesURL, withIntermediateDirectories: true)

        loadTracks()
        loadTakes()

        if let raw = defaults.string(forKey: Self.selectionKey),
           let id = UUID(uuidString: raw),
           tracks.contains(where: { $0.id == id }) {
            selectedTrackID = id
        }
    }

    // MARK: Paths

    func trackURL(for track: Track) -> URL {
        soundtracksURL.appendingPathComponent(track.fileName)
    }

    func takeURL(for take: Take) -> URL {
        takesURL.appendingPathComponent(take.fileName)
    }

    // MARK: Selection

    var selectedTrack: Track? {
        guard let id = selectedTrackID else { return nil }
        return tracks.first { $0.id == id }
    }

    var selectedTrackURL: URL? {
        guard let track = selectedTrack else { return nil }
        return trackURL(for: track)
    }

    func select(_ id: UUID?) {
        if let id, tracks.contains(where: { $0.id == id }) {
            selectedTrackID = id
        } else {
            selectedTrackID = nil
        }
    }

    // MARK: Soundtracks

    @discardableResult
    func importTrack(from source: URL, title: String? = nil, artist: String? = nil) async throws -> Track {
        let ext = source.pathExtension.isEmpty ? "m4a" : source.pathExtension.lowercased()
        let fileName = UUID().uuidString + "." + ext
        let destination = soundtracksURL.appendingPathComponent(fileName)

        let hasAccess = source.startAccessingSecurityScopedResource()
        defer { if hasAccess { source.stopAccessingSecurityScopedResource() } }

        let info = try await TrackFileReader.importAudio(from: source, to: destination)

        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle: String
        if let trimmedTitle, !trimmedTitle.isEmpty {
            finalTitle = trimmedTitle
        } else {
            finalTitle = source.deletingPathExtension().lastPathComponent
        }

        let track = Track(
            title: finalTitle,
            artist: artist,
            fileName: fileName,
            duration: info.duration,
            sizeBytes: info.size
        )
        tracks.append(track)
        saveTracks()
        selectedTrackID = track.id
        return track
    }

    func removeTrack(_ track: Track) {
        try? FileManager.default.removeItem(at: trackURL(for: track))
        tracks.removeAll { $0.id == track.id }
        if selectedTrackID == track.id {
            selectedTrackID = tracks.max(by: { $0.addedAt < $1.addedAt })?.id
        }
        saveTracks()
    }

    // MARK: Takes

    func makeTakeURL() -> URL {
        takesURL.appendingPathComponent(UUID().uuidString + ".mp4")
    }

    @discardableResult
    func registerTake(at url: URL, duration: TimeInterval, trackTitle: String?) -> Take {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let take = Take(
            fileName: url.lastPathComponent,
            duration: duration,
            trackTitle: trackTitle,
            folder: .none,
            sizeBytes: size
        )
        takes.insert(take, at: 0)
        saveTakes()
        return take
    }

    /// Stores a captured (already cropped) photo as a JPEG take.
    @discardableResult
    func registerPhoto(data: Data, trackTitle: String?) throws -> Take {
        let url = takesURL.appendingPathComponent(UUID().uuidString + ".jpg")
        try data.write(to: url, options: .atomic)
        let take = Take(
            fileName: url.lastPathComponent,
            duration: 0,
            trackTitle: trackTitle,
            folder: .none,
            sizeBytes: Int64(data.count),
            kind: .photo
        )
        takes.insert(take, at: 0)
        saveTakes()
        return take
    }

    func take(withID id: UUID) -> Take? {
        takes.first { $0.id == id }
    }

    func takes(in folder: TakeFolder) -> [Take] {
        takes.filter { $0.folder == folder }
    }

    func deleteTake(_ take: Take) {
        try? FileManager.default.removeItem(at: takeURL(for: take))
        takes.removeAll { $0.id == take.id }
        saveTakes()
    }

    func move(_ take: Take, to folder: TakeFolder) {
        guard let index = takes.firstIndex(where: { $0.id == take.id }) else { return }
        takes[index].folder = folder
        saveTakes()
    }

    // MARK: Totals

    var totalTrackBytes: Int64 { tracks.reduce(0) { $0 + $1.sizeBytes } }
    var totalTakeBytes: Int64 { takes.reduce(0) { $0 + $1.sizeBytes } }
    var totalTakeDuration: TimeInterval { takes.reduce(0) { $0 + $1.duration } }

    // MARK: Persistence

    private func persistSelection() {
        if let id = selectedTrackID {
            defaults.set(id.uuidString, forKey: Self.selectionKey)
        } else {
            defaults.removeObject(forKey: Self.selectionKey)
        }
    }

    private func loadTracks() {
        guard let data = try? Data(contentsOf: tracksIndexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([Track].self, from: data) else { return }
        tracks = decoded.filter { FileManager.default.fileExists(atPath: trackURL(for: $0).path) }
    }

    private func loadTakes() {
        guard let data = try? Data(contentsOf: takesIndexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([Take].self, from: data) else { return }
        takes = decoded.filter { FileManager.default.fileExists(atPath: takeURL(for: $0).path) }
    }

    private func saveTracks() {
        write(tracks, to: tracksIndexURL)
    }

    private func saveTakes() {
        write(takes, to: takesIndexURL)
    }

    private func write<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
