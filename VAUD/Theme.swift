import SwiftUI
import UIKit

// MARK: - Palette (Purple #A855F7 · Black #000000 · White #FFFFFF)

extension Color {
    static let vaudPurple = Color(red: 168 / 255, green: 85 / 255, blue: 247 / 255)      // #A855F7
    static let vaudPurpleDeep = Color(red: 109 / 255, green: 40 / 255, blue: 217 / 255)  // #6D28D9
    static let vaudPurpleSoft = Color(red: 233 / 255, green: 213 / 255, blue: 255 / 255) // #E9D5FF
    static let vaudMuted = Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255)      // #8E8E93
}

extension Font {
    /// Rounded system font used across the app.
    static func vaud(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func vaudMono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: - Layout constants

enum Layout {
    static let screenPadding: CGFloat = 20
    static let tabBarHeight: CGFloat = 56
    static let tabBarBottomPadding: CGFloat = 4
    static let tabBlock: CGFloat = tabBarHeight + tabBarBottomPadding
    static let recordSize: CGFloat = 74
    static let visualizerHeight: CGFloat = 84
    static let cameraOverlap: CGFloat = 40
    static let touchTarget: CGFloat = 44
}

// MARK: - Formatting helpers

func formatTime(_ value: TimeInterval) -> String {
    guard value.isFinite, value > 0 else { return "0:00" }
    let total = Int(value.rounded())
    let seconds = total % 60
    let minutes = (total / 60) % 60
    let hours = total / 3600
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, seconds)
    }
    return String(format: "%d:%02d", minutes, seconds)
}

func formatFileSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
}

// MARK: - Haptics

enum Haptics {
    static func tap() {
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
}

// MARK: - Liquid glass

extension View {
    func glass(_ cornerRadius: CGFloat = 24) -> some View {
        modifier(GlassBackground(cornerRadius: cornerRadius))
    }
}

struct GlassBackground: ViewModifier {
    var cornerRadius: CGFloat = 24

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(
                shape
                    .fill(.ultraThinMaterial)
                    .overlay(shape.fill(Color.black.opacity(0.20)))
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.22), Color.white.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .shadow(color: Color.black.opacity(0.35), radius: 16, x: 0, y: 8)
    }
}

/// Black canvas with two soft purple glows — used by every screen except the camera.
struct ScreenBackground: View {
    var body: some View {
        ZStack {
            Color.black
            RadialGradient(
                colors: [Color.vaudPurple.opacity(0.20), .clear],
                center: UnitPoint(x: 0.12, y: -0.02),
                startRadius: 0,
                endRadius: 420
            )
            RadialGradient(
                colors: [Color.vaudPurpleDeep.opacity(0.16), .clear],
                center: UnitPoint(x: 0.95, y: 0.30),
                startRadius: 0,
                endRadius: 360
            )
        }
        .ignoresSafeArea()
    }
}
