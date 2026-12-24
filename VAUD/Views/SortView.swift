import SwiftUI
import UniformTypeIdentifiers
import MediaPlayer

/// Sort tab — the imported soundtrack library with ordering options (recent / title / duration).
struct SortView: View {
    @EnvironmentObject private var recorder: Recorder
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var audio: AudioEngine

    enum TrackSort: String, CaseIterable, Identifiable {
        case recent
        case name
        case duration

        var id: String { rawValue }

        var label: String {
            switch self {
            case .recent: return "Terbaru"
            case .name: return "Judul"
            case .duration: return "Durasi"
            }
        }
    }

    @AppStorage("vaud.trackSort") private var sortRaw = TrackSort.recent.rawValue
    @State private var showFilePicker = false
    @State private var showMusicPicker = false
    @State private var isImporting = false
    @State private var importError: String?

    private var sort: TrackSort { TrackSort(rawValue: sortRaw) ?? .recent }

    private var sortedTracks: [Track] {
        switch sort {
        case .recent:
            return library.tracks.sorted { $0.addedAt > $1.addedAt }
        case .name:
            return library.tracks.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .duration:
            return library.tracks.sorted { $0.duration > $1.duration }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                header
                sortChips
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 10)

            if library.tracks.isEmpty {
                ScrollView {
                    emptyState
                        .padding(.horizontal, 20)
                        .padding(.top, 24)
                        .padding(.bottom, Layout.tabBlock + 16)
                }
            } else {
                trackList
            }
        }
        .background(ScreenBackground())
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

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Soundtrack")
                    .font(.vaud(28, .heavy))
                    .foregroundStyle(.white)
                Text("Pilih lagu, lalu urutkan sesuai selera")
                    .font(.vaud(12, .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            Menu {
                Button {
                    showFilePicker = true
                } label: {
                    Label("Files", systemImage: "folder")
                }
                Button {
                    showMusicPicker = true
                } label: {
                    Label("Music Library", systemImage: "music.note")
                }
            } label: {
                ZStack {
                    Circle().fill(.ultraThinMaterial)
                    Circle().fill(Color.vaudPurple.opacity(0.20))
                    Circle().strokeBorder(Color.vaudPurple.opacity(0.55), lineWidth: 1)
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.vaudPurple)
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
            }
            .accessibilityIdentifier("track-import-menu")
            .accessibilityLabel("Impor soundtrack")
        }
    }

    private var sortChips: some View {
        HStack(spacing: 8) {
            ForEach(TrackSort.allCases) { option in
                let active = sort == option
                Button {
                    Haptics.tap()
                    withAnimation(.easeInOut(duration: 0.18)) {
                        sortRaw = option.rawValue
                    }
                } label: {
                    Text(option.label)
                        .font(.vaud(12, .semibold))
                        .foregroundStyle(active ? Color.white : Color.white.opacity(0.5))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Capsule().fill(active ? Color.vaudPurple.opacity(0.28) : Color.white.opacity(0.05)))
                        .overlay(
                            Capsule().strokeBorder(
                                active ? Color.vaudPurple.opacity(0.7) : Color.white.opacity(0.08),
                                lineWidth: 1
                            )
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityIdentifier("sort-\(option.rawValue)")
            }
            Spacer()
        }
    }

    // MARK: - List

    private var trackList: some View {
        List {
            ForEach(sortedTracks) { track in
                row(track)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            delete(track)
                        } label: {
                            Label("Hapus", systemImage: "trash")
                        }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 20)
        .padding(.horizontal, 20)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: Layout.tabBlock)
        }
    }

    private func row(_ track: Track) -> some View {
        let isSelected = library.selectedTrackID == track.id
        let isPlaying = isSelected && audio.isPlaying

        return Button {
            Haptics.tap()
            recorder.selectTrack(track, toggleIfSame: true)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: isSelected
                                    ? [Color.vaudPurple, Color.vaudPurpleDeep]
                                    : [Color.vaudPurple.opacity(0.35), Color.vaudPurpleDeep.opacity(0.26)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: isPlaying ? "waveform" : "music.note")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 46, height: 46)

                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.vaud(14, .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(track.subtitle)
                        .font(.vaud(11))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Image(systemName: isPlaying ? "pause.circle.fill" : (isSelected ? "checkmark.circle.fill" : "play.circle"))
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(isSelected ? Color.vaudPurple : Color.white.opacity(0.4))
            }
            .padding(.horizontal, 12)
            .frame(height: 68)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white.opacity(isSelected ? 0.08 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.vaudPurple.opacity(0.5) : Color.white.opacity(0.06),
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .contextMenu {
            Button {
                recorder.selectTrack(track)
            } label: {
                Label("Putar", systemImage: "play.fill")
            }
            Button(role: .destructive) {
                delete(track)
            } label: {
                Label("Hapus", systemImage: "trash")
            }
        }
        .accessibilityIdentifier("track-row")
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.vaudPurple.opacity(0.14))
                    .frame(width: 92, height: 92)
                Image(systemName: "music.note.list")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Color.vaudPurple)
            }
            Text("Belum ada soundtrack")
                .font(.vaud(18, .bold))
                .foregroundStyle(.white)
            Text("Impor lagu dari Files atau Music Library. Visualizer akan mengikuti file yang kamu pilih.")
                .font(.vaud(13))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
            VStack(spacing: 10) {
                VAUDButton(title: "Impor dari Files", icon: "folder", kind: .primary, height: 50, identifier: "empty-import-files") {
                    showFilePicker = true
                }
                VAUDButton(title: "Music Library", icon: "music.note", kind: .glass, height: 50, identifier: "empty-import-music") {
                    showMusicPicker = true
                }
            }
            .frame(maxWidth: 260)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 30)
    }

    // MARK: - Import / delete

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

    private func delete(_ track: Track) {
        let wasSelected = library.selectedTrackID == track.id
        if audio.loadedURL == library.trackURL(for: track) {
            audio.unload()
        }
        library.removeTrack(track)
        if wasSelected {
            recorder.syncSelection()
        }
        Haptics.notify(.success)
    }
}
