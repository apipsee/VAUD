import SwiftUI
import AVFoundation

/// Loops the exported take (with its soundtrack) inside the result overlay and the detail sheet.
struct LoopingPlayerView: UIViewRepresentable {
    let url: URL
    var muted: Bool = false

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspectFill
        context.coordinator.attach(url: url, muted: muted, to: view)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        context.coordinator.setMuted(muted)
    }

    static func dismantleUIView(_ uiView: PlayerContainerView, coordinator: Coordinator) {
        coordinator.teardown()
        uiView.playerLayer.player = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class PlayerContainerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }

        var playerLayer: AVPlayerLayer {
            layer as! AVPlayerLayer
        }
    }

    final class Coordinator {
        private var player: AVQueuePlayer?
        private var looper: AVPlayerLooper?

        func attach(url: URL, muted: Bool, to view: PlayerContainerView) {
            let item = AVPlayerItem(url: url)
            let queue = AVQueuePlayer()
            queue.isMuted = muted
            let looper = AVPlayerLooper(player: queue, templateItem: item)

            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .moviePlayback, options: [])
            try? session.setActive(true)

            view.playerLayer.player = queue
            queue.play()

            self.player = queue
            self.looper = looper
        }

        func setMuted(_ muted: Bool) {
            player?.isMuted = muted
        }

        func teardown() {
            player?.pause()
            looper?.disableLooping()
            player?.removeAllItems()
            player = nil
            looper = nil
        }
    }
}
