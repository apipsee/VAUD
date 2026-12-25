import Foundation

// MARK: - Soundtrack

struct Track: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var artist: String?
    var fileName: String
    var duration: TimeInterval
    var addedAt = Date()
    var sizeBytes: Int64 = 0
}

extension Track {
    var subtitle: String {
        var parts: [String] = []
        if let artist, !artist.isEmpty { parts.append(artist) }
        parts.append(formatTime(duration))
        parts.append(formatFileSize(sizeBytes))
        return parts.joined(separator: " · ")
    }
}

// MARK: - Recording

enum TakeFolder: String, Codable, CaseIterable {
    case none
    case good
    case junk

    var label: String {
        switch self {
        case .none: return "Belum dirapikan"
        case .good: return "Good"
        case .junk: return "Junk"
        }
    }
}

/// Video (MP4 with the chosen soundtrack) or a still photo (JPEG crop).
enum TakeKind: String, Codable {
    case video
    case photo
}

struct Take: Codable, Identifiable, Equatable {
    var id = UUID()
    var fileName: String
    var duration: TimeInterval
    var createdAt = Date()
    var trackTitle: String?
    var folder: TakeFolder = .none
    var sizeBytes: Int64 = 0
    /// Optional so takes recorded before photo support (no key in takes.json) decode as video.
    var kind: TakeKind? = .video
}

extension Take {
    private static let titleFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "id_ID")
        formatter.dateFormat = "d MMM, HH.mm"
        return formatter
    }()

    var isPhoto: Bool { kind == .photo }

    var displayTitle: String {
        let stamp = Self.titleFormatter.string(from: createdAt)
        return isPhoto ? "Foto \(stamp)" : "Rekaman \(stamp)"
    }

    var detailLine: String {
        var parts = [formatTime(duration), formatFileSize(sizeBytes)]
        if isPhoto {
            parts = ["Foto", formatFileSize(sizeBytes)]
            if let trackTitle, !trackTitle.isEmpty { parts.append(trackTitle) }
        } else if let trackTitle, !trackTitle.isEmpty {
            parts.append(trackTitle)
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Flow helpers

/// Lightweight identifier used to drive `.sheet(item:)` for the take detail screen.
struct TakeRef: Identifiable, Equatable {
    let id: UUID
}

struct TakeResult: Identifiable, Equatable {
    let id = UUID()
    let take: Take
    let url: URL
}

struct RecorderAlert: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var message: String
    var showSettings: Bool = false
}
