import SwiftUI

/// Poster frame for a recorded take (generated once and cached in memory).
struct TakeThumbnail: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.white.opacity(0.06)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "film")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white.opacity(0.25))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .task(id: url) {
            if let cached = ThumbnailLoader.cached(url) {
                image = cached
                return
            }
            image = await ThumbnailLoader.load(url: url)
        }
    }
}

/// 9:16 card used in the gallery grid.
struct TakeCard: View {
    let take: Take
    let url: URL

    var body: some View {
        ZStack {
            TakeThumbnail(url: url)
            LinearGradient(colors: [.clear, Color.black.opacity(0.78)], startPoint: .center, endPoint: .bottom)

            VStack(alignment: .leading, spacing: 3) {
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    if take.isPhoto {
                        Image(systemName: "camera.fill").font(.system(size: 8, weight: .bold))
                        Text("FOTO").font(.vaudMono(11, .semibold))
                    } else {
                        Image(systemName: "play.fill").font(.system(size: 8, weight: .bold))
                        Text(formatTime(take.duration)).font(.vaudMono(11, .semibold))
                    }
                }
                .foregroundStyle(.white.opacity(0.85))
                Text(take.displayTitle)
                    .font(.vaud(12, .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .aspectRatio(9.0 / 16.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            if let badge {
                Image(systemName: badge.name)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(badge.color)
                    .frame(width: 28, height: 28)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                    .padding(8)
            }
        }
    }

    private var badge: (name: String, color: Color)? {
        switch take.folder {
        case .good: return ("checkmark", .vaudPurple)
        case .junk: return ("trash", Color.white.opacity(0.8))
        case .none: return nil
        }
    }
}

/// Gallery tab — every recorded take as a 2-column grid.
struct GalleryView: View {
    @EnvironmentObject private var library: LibraryStore
    let goToRecorder: () -> Void

    @State private var selectedTake: TakeRef?

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if library.takes.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(library.takes) { take in
                            Button {
                                Haptics.tap()
                                selectedTake = TakeRef(id: take.id)
                            } label: {
                                TakeCard(take: take, url: library.takeURL(for: take))
                            }
                            .buttonStyle(PressableButtonStyle())
                            .accessibilityIdentifier("take-\(take.id.uuidString)")
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, Layout.tabBlock + 16)
        }
        .background(ScreenBackground())
        .sheet(item: $selectedTake) { ref in
            TakeDetailView(takeID: ref.id)
                .environmentObject(library)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Galeri")
                .font(.vaud(28, .heavy))
                .foregroundStyle(.white)
            Text("\(library.takes.count) rekaman · \(formatTime(library.totalTakeDuration))")
                .font(.vaud(12, .medium))
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.vaudPurple.opacity(0.14))
                    .frame(width: 92, height: 92)
                Image(systemName: "video.slash")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(Color.vaudPurple)
            }
            Text("Belum ada rekaman")
                .font(.vaud(18, .bold))
                .foregroundStyle(.white)
            Text("Rekam video selfie pertamamu dengan soundtrack pilihan.")
                .font(.vaud(13))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
            VAUDButton(title: "Rekam sekarang", icon: "video.fill", kind: .primary, height: 50, identifier: "gallery-record") {
                goToRecorder()
            }
            .frame(maxWidth: 220)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
        .padding(.horizontal, 24)
    }
}
