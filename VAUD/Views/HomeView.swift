import SwiftUI
import UIKit
import MediaPlayer
import UniformTypeIdentifiers

/// The recorder: camera preview (~70% of the screen), audio picker, visualiser and record button.
struct HomeView: View {
    @EnvironmentObject private var recorder: Recorder
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var audio: AudioEngine
    @EnvironmentObject private var camera: CameraController

    @State private var showSourceMenu = false
    @State private var showFilePicker = false
    @State private var showMusicPicker = false
    @State private var isImporting = false
    @State private var importError: String?

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = max(geo.size.height, 480)
            let contentH = max(320, height - Layout.tabBlock)
            let visH = Layout.visualizerHeight
            let overlap = Layout.cameraOverlap
            let recordBlock = Layout.recordSize + 10
            let camH = max(260, contentH - recordBlock - 10 - (visH - overlap))

            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    cameraCard(height: camH)

                    VisualizerPanel(onSelectTrack: { openSourceMenu() })
                        .frame(height: visH)
                        .padding(.horizontal, 20)
                        .padding(.top, -overlap)

                    Spacer().frame(height: 10)

                    RecordButton(
                        isRecording: recorder.isRecording,
                        isProcessing: recorder.isProcessing,
                        progress: recorder.recordProgress,
                        isReady: library.selectedTrack != nil,
                        action: handleRecordTap
                    )

                    Spacer(minLength: 0)
                }
                .frame(width: width, height: contentH, alignment: .top)

                if showSourceMenu {
                    sourceMenuOverlay(width: width, height: contentH)
                }
            }
            .frame(width: width, height: height, alignment: .topLeading)
            .overlay(alignment: .top) { importingToast }
        }
        .background(ScreenBackground())
        .onAppear {
            camera.startSession()
            recorder.syncSelection()
        }
        .onDisappear {
            camera.stopSession()
        }
        .sheet(isPresented: $showFilePicker) {
            DocumentPicker(
                contentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff],
                onPick: { urls in
                    showFilePicker = false
                    if let url = urls.first { importAudio(from: url) }
                },
                onCancel: { showFilePicker = false }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showMusicPicker) {
            MusicLibraryPicker(
                onPick: { item in
                    showMusicPicker = false
                    handleMusicPick(item)
                },
                onCancel: { showMusicPicker = false }
            )
            .ignoresSafeArea()
        }
        .alert(
            "Gagal mengimpor audio",
            isPresented: Binding(
                get: { importError != nil },
                set: { newValue in if !newValue { importError = nil } }
            )
        ) {
            Button("Tutup", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
    }

    // MARK: - Camera card

    private func cameraCard(height: CGFloat) -> some View {
        ZStack {
            if camera.status == .ready {
                CameraPreviewView(session: camera.session)
            } else {
                cameraPlaceholder
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(Color(white: 0.05))
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [.clear, Color.black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .frame(height: 160)
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.16), Color.white.opacity(0.03)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .overlay(alignment: .topLeading) {
            GlassIconButton(
                systemName: "music.note",
                active: library.selectedTrack != nil,
                label: "Pilih soundtrack",
                identifier: "audio-picker-button"
            ) {
                toggleSourceMenu()
            }
            .padding(14)
        }
        .overlay(alignment: .top) {
            if recorder.isRecording {
                recChip.padding(.top, 18)
            } else {
                wordmark.padding(.top, 26)
            }
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private var cameraPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.04, blue: 0.19), Color.black],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [Color.vaudPurple.opacity(0.30), .clear],
                center: .center,
                startRadius: 10,
                endRadius: 280
            )

            VStack(spacing: 12) {
                switch camera.status {
                case .denied:
                    VStack(spacing: 12) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 30, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.55))
                        Text("Izin kamera diperlukan")
                            .font(.vaud(16, .semibold))
                            .foregroundStyle(.white)
                        Text("Aktifkan kamera untuk VAUD supaya pratinjau selfie muncul.")
                            .font(.vaud(12))
                            .foregroundStyle(.white.opacity(0.5))
                            .multilineTextAlignment(.center)
                        Button("Izinkan Kamera") { openSettings() }
                            .font(.vaud(13, .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(
                                Capsule().fill(
                                    LinearGradient(
                                        colors: [.vaudPurple, .vaudPurpleDeep],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                            )
                            .padding(.top, 4)
                    }
                case .unavailable:
                    VStack(spacing: 12) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 32, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.5))
                        Text("Kamera tidak tersedia")
                            .font(.vaud(16, .semibold))
                            .foregroundStyle(.white)
                        Text("Jalankan VAUD di iPhone untuk melihat pratinjau selfie.")
                            .font(.vaud(12))
                            .foregroundStyle(.white.opacity(0.5))
                            .multilineTextAlignment(.center)
                    }
                default:
                    VStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Menyiapkan kamera…")
                            .font(.vaud(13, .medium))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            .padding(.horizontal, 34)
        }
    }

    private var wordmark: some View {
        HStack(spacing: 6) {
            Text("VAUD")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .tracking(5)
                .padding(.leading, 5)
            Circle()
                .fill(Color.vaudPurple)
                .frame(width: 5, height: 5)
        }
        .foregroundStyle(Color.white.opacity(0.92))
        .shadow(color: Color.black.opacity(0.5), radius: 8)
        .accessibilityIdentifier("brand-title")
    }

    private var recChip: some View {
        HStack(spacing: 8) {
            PulsingDot(color: .vaudPurple, size: 8)
            Text("REC \(formatTime(recorder.elapsed))")
                .font(.vaudMono(12, .bold))
                .foregroundStyle(.white)
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.vaudPurple.opacity(0.5), lineWidth: 1))
        .accessibilityIdentifier("rec-chip")
    }

    // MARK: - Audio source menu

    private func toggleSourceMenu() {
        guard !recorder.isRecording, !recorder.isProcessing else { return }
        Haptics.tap()
        withAnimation(.easeOut(duration: 0.18)) {
            showSourceMenu.toggle()
        }
    }

    private func openSourceMenu() {
        guard !recorder.isRecording, !recorder.isProcessing else { return }
        Haptics.tap()
        withAnimation(.easeOut(duration: 0.18)) {
            showSourceMenu = true
        }
    }

    private func closeSourceMenu() {
        withAnimation(.easeOut(duration: 0.15)) {
            showSourceMenu = false
        }
    }

    private func sourceMenuOverlay(width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.45)
                .contentShape(Rectangle())
                .onTapGesture { closeSourceMenu() }
                .frame(width: width, height: height)

            VStack(alignment: .leading, spacing: 0) {
                menuRow(
                    icon: "folder",
                    title: "Files",
                    subtitle: "Music · iCloud Drive · On My iPhone",
                    identifier: "source-files"
                ) {
                    closeSourceMenu()
                    showFilePicker = true
                }

                Divider()
                    .overlay(Color.white.opacity(0.08))
                    .padding(.horizontal, 16)

                menuRow(
                    icon: "music.note",
                    title: "Music Library",
                    subtitle: "Lagu yang tersimpan di iPhone",
                    identifier: "source-music"
                ) {
                    closeSourceMenu()
                    showMusicPicker = true
                }

                Divider()
                    .overlay(Color.white.opacity(0.08))
                    .padding(.horizontal, 16)

                Text("Voice Memos: buka Voice Memos → Share → Simpan ke Files, lalu impor dari sini.")
                    .font(.vaud(11))
                    .foregroundStyle(.white.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
            }
            .frame(width: 300)
            .glass(24)
            .padding(.leading, 26)
            .padding(.top, 70)
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }

    private func menuRow(icon: String, title: String, subtitle: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.vaudPurple.opacity(0.18))
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.vaudPurple)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.vaud(15, .semibold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.vaud(11))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.3))
            }
            .padding(.horizontal, 14)
            .frame(height: 66)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Import

    private func importAudio(from url: URL) {
        guard !isImporting else { return }
        isImporting = true
        Task {
            let failure = await recorder.importTrack(from: url)
            if let failure {
                importError = failure
            } else {
                Haptics.notify(.success)
            }
            isImporting = false
        }
    }

    private func handleMusicPick(_ item: MPMediaItem?) {
        guard let item else { return }
        guard let assetURL = item.assetURL else {
            importError = "Lagu ini belum diunduh atau dilindungi DRM. Pilih lagu yang tersimpan di perangkat."
            return
        }
        let title = item.title
        let artist = item.artist
        guard !isImporting else { return }
        isImporting = true
        Task {
            let failure = await recorder.importTrack(from: assetURL, title: title, artist: artist)
            if let failure {
                importError = failure
            } else {
                Haptics.notify(.success)
            }
            isImporting = false
        }
    }

    @ViewBuilder
    private var importingToast: some View {
        if isImporting {
            HStack(spacing: 8) {
                ProgressView().tint(.white).scaleEffect(0.8)
                Text("Mengimpor audio…")
                    .font(.vaud(12, .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            .padding(.top, 14)
            .transition(.opacity)
        }
    }

    // MARK: - Record

    private func handleRecordTap() {
        if recorder.isRecording {
            recorder.stopRecording()
        } else if recorder.isProcessing {
            return
        } else if library.selectedTrack == nil {
            openSourceMenu()
        } else {
            recorder.startRecording()
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}
