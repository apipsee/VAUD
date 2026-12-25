import SwiftUI
import Photos
import UIKit

/// Settings tab — About VAUD, how-to, storage, permissions and links.
struct SettingsView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var camera: CameraController
    @EnvironmentObject private var mic: MicInputController
    @Environment(\.openURL) private var openURL

    @State private var photoStatus: PHAuthorizationStatus = .notDetermined
    @State private var showMicSheet = false

    private let steps: [(title: String, detail: String)] = [
        ("Pilih lensa", "Ketuk chip lensa di kanan atas kamera: Selfie → 0.5× → 1× → 2× → Selfie."),
        ("Pilih soundtrack", "Ketuk ikon musik di kiri atas. Ambil lagu dari Files atau Music Library."),
        ("Lihat visualizer", "Batang FFT bergerak mengikuti file yang diputar — bukan mikrofon."),
        ("Foto atau video", "Switch Foto/Video di bawah kamera. Foto punya flash, rasio, timer; video punya zoom."),
        ("Rekam", "Ketuk tombol record. Video dan audio mulai bersamaan."),
        ("Mikrofon (opsional)", "Nyalakan mic kapan saja; suaranya jadi track tambahan di samping soundtrack."),
        ("Preview", "Tonton hasilnya, lalu bagikan ke TikTok / IG atau simpan ke Fotos."),
        ("Rapikan", "Pindahkan hasil ke folder Good atau Junk dari tab Folders.")
    ]

    private var versionString: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "2"
        return "\(version) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                heroCard
                howToCard
                micCard
                storageCard
                permissionsCard
                linksCard
                footer
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, Layout.tabBlock + 16)
        }
        .background(ScreenBackground())
        .onAppear {
            photoStatus = PhotoLibrarySaver.currentAddStatus()
        }
        .sheet(isPresented: $showMicSheet) {
            MicSettingsSheet()
                .environmentObject(mic)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Pengaturan")
                .font(.vaud(28, .heavy))
                .foregroundStyle(.white)
            Text("Tentang VAUD")
                .font(.vaud(12, .medium))
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    // MARK: - Cards

    private var heroCard: some View {
        VStack(spacing: 12) {
            AppGlyph(size: 78)
            HStack(spacing: 8) {
                Text("VAUD")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .tracking(6)
                    .padding(.leading, 6)
                    .foregroundStyle(.white)
                Text(versionString)
                    .font(.vaudMono(11, .bold))
                    .foregroundStyle(Color.vaudPurple)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule().fill(Color.vaudPurple.opacity(0.16)))
            }
            Text("AUDIO · VIDEO · SYNC")
                .font(.vaud(11, .semibold))
                .tracking(1.6)
                .foregroundStyle(.white.opacity(0.45))
            Text("Rekam video selfie sambil soundtrack favoritmu diputar, lengkap dengan visualizer yang mengikuti musiknya.")
                .font(.vaud(13))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .glass(26)
    }

    private var howToCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Cara pakai", icon: "hand.tap")
            ForEach(steps.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.vaud(12, .bold))
                        .foregroundStyle(Color.vaudPurple)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.vaudPurple.opacity(0.16)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(steps[index].title)
                            .font(.vaud(13, .semibold))
                            .foregroundStyle(.white)
                        Text(steps[index].detail)
                            .font(.vaud(12))
                            .foregroundStyle(.white.opacity(0.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glass(24)
    }

    private var micCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("Mikrofon", icon: "mic.fill")
            HStack(spacing: 10) {
                Circle()
                    .fill(mic.isEnabled ? Color.vaudPurple : Color.white.opacity(0.3))
                    .frame(width: 8, height: 8)
                Text(mic.isEnabled ? (mic.isCapturing ? "Merekam masukan" : "Aktif") : "Nonaktif")
                    .font(.vaud(13, .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                Text("\(mic.source.title) · \(mic.noiseSuppression.title)")
                    .font(.vaud(12, .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Button {
                Haptics.tap()
                showMicSheet = true
            } label: {
                HStack {
                    Text("Atur sumber & noise suppression")
                        .font(.vaud(12, .bold))
                        .foregroundStyle(Color.vaudPurple)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.vaudPurple)
                }
                .frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityIdentifier("settings-mic-options")
            Text("Mikrofon hanya aktif kalau kamu menyalakannya — tidak mengubah pengaturan iOS.")
                .font(.vaud(11))
                .foregroundStyle(.white.opacity(0.35))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glass(24)
    }

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("Penyimpanan", icon: "internaldrive")
            statRow("Soundtrack", "\(library.tracks.count) file · \(formatFileSize(library.totalTrackBytes))")
            statRow("Rekaman", "\(library.takes.count) file · \(formatTime(library.totalTakeDuration)) · \(formatFileSize(library.totalTakeBytes))")
            Text("Semua file tersimpan di ruang aplikasi VAUD pada iPhone.")
                .font(.vaud(11))
                .foregroundStyle(.white.opacity(0.35))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glass(24)
    }

    private var permissionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("Izin", icon: "checkmark.shield")
            HStack(spacing: 10) {
                Circle()
                    .fill(cameraStatusColor)
                    .frame(width: 8, height: 8)
                Text("Kamera")
                    .font(.vaud(13, .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(cameraStatusText)
                    .font(.vaud(12, .medium))
                    .foregroundStyle(.white.opacity(0.55))
                if camera.status == .denied {
                    Button("Buka Pengaturan") { openSettings() }
                        .font(.vaud(11, .bold))
                        .foregroundStyle(Color.vaudPurple)
                }
            }
            HStack(spacing: 10) {
                Circle()
                    .fill(photoStatusColor)
                    .frame(width: 8, height: 8)
                Text("Fotos")
                    .font(.vaud(13, .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(photoStatusText)
                    .font(.vaud(12, .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            Text("Fotos hanya diminta saat kamu menekan \"Simpan ke Fotos\".")
                .font(.vaud(11))
                .foregroundStyle(.white.opacity(0.35))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glass(24)
    }

    private var linksCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            cardTitle("Tautan", icon: "link")
                .padding(.bottom, 6)
            linkRow("GitHub · apipsee/VAUD", "Kode sumber aplikasi", "https://github.com/apipsee/VAUD")
            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
            linkRow("Laporkan masalah", "GitHub Issues", "https://github.com/apipsee/VAUD/issues")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glass(24)
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Text("VAUD \(versionString) · SwiftUI + AVFoundation")
                .font(.vaud(11, .semibold))
                .foregroundStyle(.white.opacity(0.35))
            Text("Semua proses berjalan di perangkat. Tidak ada akun, iklan, atau server.")
                .font(.vaud(11))
                .foregroundStyle(.white.opacity(0.3))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    // MARK: - Building blocks

    private func cardTitle(_ title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.vaudPurple)
            Text(title)
                .font(.vaud(13, .bold))
                .foregroundStyle(.white.opacity(0.85))
        }
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.vaud(13, .semibold))
                .foregroundStyle(.white)
            Spacer()
            Text(value)
                .font(.vaud(12, .medium))
                .foregroundStyle(.white.opacity(0.55))
        }
    }

    private func linkRow(_ title: String, _ subtitle: String, _ urlString: String) -> some View {
        Button {
            if let url = URL(string: urlString) {
                openURL(url)
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.vaud(13, .semibold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.vaud(11))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
    }

    // MARK: - Status helpers

    private var cameraStatusText: String {
        switch camera.status {
        case .ready: return "Diizinkan"
        case .denied: return "Belum diizinkan"
        case .unavailable: return "Tidak tersedia"
        case .requesting: return "Menunggu izin…"
        case .idle: return "Belum dimulai"
        }
    }

    private var cameraStatusColor: Color {
        switch camera.status {
        case .ready: return .vaudPurple
        case .denied: return .orange
        case .unavailable: return Color.white.opacity(0.3)
        default: return Color.white.opacity(0.3)
        }
    }

    private var photoStatusText: String {
        switch photoStatus {
        case .authorized: return "Diizinkan"
        case .limited: return "Terbatas"
        case .denied: return "Belum diizinkan"
        case .restricted: return "Dibatasi"
        case .notDetermined: return "Belum diminta"
        @unknown default: return "Tidak diketahui"
        }
    }

    private var photoStatusColor: Color {
        switch photoStatus {
        case .authorized, .limited: return .vaudPurple
        case .denied, .restricted: return .orange
        default: return Color.white.opacity(0.3)
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}
