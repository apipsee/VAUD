import AVFoundation
import CoreGraphics

/// The four lenses VAUD can use. Tapping the lens chip cycles in this order:
/// Selfie → Ultra-Wide → Wide → Tele → Selfie (iPhone 11 Pro triple camera).
enum CameraMode: String, CaseIterable {
    case front
    case ultraWide
    case wide
    case tele

    var title: String {
        switch self {
        case .front: return "Selfie"
        case .ultraWide: return "Ultra-Wide"
        case .wide: return "Wide"
        case .tele: return "Tele"
        }
    }

    /// Compact label for the lens chip (optical zoom equivalent).
    var shortLabel: String {
        switch self {
        case .front: return "Selfie"
        case .ultraWide: return "0.5×"
        case .wide: return "1×"
        case .tele: return "2×"
        }
    }

    /// Optical zoom of the lens relative to the wide camera.
    var opticalZoom: CGFloat {
        switch self {
        case .front, .wide: return 1.0
        case .ultraWide: return 0.5
        case .tele: return 2.0
        }
    }

    var position: AVCaptureDevice.Position {
        switch self {
        case .front: return .front
        default: return .back
        }
    }

    var deviceType: AVCaptureDevice.DeviceType {
        switch self {
        case .front, .wide: return .builtInWideAngleCamera
        case .ultraWide: return .builtInUltraWideCamera
        case .tele: return .builtInTelephotoCamera
        }
    }

    /// Selfie → Ultra-Wide → Wide → Tele → Selfie.
    var next: CameraMode {
        switch self {
        case .front: return .ultraWide
        case .ultraWide: return .wide
        case .wide: return .tele
        case .tele: return .front
        }
    }

    var device: AVCaptureDevice? {
        AVCaptureDevice.default(deviceType, for: .video, position: position)
    }

    var isMirrored: Bool { self == .front }

    /// Subtle visualizer adaptation: wider lenses spread the spectrum, the tele lens tightens it.
    var visualizerScale: Float {
        switch self {
        case .ultraWide: return 0.90
        case .tele: return 1.08
        default: return 1.0
        }
    }
}
