import SwiftUI
import Combine
import UIKit

struct RootView: View {
    @StateObject private var recorder = Recorder()
    @State private var tab: AppTab = .home
    @State private var contentOpacity: Double = 1

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(contentOpacity)

            TabBar(selection: tab, isDisabled: recorder.isRecording) { newTab in
                selectTab(newTab)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, Layout.tabBarBottomPadding)
        }
        .environmentObject(recorder)
        .environmentObject(recorder.library)
        .environmentObject(recorder.audio)
        .environmentObject(recorder.camera)
        .environmentObject(recorder.mic)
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

    /// Simple fade: swap the screen instantly, then fade the new content in.
    /// (No `.id()` / `.transition` cross-fade — animating a whole screen swap that contains a
    /// `List` can leave SwiftUI stuck in a layout loop.)
    private func selectTab(_ newTab: AppTab) {
        guard !recorder.isRecording, newTab != tab else { return }
        Haptics.tap()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            tab = newTab
            contentOpacity = 0
        }
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.22)) {
                contentOpacity = 1
            }
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}
