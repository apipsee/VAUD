import SwiftUI

/// Glass panel under the camera: soundtrack title, play/pause and the live FFT bars.
struct VisualizerPanel: View {
    @EnvironmentObject private var recorder: Recorder
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var audio: AudioEngine
    @EnvironmentObject private var camera: CameraController

    let onSelectTrack: () -> Void

    var body: some View {
        Group {
            if let track = library.selectedTrack {
                trackPanel(track)
            } else {
                emptyPanel
            }
        }
        .frame(height: Layout.visualizerHeight)
        .glass(26)
    }

    // MARK: - With soundtrack

    private func trackPanel(_ track: Track) -> some View {
        HStack(spacing: 12) {
            Button {
                Haptics.tap()
                recorder.togglePlayback()
            } label: {
                ZStack {
                    Circle().fill(Color.vaudPurple.opacity(0.20))
                    Circle().strokeBorder(Color.vaudPurple.opacity(0.55), lineWidth: 1)
                    Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.vaudPurple)
                        .offset(x: audio.isPlaying ? 0 : 1)
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(recorder.isRecording)
            .opacity(recorder.isRecording ? 0.4 : 1)
            .accessibilityIdentifier("visualizer-play")
            .accessibilityLabel(audio.isPlaying ? "Jeda" : "Putar")

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(track.title)
                        .font(.vaud(13, .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let artist = track.artist, !artist.isEmpty {
                        Text("· \(artist)")
                            .font(.vaud(12))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(timeLabel)
                        .font(.vaudMono(11))
                        .foregroundStyle(.white.opacity(0.55))
                        .fixedSize()
                        .accessibilityIdentifier("visualizer-time")
                }
                // The bars stretch on the ultra-wide lens and tighten on the tele lens.
                VisualizerBars(bars: audio.bars, isActive: audio.isPlaying, spread: camera.mode.visualizerScale)
                    .frame(height: 30)
                    .animation(.easeOut(duration: 0.25), value: camera.mode)
            }
        }
        .padding(.horizontal, 12)
    }

    private var timeLabel: String {
        if audio.isPlaying || audio.currentTime > 0.05 {
            return "\(formatTime(audio.currentTime)) / \(formatTime(audio.duration))"
        }
        return formatTime(audio.duration)
    }

    // MARK: - Empty state

    private var emptyPanel: some View {
        Button {
            Haptics.tap()
            onSelectTrack()
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color.vaudPurple.opacity(0.18))
                    Circle().strokeBorder(Color.vaudPurple.opacity(0.50), lineWidth: 1)
                    Image(systemName: "music.note")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.vaudPurple)
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Pilih soundtrack")
                        .font(.vaud(14, .semibold))
                        .foregroundStyle(.white)
                    Text("Ketuk untuk impor dari Files atau Music")
                        .font(.vaud(11))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.35))
            }
            .padding(.horizontal, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("visualizer-empty")
    }
}

/// Canvas-drawn bars. Live values come from the FFT; idle shows a slow breathing wave.
struct VisualizerBars: View {
    let bars: [Float]
    let isActive: Bool
    /// Camera field-of-view factor: < 1 spreads the bars wider (ultra-wide), > 1 tightens them (tele).
    var spread: Float = 1

    var body: some View {
        Group {
            if isActive {
                Canvas { context, size in
                    draw(context: &context, size: size, values: bars, opacity: 1)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    Canvas { context, size in
                        let time = timeline.date.timeIntervalSinceReferenceDate
                        draw(context: &context, size: size, values: idleValues(at: time), opacity: 0.75)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func idleValues(at time: TimeInterval) -> [Float] {
        let count = max(1, bars.count)
        var values = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let x = Double(index) / Double(max(1, count - 1))
            let wave = 0.5 + 0.5 * sin(time * 2.2 + x * .pi * 3.0)
            let envelope = 0.35 + 0.65 * sin(x * .pi)
            values[index] = Float(0.10 + 0.16 * wave * envelope)
        }
        return values
    }

    /// Re-maps the 32 bands so the spectrum widens on ultra-wide (spread < 1) and narrows on tele.
    private func reTuned(_ source: [Float]) -> [Float] {
        let factor = Double(spread)
        guard source.count > 2, abs(factor - 1) > 0.001 else { return source }
        let n = source.count
        return (0..<n).map { index in
            let t = Double(index) / Double(n - 1)
            let u = 0.5 + (t - 0.5) / factor
            guard u >= 0, u <= 1 else { return 0 }
            let position = u * Double(n - 1)
            let low = Int(position.rounded(.down))
            let high = min(n - 1, low + 1)
            let fraction = Float(position - Double(low))
            return source[low] * (1 - fraction) + source[high] * fraction
        }
    }

    private func draw(context: inout GraphicsContext, size: CGSize, values: [Float], opacity: Double) {
        let shaped = reTuned(values)
        let count = shaped.count
        guard count > 0, size.width > 0 else { return }
        let spacing: CGFloat = 3
        let barWidth = max(2, (size.width - spacing * CGFloat(count - 1)) / CGFloat(count))
        let middle = size.height / 2
        let gradient = Gradient(colors: [
            Color.vaudPurple.opacity(opacity),
            Color.vaudPurpleSoft.opacity(opacity)
        ])

        for (index, value) in shaped.enumerated() {
            let amplitude = CGFloat(min(1, max(0, value)))
            let height = max(barWidth, amplitude * size.height)
            let x = CGFloat(index) * (barWidth + spacing)
            let rect = CGRect(x: x, y: middle - height / 2, width: barWidth, height: height)
            let path = Path(roundedRect: rect, cornerRadius: barWidth / 2)
            context.fill(
                path,
                with: .linearGradient(
                    gradient,
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
        }
    }
}
