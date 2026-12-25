import Foundation
import Photos

/// Saves an exported take (video or photo) into the user's photo library (add-only permission).
enum PhotoLibrarySaver {
    enum SaveError: LocalizedError {
        case failed

        var errorDescription: String? {
            "Media tidak bisa disimpan ke Fotos."
        }
    }

    static func requestAddAccess() async -> PHAuthorizationStatus {
        await withCheckedContinuation { (continuation: CheckedContinuation<PHAuthorizationStatus, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                continuation.resume(returning: status)
            }
        }
    }

    static func currentAddStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .addOnly)
    }

    static func saveVideo(at url: URL) async throws {
        try await save(at: url, isPhoto: false)
    }

    static func savePhoto(at url: URL) async throws {
        try await save(at: url, isPhoto: true)
    }

    static func save(at url: URL, isPhoto: Bool) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset()
                    .addResource(with: isPhoto ? .photo : .video, fileURL: url, options: nil)
            }, completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? SaveError.failed)
                }
            })
        }
    }
}
