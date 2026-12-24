import SwiftUI

enum AppTab: Int, CaseIterable, Identifiable {
    case home
    case gallery
    case sort
    case folders
    case settings

    var id: Int { rawValue }

    /// SF Symbol shown when the tab is inactive (single colour, grey).
    var icon: String {
        switch self {
        case .home: return "house"
        case .gallery: return "photo.on.rectangle"
        case .sort: return "arrow.up.arrow.down"
        case .folders: return "folder"
        case .settings: return "gearshape"
        }
    }

    /// SF Symbol shown when the tab is active (single colour, purple).
    var activeIcon: String {
        switch self {
        case .home: return "house.fill"
        case .gallery: return "photo.fill.on.rectangle.fill"
        case .sort: return "arrow.up.arrow.down"
        case .folders: return "folder.fill"
        case .settings: return "gearshape.fill"
        }
    }

    /// Icon-only in the UI — these names are only used by VoiceOver and UI tests.
    var title: String {
        switch self {
        case .home: return "Home"
        case .gallery: return "Gallery"
        case .sort: return "Sort"
        case .folders: return "Folders"
        case .settings: return "Settings"
        }
    }

    var accessibilityID: String { "tab-\(title.lowercased())" }
}

/// Floating liquid-glass bar with five icon-only tabs.
struct TabBar: View {
    @Binding var selection: AppTab
    var isDisabled: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                tabButton(tab)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: Layout.tabBarHeight)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Color.black.opacity(0.28)))
        )
        .overlay(
            Capsule().strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.24), Color.white.opacity(0.04)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
        )
        .shadow(color: Color.black.opacity(0.55), radius: 22, x: 0, y: 10)
        .opacity(isDisabled ? 0.35 : 1)
        .allowsHitTesting(!isDisabled)
        .animation(.easeInOut(duration: 0.2), value: isDisabled)
    }

    private func tabButton(_ tab: AppTab) -> some View {
        let isSelected = selection == tab
        return Button {
            guard !isDisabled, selection != tab else { return }
            Haptics.tap()
            withAnimation(.easeInOut(duration: 0.2)) {
                selection = tab
            }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: isSelected ? tab.activeIcon : tab.icon)
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 34)
                    .foregroundStyle(isSelected ? Color.vaudPurple : Color.white.opacity(0.42))
                Circle()
                    .fill(Color.vaudPurple)
                    .frame(width: 4, height: 4)
                    .opacity(isSelected ? 1 : 0)
                    .shadow(color: Color.vaudPurple.opacity(0.8), radius: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(tab.accessibilityID)
        .accessibilityLabel(tab.title)
    }
}
