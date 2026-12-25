import SwiftUI
import Photos
import UIKit

/// Detail sheet for one take: looping preview, metadata, folder (Good / Junk), share / save / delete.
struct TakeDetailView: View {
    let takeID: UUID

    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var showShare = false
    @State private var confirmDelete = false
    @State private var isSaving = false
    @State private var saved = false
    @State private var saveFailed = false

    private var take: Take? { library.take(withID: takeID) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let take {
                content(take)
            } else {
                VStack(spacing: 14) {
                    Text("Rekaman sudah dihapus")
                        .font(.vaud(16, .semibold))
                        .foregroundStyle(.white)
                    VAUDButton(title: "Tutup", kind: .glass, height: 46, identifier: "detail-close") {
                        dismiss()
                    }
                    .frame(width: 160)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showShare) {
            if let take {
                ShareSheet(items: [library.takeURL(for: take)])
                    .ignoresSafeArea()
            }
        }
        .confirmationDialog("Hapus rekaman ini?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Hapus", role: .destructive) {
                if let take {
                    library.deleteTake(take)
                    Haptics.notify(.success)
                    dismiss()
                }
            }
            Button("Batal", role: .cancel) { }
        } message: {
            Text(take?.isPhoto == true ? "File foto akan dihapus dari VAUD." : "File video akan dihapus dari VAUD.")
        }
        .alert("Gagal menyimpan ke Fotos", isPresented: $saveFailed) {
            Button("Tutup", role: .cancel) { }
        } message: {
            Text("Periksa izin Fotos untuk VAUD di Pengaturan.")
        }
    }

    // MARK: - Content

    private func content(_ take: Take) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                header(take)

                Group {
                    if take.isPhoto {
                        TakePhotoDetail(url: library.takeURL(for: take))
                            .frame(width: 250, height: 333)
                    } else {
                        LoopingPlayerView(url: library.takeURL(for: take))
                            .aspectRatio(9.0 / 16.0, contentMode: .fit)
                            .frame(maxWidth: 250)
                            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 26, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.6), radius: 20, x: 0, y: 10)
                    }
                }

                infoCard(take)
                folderPicker(take)
                actions(take)
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
    }

    private func header(_ take: Take) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(take.displayTitle)
                    .font(.vaud(20, .bold))
                    .foregroundStyle(.white)
                Text(take.detailLine)
                    .font(.vaud(12, .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer()
            GlassIconButton(systemName: "xmark", label: "Tutup", identifier: "detail-close") {
                dismiss()
            }
        }
    }

    private func infoCard(_ take: Take) -> some View {
        VStack(spacing: 0) {
            if take.isPhoto {
                infoRow("Jenis", "Foto")
            } else {
                infoRow("Durasi", formatTime(take.duration))
            }
            divider
            infoRow("Soundtrack", take.trackTitle ?? "—")
            divider
            infoRow("Ukuran", formatFileSize(take.sizeBytes))
            divider
            infoRow("Dibuat", Self.dateFormatter.string(from: take.createdAt))
        }
        .padding(.horizontal, 14)
        .glass(20)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 1)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.vaud(12, .medium))
                .foregroundStyle(.white.opacity(0.5))
            Spacer(minLength: 12)
            Text(value)
                .font(.vaud(13, .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(height: 40)
    }

    private func folderPicker(_ take: Take) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Folder")
                .font(.vaud(12, .semibold))
                .foregroundStyle(.white.opacity(0.5))
            HStack(spacing: 8) {
                folderChip(take, folder: .none, title: "Belum", icon: "tray")
                folderChip(take, folder: .good, title: "Good", icon: "checkmark.seal")
                folderChip(take, folder: .junk, title: "Junk", icon: "trash")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func folderChip(_ take: Take, folder: TakeFolder, title: String, icon: String) -> some View {
        let active = take.folder == folder
        return Button {
            Haptics.tap()
            withAnimation(.easeInOut(duration: 0.18)) {
                library.move(take, to: folder)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title).font(.vaud(13, .semibold))
            }
            .foregroundStyle(active ? Color.white : Color.white.opacity(0.55))
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(Capsule().fill(active ? Color.vaudPurple.opacity(0.35) : Color.white.opacity(0.05)))
            .overlay(
                Capsule().strokeBorder(
                    active ? Color.vaudPurple.opacity(0.7) : Color.white.opacity(0.08),
                    lineWidth: 1
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("folder-chip-\(folder.rawValue)")
    }

    private func actions(_ take: Take) -> some View {
        VStack(spacing: 10) {
            VAUDButton(title: "Bagikan", icon: "square.and.arrow.up", kind: .primary, height: 50, identifier: "detail-share") {
                Haptics.impact(.light)
                showShare = true
            }
            HStack(spacing: 10) {
                VAUDButton(
                    title: saved ? "Tersimpan" : (isSaving ? "Menyimpan…" : "Simpan ke Fotos"),
                    icon: saved ? "checkmark" : "square.and.arrow.down",
                    kind: .glass,
                    height: 50,
                    identifier: "detail-save"
                ) {
                    saveToPhotos(take)
                }
                .disabled(isSaving || saved)

                VAUDButton(title: "Hapus", icon: "trash", kind: .ghost, height: 50, identifier: "detail-delete") {
                    confirmDelete = true
                }
            }
        }
    }

    // MARK: - Helpers

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "id_ID")
        formatter.dateFormat = "d MMM yyyy, HH.mm"
        return formatter
    }()

    private func saveToPhotos(_ take: Take) {
        guard !isSaving, !saved else { return }
        isSaving = true
        let url = library.takeURL(for: take)
        Task {
            let status = await PhotoLibrarySaver.requestAddAccess()
            guard status == .authorized || status == .limited else {
                isSaving = false
                saveFailed = true
                return
            }
            do {
                try await PhotoLibrarySaver.save(at: url, isPhoto: take.isPhoto)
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

/// Full-frame preview for a photo take (letterboxed inside a 3:4 card).
private struct TakePhotoDetail: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.white.opacity(0.05)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.6), radius: 20, x: 0, y: 10)
        .task(id: url) {
            if let cached = ThumbnailLoader.cached(url) {
                image = cached
                return
            }
            image = await ThumbnailLoader.load(url: url)
        }
    }
}
