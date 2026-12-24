import SwiftUI

/// Folders tab — sort every take into "Good" or "Junk".
struct FoldersView: View {
    @EnvironmentObject private var library: LibraryStore
    let goToRecorder: () -> Void

    @State private var filter: TakeFolder?
    @State private var selectedTake: TakeRef?
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                folderCards
                section
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, Layout.tabBlock + 16)
        }
        .background(ScreenBackground())
        .toastOverlay($toast)
        .sheet(item: $selectedTake) { ref in
            TakeDetailView(takeID: ref.id)
                .environmentObject(library)
        }
    }

    // MARK: - Header & folder cards

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Folder")
                .font(.vaud(28, .heavy))
                .foregroundStyle(.white)
            Text("Rapikan hasil rekaman ke Good atau Junk")
                .font(.vaud(12, .medium))
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    private var folderCards: some View {
        HStack(spacing: 12) {
            folderCard(.good, title: "Good", icon: "checkmark.seal.fill", tint: Color.vaudPurple)
            folderCard(.junk, title: "Junk", icon: "trash.fill", tint: Color.white.opacity(0.65))
        }
    }

    private func folderCard(_ folder: TakeFolder, title: String, icon: String, tint: Color) -> some View {
        let items = library.takes(in: folder)
        let active = filter == folder

        return Button {
            Haptics.tap()
            withAnimation(.easeInOut(duration: 0.2)) {
                filter = active ? nil : folder
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(active ? Color.white : tint)
                    Spacer()
                    Text("\(items.count)")
                        .font(.vaud(26, .heavy))
                        .foregroundStyle(.white)
                }
                Spacer(minLength: 0)
                Text(title)
                    .font(.vaud(15, .bold))
                    .foregroundStyle(.white)
                Text(items.isEmpty ? "Kosong" : "\(formatTime(items.reduce(0) { $0 + $1.duration })) · \(formatFileSize(items.reduce(0) { $0 + $1.sizeBytes }))")
                    .font(.vaud(11, .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            .padding(14)
            .frame(height: 118, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(LinearGradient(colors: [.vaudPurple, .vaudPurpleDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .fill(Color.black.opacity(0.25))
                        )
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white.opacity(active ? 0.30 : 0.09), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("folder-\(title.lowercased())")
    }

    // MARK: - Take list

    private var visibleTakes: [Take] {
        if let filter {
            return library.takes(in: filter)
        }
        return library.takes.filter { $0.folder == .none }
    }

    @ViewBuilder
    private var section: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(filter?.label ?? "Belum dirapikan")
                    .font(.vaud(16, .bold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(visibleTakes.count)")
                    .font(.vaudMono(12, .semibold))
                    .foregroundStyle(.white.opacity(0.45))
            }

            if library.takes.isEmpty {
                emptyState
            } else if visibleTakes.isEmpty {
                Text(filter == nil ? "Semua rekaman sudah dirapikan." : "Belum ada rekaman di folder ini.")
                    .font(.vaud(13))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 18)
            } else {
                VStack(spacing: 8) {
                    ForEach(visibleTakes) { take in
                        takeRow(take)
                    }
                }
            }
        }
    }

    private func takeRow(_ take: Take) -> some View {
        HStack(spacing: 10) {
            Button {
                Haptics.tap()
                selectedTake = TakeRef(id: take.id)
            } label: {
                HStack(spacing: 12) {
                    TakeThumbnail(url: library.takeURL(for: take))
                        .frame(width: 46, height: 62)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(take.displayTitle)
                            .font(.vaud(13, .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(formatTime(take.duration)) · \(formatFileSize(take.sizeBytes))")
                            .font(.vaud(11))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if filter == nil {
                GlassIconButton(
                    systemName: "checkmark",
                    active: true,
                    label: "Pindahkan ke Good",
                    identifier: "move-good-\(take.id.uuidString)"
                ) {
                    move(take, to: .good)
                }
                GlassIconButton(
                    systemName: "trash",
                    label: "Pindahkan ke Junk",
                    identifier: "move-junk-\(take.id.uuidString)"
                ) {
                    move(take, to: .junk)
                }
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.3))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.04)))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.vaudPurple.opacity(0.14))
                    .frame(width: 92, height: 92)
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Color.vaudPurple)
            }
            Text("Belum ada rekaman untuk dirapikan")
                .font(.vaud(18, .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("Rekam dulu, lalu pindahkan hasilnya ke folder Good atau Junk di sini.")
                .font(.vaud(13))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
            VAUDButton(title: "Rekam sekarang", icon: "video.fill", kind: .primary, height: 50, identifier: "folders-record") {
                goToRecorder()
            }
            .frame(maxWidth: 220)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
        .padding(.horizontal, 16)
    }

    // MARK: - Actions

    private func move(_ take: Take, to folder: TakeFolder) {
        Haptics.tap()
        withAnimation(.easeInOut(duration: 0.2)) {
            library.move(take, to: folder)
        }
        let message = folder == .good ? "Dipindah ke Good" : "Dipindah ke Junk"
        toast = message
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if toast == message {
                withAnimation(.easeInOut(duration: 0.2)) {
                    toast = nil
                }
            }
        }
    }
}
