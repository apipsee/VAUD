import Foundation
import AVFoundation

enum VideoExportError: LocalizedError {
    case missingVideoTrack
    case missingAudioTrack
    case tooShort
    case exportFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .missingVideoTrack: return "Video hasil rekaman tidak ditemukan."
        case .missingAudioTrack: return "File soundtrack tidak punya jalur audio."
        case .tooShort: return "Rekaman terlalu pendek untuk diekspor."
        case .exportFailed(let reason): return "Gagal mengekspor video (\(reason))."
        case .cancelled: return "Ekspor dibatalkan."
        }
    }
}

/// Merges the silent recording with the chosen soundtrack and writes a 9:16 H.264 MP4 (≥ 720p).
enum VideoExporter {
    struct Output {
        let url: URL
        let duration: TimeInterval
    }

    /// - Parameter micURL: Optional microphone recording (CAF) captured while recording; mixed in
    ///   as a second audio track at `micVolume` while the soundtrack stays at full level.
    static func mux(videoURL: URL,
                    audioURL: URL,
                    micURL: URL? = nil,
                    micVolume: Float = 0.8,
                    to outputURL: URL) async throws -> Output {
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)

        async let videoTracksTask = videoAsset.loadTracks(withMediaType: .video)
        async let audioTracksTask = audioAsset.loadTracks(withMediaType: .audio)
        async let videoDurationTask = videoAsset.load(.duration)
        async let audioDurationTask = audioAsset.load(.duration)

        let videoTracks = try await videoTracksTask
        let audioTracks = try await audioTracksTask
        let videoDuration = try await videoDurationTask
        let audioDuration = try await audioDurationTask

        guard let sourceVideo = videoTracks.first else { throw VideoExportError.missingVideoTrack }
        guard let sourceAudio = audioTracks.first else { throw VideoExportError.missingAudioTrack }

        let total = CMTimeMinimum(videoDuration, audioDuration)
        let totalSeconds = CMTimeGetSeconds(total)
        guard totalSeconds.isFinite, totalSeconds > 0.2 else { throw VideoExportError.tooShort }

        let composition = AVMutableComposition()
        guard let compositionVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let compositionAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw VideoExportError.exportFailed("komposisi tidak bisa dibuat")
        }

        let range = CMTimeRange(start: .zero, duration: total)
        try compositionVideo.insertTimeRange(range, of: sourceVideo, at: .zero)
        try compositionAudio.insertTimeRange(range, of: sourceAudio, at: .zero)

        // Keep the portrait rotation that the capture connection produced.
        let transform = try await sourceVideo.load(.preferredTransform)
        compositionVideo.preferredTransform = transform

        // Audio mix: soundtrack at full level, optional live microphone track underneath.
        var mixInputs: [AVMutableAudioMixInputParameters] = []
        let soundtrackParams = AVMutableAudioMixInputParameters(track: compositionAudio)
        soundtrackParams.setVolume(1.0, at: .zero)
        mixInputs.append(soundtrackParams)

        if let micURL, let micParams = await addMicrophone(micURL: micURL, to: composition, total: total, volume: micVolume) {
            mixInputs.append(micParams)
        }
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = mixInputs

        try? FileManager.default.removeItem(at: outputURL)

        let presets = [AVAssetExportPreset1920x1080, AVAssetExportPreset1280x720, AVAssetExportPresetHighestQuality]
        guard let export = presets.compactMap({ AVAssetExportSession(asset: composition, presetName: $0) }).first else {
            throw VideoExportError.exportFailed("preset ekspor tidak tersedia")
        }
        export.timeRange = range
        export.shouldOptimizeForNetworkUse = true
        export.audioMix = audioMix

        if #available(iOS 18.0, *) {
            try await export.export(to: outputURL, as: .mp4)
        } else {
            export.outputURL = outputURL
            export.outputFileType = .mp4
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                export.exportAsynchronously { continuation.resume() }
            }
            switch export.status {
            case .completed:
                break
            case .cancelled:
                throw VideoExportError.cancelled
            default:
                throw VideoExportError.exportFailed(export.error?.localizedDescription ?? "status \(export.status.rawValue)")
            }
        }

        return Output(url: outputURL, duration: totalSeconds)
    }

    /// Adds the live microphone recording as an extra audio track. Returns nil when the file has
    /// no usable audio (e.g. the mic was enabled too late) so the export still succeeds silently.
    private static func addMicrophone(micURL: URL,
                                      to composition: AVMutableComposition,
                                      total: CMTime,
                                      volume: Float) async -> AVMutableAudioMixInputParameters? {
        let micAsset = AVURLAsset(url: micURL)
        guard let micTracks = try? await micAsset.loadTracks(withMediaType: .audio),
              let micTrack = micTracks.first,
              let micDuration = try? await micAsset.load(.duration) else { return nil }

        let micRange = CMTimeRange(start: .zero, duration: CMTimeMinimum(total, micDuration))
        guard CMTimeGetSeconds(micRange.duration) > 0.05 else { return nil }
        guard let compositionMic = composition.addMutableTrack(withMediaType: .audio,
                                                              preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        do {
            try compositionMic.insertTimeRange(micRange, of: micTrack, at: .zero)
        } catch {
            return nil
        }
        let params = AVMutableAudioMixInputParameters(track: compositionMic)
        params.setVolume(volume, at: .zero)
        return params
    }
}
