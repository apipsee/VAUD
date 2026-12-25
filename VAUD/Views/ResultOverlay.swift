import SwiftUI
import Photos

/// Full-screen result after a take was muxed: 3-second looping preview, then share / save / re-record.
struct ResultOverlay: View {
    let result: TakeResult

    @Environment(\.dismiss) private var dismiss

    @State private var showActions = false
    @State private var countdown = 3
    @State private var progress: CGFloat = 0
    @State private var showShare = false
    @State private var isSaving = false
    @State private var saved = false
    @State private var saveFailed = false

    var body: some View {
        GeometryReader { geo in
            let previewHeight = min(geo.size.height * 0.56, (geo.size.width - 96) * 16 / 9)
            let previewWidth = previewHeight * 9 / 16

            ZStack {
                Color.black.ignoresSafeArea()
                RadialGradient(
                    colors: [Color.vaudPurple.opacity(0.20), .clear],
                    center: .top,
                    startRadius: 20,
                    endRadius: 420
                )
                .ignoresSafeArea()

                VStack(spacing: 14) {
                    VStack(spacing: 4) {
                        Text("Preview")
                            .font(.vaud(24, .bold))
                            .foregroundStyle(.white)
                        Text(subtitle)
                            .font(.vaud(12, .medium))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .padding(.top, 10)

                    if isPhoto {
                        photoPreview(geo: geo)
                    } else {
                        LoopingPlayerView(url: result.url)
                            .frame(width: previewWidth, height: previewHeight)
                            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 28, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.6), radius: 22, x: 0, y: 12)
                            .accessibilityIdentifier("result-preview")
                    }

                    if showActions {
                        actions
                    } else {
                        previewTimer
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            if isPhoto {
                withAnimation(.easeOut(duration: 0.25)) { showActions = true }
            } else {
                await runPreviewCountdown()
            }
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [result.url])
                .ignoresSafeArea()
        }
        .alert("Gagal menyimpan ke Fotos", isPresented: $saveFailed) {
            Button("Tutup", role: .cancel) { }
        } message: {
            Text("Periksa izin Fotos untuk VAUD di Pengaturan.")
        }
    }

    // MARK: - 3 second preview

    private var isPhoto: Bool { result.take.isPhoto }

    private var subtitle: String {
        if isPhoto { return "Foto siap dibagikan" }
        return showActions ? "Siap dibagikan" : "Memutar preview 3 detik…"
    }

    /// Still photo: shown at its cropped aspect ratio inside the same footprint as the video.
    private func photoPreview(geo: GeometryProxy) -> some View {
        Group {
            if let image = UIImage(contentsOfFile: result.url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                    )
            } else {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.white.opacity(0.06))
            }
        }
        .frame(maxWidth: geo.size.width - 48,
               maxHeight: min(geo.size.height * 0.56, (geo.size.width - 96) * 16 / 9))
        .shadow(color: Color.black.opacity(0.6), radius: 22, x: 0, y: 12)
        .accessibilityIdentifier("result-photo")
    }

    private func runPreviewCountdown() async {
        withAnimation(.linear(duration: 3.0)) {
            progress = 1
        }
        for step in [3, 2, 1] {
            withAnimation(.easeOut(duration: 0.15)) {
                countdown = step
            }
            do {
                try await Task.sleep(nanoseconds: 1_000_000_000)
            } catch {
                return
            }
        }
        withAnimation(.easeOut(duration: 0.25)) {
            showActions = true
        }
    }

    private var previewTimer: some View {
        VStack(spacing: 10) {
            Text("\(countdown)")
                .font(.vaud(40, .heavy))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .accessibilityIdentifier("preview-countdown")

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule()
                        .fill(Color.vaudPurple)
                        .frame(width: max(6, proxy.size.width * progress))
                }
            }
            .frame(width: 170, height: 4)
        }
        .frame(height: 114)
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: 10) {
            VAUDButton(
                title: "Bagikan ke TikTok / IG",
                icon: "square.and.arrow.up",
                kind: .primary,
                height: 52,
                identifier: "share-button"
            ) {
                Haptics.impact(.light)
                showShare = true
            }

            HStack(spacing: 10) {
                VAUDButton(
                    title: saved ? "Tersimpan" : (isSaving ? "Menyimpan…" : "Simpan ke Fotos"),
                    icon: saved ? "checkmark" : "square.and.arrow.down",
                    kind: .glass,
                    height: 50,
                    identifier: "save-button"
                ) {
                    saveToPhotos()
                }
                .disabled(isSaving || saved)

                VAUDButton(
                    title: "Rekam lagi",
                    icon: "arrow.counterclockwise",
                    kind: .ghost,
                    height: 50,
                    identifier: "again-button"
                ) {
                    Haptics.tap()
                    dismiss()
                }
            }
        }
        .frame(height: 114, alignment: .center)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private func saveToPhotos() {
        guard !isSaving, !saved else { return }
        isSaving = true
        Task {
            let status = await PhotoLibrarySaver.requestAddAccess()
            guard status == .authorized || status == .limited else {
                isSaving = false
                saveFailed = true
                return
            }
            do {
                try await PhotoLibrarySaver.save(at: result.url, isPhoto: isPhoto)
                withAnimation(.easeOut(duration: 0.2)) {
                    saved = true
                }
                Haptics.notify(.success)
            } catch {
                saveFailed = true
            }
            isSaving = false
        }
    }
}
