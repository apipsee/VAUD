import SwiftUI

// MARK: - Shared chip

/// Compact glass capsule used for the on-camera chips (lens, flash, aspect, timer, mic).
/// The capsule is 36 pt tall but the tappable frame is 44 × 44 minimum.
struct CameraChip: View {
    let icon: String
    var title: String? = nil
    var active: Bool = true
    var tint: Color = .white
    var identifier: String? = nil
    var label: String? = nil
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .bold))
                if let title {
                    Text(title)
                        .font(.vaud(11, .bold))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(active ? Color.white : tint.opacity(0.85))
            .padding(.horizontal, title == nil ? 13 : 10)
            .frame(height: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().fill(active ? Color.vaudPurple.opacity(0.30) : Color.black.opacity(0.22)))
            .overlay(Capsule().strokeBorder(active ? Color.vaudPurple.opacity(0.85) : Color.white.opacity(0.16), lineWidth: 1))
            .clipShape(Capsule())
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityIdentifier(identifier ?? icon)
        .accessibilityLabel(label ?? title ?? icon)
    }
}

// MARK: - Lens (camera mode) chip

/// Tap cycles Selfie → Ultra-Wide → Wide → Tele → Selfie.
struct LensChip: View {
    let mode: CameraMode
    let isSwitching: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        CameraChip(
            icon: isSwitching ? "camera.aperture" : "camera.fill",
            title: mode.shortLabel,
            active: true,
            identifier: "lens-button",
            label: "Ganti lensa · sekarang \(mode.title)",
            enabled: enabled,
            action: action
        )
    }
}

// MARK: - Flash chip

struct FlashChip: View {
    let flash: FlashSetting
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        CameraChip(
            icon: flash.icon,
            title: flash.label,
            active: flash != .off,
            identifier: "flash-button",
            label: "Flash \(flash.label)",
            enabled: enabled,
            action: action
        )
    }
}

// MARK: - Aspect chip (photo)

struct AspectChip: View {
    let aspect: PhotoAspect
    let action: () -> Void

    var body: some View {
        CameraChip(
            icon: "aspectratio",
            title: aspect.label,
            active: true,
            identifier: "aspect-button",
            label: "Rasio foto \(aspect.label)",
            action: action
        )
    }
}

// MARK: - Timer chip (photo)

struct TimerChip: View {
    let timer: TimerSetting
    let action: () -> Void

    var body: some View {
        CameraChip(
            icon: "timer",
            title: timer.label,
            active: timer != .off,
            identifier: "timer-button",
            label: "Timer \(timer.label)",
            action: action
        )
    }
}

// MARK: - Photo / Video switch

struct CaptureModeSwitch: View {
    let mode: CaptureMode
    let enabled: Bool
    let onSelect: (CaptureMode) -> Void

    var body: some View {
        HStack(spacing: 0) {
            segment(.photo, icon: "camera.fill", label: "Foto")
            segment(.video, icon: "video.fill", label: "Video")
        }
        .padding(3)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().fill(Color.black.opacity(0.22)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .clipShape(Capsule())
        .frame(minHeight: 44)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityIdentifier("capture-mode-switch")
    }

    private func segment(_ target: CaptureMode, icon: String, label: String) -> some View {
        let selected = mode == target
        return Button {
            onSelect(target)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                Text(label)
                    .font(.vaud(11, .bold))
            }
            .foregroundStyle(selected ? Color.white : Color.white.opacity(0.6))
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background(
                Capsule().fill(selected ? AnyShapeStyle(LinearGradient(colors: [.vaudPurple, .vaudPurpleDeep], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Color.clear))
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier(target == .photo ? "mode-photo" : "mode-video")
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Zoom capsule (slider alternative to pinch)

struct ZoomCapsule: View {
    let zoom: CGFloat
    let maxZoom: CGFloat
    let onChange: (CGFloat) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "minus.magnifyingglass")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.65))
            Slider(
                value: Binding(get: { Double(zoom) }, set: { onChange(CGFloat($0)) }),
                in: 1.0...Double(max(maxZoom, 1.0))
            )
            .tint(Color.vaudPurple)
            .accessibilityIdentifier("zoom-slider")
            .accessibilityLabel("Zoom digital")
            Text(String(format: "%.1f×", zoom))
                .font(.vaudMono(11, .bold))
                .foregroundStyle(Color.vaudPurple)
                .monospacedDigit()
                .frame(width: 34, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().fill(Color.black.opacity(0.22)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .clipShape(Capsule())
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Mic toggle + input level meter

struct MicCapsule: View {
    let isEnabled: Bool
    let isActive: Bool
    let isCapturing: Bool
    let level: Float
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isEnabled ? "mic.fill" : "mic.slash.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isEnabled ? Color.vaudPurple : Color.white.opacity(0.7))
                MicLevelMeter(level: level, isCapturing: isCapturing, isEnabled: isEnabled && isActive)
                    .frame(width: 46)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().fill(isEnabled ? Color.vaudPurple.opacity(0.22) : Color.black.opacity(0.22)))
            .overlay(Capsule().strokeBorder(isEnabled ? Color.vaudPurple.opacity(0.75) : Color.white.opacity(0.16), lineWidth: 1))
            .clipShape(Capsule())
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("mic-toggle")
        .accessibilityLabel(isEnabled ? "Matikan mikrofon" : "Nyalakan mikrofon")
        .accessibilityValue(isEnabled ? "Aktif" : "Nonaktif")
    }
}

/// Five-bar input meter. Bright while the mic is capturing, dim while it is only armed.
struct MicLevelMeter: View {
    let level: Float
    let isCapturing: Bool
    let isEnabled: Bool

    private let bars = 5

    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(0..<bars, id: \.self) { index in
                let threshold = Float(index + 1) / Float(bars)
                let lit = isEnabled && level >= threshold * 0.85
                Capsule()
                    .fill(barColor(index: index, lit: lit))
                    .frame(width: 4, height: barHeight(index))
            }
        }
        .frame(height: 20)
        .opacity(isEnabled ? (isCapturing ? 1.0 : 0.55) : 0.25)
        .animation(.easeOut(duration: 0.08), value: level)
    }

    private func barHeight(_ index: Int) -> CGFloat {
        let mid = CGFloat(bars - 1) / 2
        let distance = abs(CGFloat(index) - mid) / mid
        return 8 + (20 - 8) * (1 - distance)
    }

    private func barColor(index: Int, lit: Bool) -> Color {
        guard lit else { return Color.white.opacity(0.16) }
        if index >= bars - 1 { return .red.opacity(0.85) }
        if index >= bars - 2 { return .orange }
        return .vaudPurple
    }
}

// MARK: - Countdown overlay (3 · 2 · 1)

struct CountdownOverlay: View {
    let value: Int

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
            Text("\(value)")
                .font(.system(size: 96, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .shadow(color: Color.vaudPurple.opacity(0.8), radius: 24, x: 0, y: 0)
                .transition(.scale(scale: 1.25).combined(with: .opacity))
        }
        .allowsHitTesting(false)
        .accessibilityIdentifier("countdown-overlay")
        .accessibilityLabel("Hitungan mundur \(value)")
    }
}

// MARK: - Focus reticle

struct FocusReticle: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5)
            .frame(width: 64, height: 64)
            .shadow(color: Color.black.opacity(0.4), radius: 4, x: 0, y: 2)
            .allowsHitTesting(false)
    }
}

// MARK: - Photo aspect mask

/// Darkens the parts of the camera preview that fall outside the chosen photo ratio.
struct PhotoAspectMask: View {
    let aspect: PhotoAspect
    let size: CGSize

    var body: some View {
        if size.width > 0, size.height > 0 {
            let insets = PhotoAspectMask.insets(aspect: aspect, in: size)
            ZStack {
                Color.black
                Color.clear
                    .frame(width: size.width - insets.horizontal, height: size.height - insets.vertical)
                    .overlay(
                        Rectangle()
                            .strokeBorder(Color.white.opacity(0.55), lineWidth: 1)
                    )
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
            .opacity(0.75)
            .allowsHitTesting(false)
        }
    }

    /// Height to cut from the short axis so the visible frame equals the target ratio.
    static func insets(aspect: PhotoAspect, in size: CGSize) -> (horizontal: CGFloat, vertical: CGFloat) {
        let targetHeight = size.width / aspect.ratio
        if targetHeight <= size.height {
            return (0, size.height - targetHeight)
        }
        let targetWidth = size.height * aspect.ratio
        return (size.width - targetWidth, 0)
    }
}
