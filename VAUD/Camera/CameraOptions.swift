import AVFoundation
import CoreGraphics

/// Photo or video capture.
enum CaptureMode: String, CaseIterable {
    case photo
    case video
}

/// Flash for photos, torch for video recording.
enum FlashSetting: String, CaseIterable {
    case auto
    case on
    case off

    var label: String {
        switch self {
        case .auto: return "AUTO"
        case .on: return "ON"
        case .off: return "OFF"
        }
    }

    var icon: String {
        switch self {
        case .auto: return "bolt"
        case .on: return "bolt.fill"
        case .off: return "bolt.slash.fill"
        }
    }

    var avFlashMode: AVCaptureDevice.FlashMode {
        switch self {
        case .auto: return .auto
        case .on: return .on
        case .off: return .off
        }
    }

    var next: FlashSetting {
        switch self {
        case .auto: return .on
        case .on: return .off
        case .off: return .auto
        }
    }
}

/// Photo self-timer.
enum TimerSetting: String, CaseIterable {
    case off
    case three
    case ten

    var seconds: Int {
        switch self {
        case .off: return 0
        case .three: return 3
        case .ten: return 10
        }
    }

    var label: String {
        switch self {
        case .off: return "OFF"
        case .three: return "3s"
        case .ten: return "10s"
        }
    }

    var next: TimerSetting {
        switch self {
        case .off: return .three
        case .three: return .ten
        case .ten: return .off
        }
    }
}

/// Photo crop. The ratio is width / height inside the portrait frame.
enum PhotoAspect: String, CaseIterable {
    case ratio4x3
    case ratio16x9
    case ratio1x1
    case ratio9x16

    var ratio: CGFloat {
        switch self {
        case .ratio4x3: return 3.0 / 4.0
        case .ratio16x9: return 16.0 / 9.0
        case .ratio1x1: return 1.0
        case .ratio9x16: return 9.0 / 16.0
        }
    }

    var label: String {
        switch self {
        case .ratio4x3: return "4:3"
        case .ratio16x9: return "16:9"
        case .ratio1x1: return "1:1"
        case .ratio9x16: return "9:16"
        }
    }

    var next: PhotoAspect {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}
