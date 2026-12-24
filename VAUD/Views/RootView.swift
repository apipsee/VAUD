import SwiftUI
import Combine
import UIKit

struct RootView: View {
    @StateObject private var recorder = Recorder()
    @State private var tab: AppTab = .home

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()

            ZStack {
                content
                    .id(tab)
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.22), value: tab)

            TabBar(selection: $tab, isDisabled: recorder.isRecording)
                .padding(.horizontal, 24)
                .padding(.bottom, Layout.tabBarBottomPadding)
        }
        .environmentObject(recorder)
        .environmentObject(recorder.library)
        .environmentObject(recorder.audio)
        .environmentObject(recorder.camera)
        .preferredColorScheme(.dark)
        .fullScreenCover(item: $recorder.result) { result in
            ResultOverlay(result: result)
                .environmentObject(recorder.library)
                .environmentObject(recorder)
                .environmentObject(recorder.audio)
        }
        .alert(
            recorder.alert?.title ?? "",
            isPresented: Binding(
                get: { recorder.alert != nil },
                set: { newValue in
                    if !newValue { recorder.alert = nil }
                }
            ),
            presenting: recorder.alert
        ) { alert in
            if alert.showSettings {
                Button("Buka Pengaturan") { openSettings() }
            }
            Button("Tutup", role: .cancel) { }
        } message: { alert in
            Text(alert.message)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            recorder.camera.prepare()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            recorder.handleBackground()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .home:
            HomeView()
        case .gallery:
            GalleryView(goToRecorder: { selectTab(.home) })
        case .sort:
            SortView()
        case .folders:
            FoldersView(goToRecorder: { selectTab(.home) })
        case .settings:
            SettingsView()
        }
    }

    private func selectTab(_ newTab: AppTab) {
        guard !recorder.isRecording else { return }
        Haptics.tap()
        withAnimation(.easeInOut(duration: 0.2)) {
            tab = newTab
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}
