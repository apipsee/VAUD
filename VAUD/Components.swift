import SwiftUI
import UIKit
import UniformTypeIdentifiers
import MediaPlayer

// MARK: - Button style (subtle opacity + scale on tap)

struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Round glass icon button (44 pt minimum touch target)

struct GlassIconButton: View {
    let systemName: String
    var size: CGFloat = 44
    var active: Bool = false
    var tint: Color = .white
    var label: String? = nil
    var identifier: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(.ultraThinMaterial)
                Circle().fill(active ? Color.vaudPurple.opacity(0.24) : Color.white.opacity(0.05))
                Circle().strokeBorder(active ? Color.vaudPurple.opacity(0.80) : Color.white.opacity(0.16), lineWidth: 1)
                Image(systemName: systemName)
                    .font(.system(size: size * 0.40, weight: .semibold))
                    .foregroundStyle(active ? Color.vaudPurple : tint.opacity(0.92))
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier(identifier ?? systemName)
        .accessibilityLabel(label ?? systemName)
    }
}

// MARK: - Pill buttons

enum PillKind {
    case primary
    case glass
    case ghost
}

struct VAUDButton: View {
    let title: String
    var icon: String? = nil
    var kind: PillKind = .primary
    var height: CGFloat = 50
    var identifier: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 14, weight: .bold))
                }
                Text(title).font(.vaud(14, .bold))
            }
            .foregroundStyle(kind == .primary ? Color.white : Color.white.opacity(0.9))
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(background)
            .contentShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier(identifier ?? title)
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case .primary:
            Capsule()
                .fill(LinearGradient(colors: [.vaudPurple, .vaudPurpleDeep], startPoint: .leading, endPoint: .trailing))
                .shadow(color: Color.vaudPurple.opacity(0.40), radius: 14, x: 0, y: 6)
        case .glass:
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Color.white.opacity(0.05)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        case .ghost:
            Capsule()
                .fill(Color.white.opacity(0.04))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        }
    }
}

// MARK: - Toast

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.vaud(12, .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.4), radius: 12, x: 0, y: 6)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

extension View {
    func toastOverlay(_ message: Binding<String?>) -> some View {
        overlay(alignment: .bottom) {
            if let text = message.wrappedValue {
                ToastView(text: text)
                    .padding(.bottom, Layout.tabBlock + 8)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: message.wrappedValue)
    }
}

// MARK: - Small animated pieces

struct PulsingDot: View {
    var color: Color = .vaudPurple
    var size: CGFloat = 8
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .opacity(dim ? 0.30 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.65).repeatForever(autoreverses: true)) {
                    dim = true
                }
            }
    }
}

/// In-app version of the VAUD app icon (purple gradient squircle + white waveform).
struct AppGlyph: View {
    var size: CGFloat = 72
    private let amplitudes: [CGFloat] = [0.42, 0.72, 1.0, 0.72, 0.42]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(LinearGradient(colors: [.vaudPurple, .vaudPurpleDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            HStack(alignment: .center, spacing: size * 0.055) {
                ForEach(amplitudes.indices, id: \.self) { index in
                    Capsule()
                        .fill(Color.white)
                        .frame(width: size * 0.085, height: size * 0.62 * amplitudes[index])
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Color.vaudPurple.opacity(0.45), radius: 18, x: 0, y: 8)
    }
}

// MARK: - Share sheet

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Files picker (Music · iCloud Drive · On My iPhone)

struct DocumentPicker: UIViewControllerRepresentable {
    var contentTypes: [UTType] = [.audio]
    var allowsMultiple: Bool = false
    let onPick: ([URL]) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.allowsMultipleSelection = allowsMultiple
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: DocumentPicker

        init(_ parent: DocumentPicker) {
            self.parent = parent
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            parent.onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}

// MARK: - Music library picker

struct MusicLibraryPicker: UIViewControllerRepresentable {
    let onPick: (MPMediaItem?) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> MPMediaPickerController {
        let picker = MPMediaPickerController(mediaTypes: .anyAudio)
        picker.delegate = context.coordinator
        picker.allowsPickingMultipleItems = false
        picker.showsItemsWithProtectedAssets = false
        picker.showsCloudItems = false
        picker.prompt = "Pilih soundtrack untuk video VAUD"
        return picker
    }

    func updateUIViewController(_ controller: MPMediaPickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, MPMediaPickerControllerDelegate {
        let parent: MusicLibraryPicker

        init(_ parent: MusicLibraryPicker) {
            self.parent = parent
        }

        func mediaPicker(_ mediaPicker: MPMediaPickerController, didPickMediaItems mediaItemCollection: MPMediaItemCollection) {
            mediaPicker.dismiss(animated: true)
            parent.onPick(mediaItemCollection.items.first)
        }

        func mediaPickerDidCancel(_ mediaPicker: MPMediaPickerController) {
            mediaPicker.dismiss(animated: true)
            parent.onCancel()
        }
    }
}
