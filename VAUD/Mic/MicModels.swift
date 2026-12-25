import AVFoundation
import Foundation

/// Microphone input options. Front / rear cannot address individual hardware capsules through
/// public iOS APIs, so they keep the built-in mono mic; wide stereo asks the built-in array for
/// both channels (stereo pair) when the device offers it.
enum MicSource: String, CaseIterable, Identifiable {
    case front
    case rear
    case stereo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .front: return "Mic depan"
        case .rear: return "Mic belakang"
        case .stereo: return "Stereo lebar"
        }
    }

    var detail: String {
        switch self {
        case .front: return "Mikrofon dekat layar — suara narasi paling jernih."
        case .rear: return "Mikrofon dekat kamera belakang — suara sekitar kamera."
        case .stereo: return "Dua kanal kiri-kanan untuk suasana sekitar."
        }
    }

    var prefersStereoInput: Bool { self == .stereo }
}

/// Noise suppression levels built from what iOS exposes to third-party apps.
enum NoiseSuppression: String, CaseIterable, Identifiable {
    case off
    case voice
    case high

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Nonaktif"
        case .voice: return "Suara"
        case .high: return "Tinggi"
        }
    }

    /// Hardware voice processing (echo cancellation + noise suppression).
    var usesVoiceProcessing: Bool { self != .off }

    /// Extra offline gate + high-pass applied to the recorded mic track before export.
    var usesExtraGate: Bool { self == .high }
}
