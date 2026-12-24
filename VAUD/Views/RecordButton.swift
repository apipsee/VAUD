import SwiftUI

/// Big record button: idle (white disc + purple core), recording (stop square + progress ring),
/// processing (spinner).
struct RecordButton: View {
    let isRecording: Bool
    let isProcessing: Bool
    let progress: Double
    let isReady: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(.ultraThinMaterial)
                Circle().fill(Color.white.opacity(0.04))
                Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1)

                if isRecording {
                    Circle()
                        .trim(from: 0, to: CGFloat(min(1, max(0, progress))))
                        .stroke(Color.vaudPurple, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(4)
                }

                if isProcessing {
                    ProgressView().tint(.white)
                } else if isRecording {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white)
                        .frame(width: 26, height: 26)
                } else {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 54, height: 54)
                    Circle()
                        .fill(Color.vaudPurple)
                        .frame(width: 22, height: 22)
                        .shadow(color: Color.vaudPurple.opacity(0.9), radius: 8)
                }
            }
            .frame(width: Layout.recordSize, height: Layout.recordSize)
            .opacity(isReady || isRecording || isProcessing ? 1 : 0.55)
            .shadow(
                color: isRecording ? Color.vaudPurple.opacity(0.45) : Color.black.opacity(0.45),
                radius: isRecording ? 24 : 14,
                x: 0,
                y: 6
            )
            .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("record-button")
        .accessibilityLabel(isRecording ? "Berhenti merekam" : "Mulai merekam")
    }
}
