import SwiftUI

/// Microphone options opened from the camera screen: manual on/off, audio source, noise
/// suppression.
struct MicSettingsSheet: View {
    @EnvironmentObject private var mic: MicInputController
    @Environment(\.dismiss) private var dismiss

    @State private var suppressionOn = true
    @State private var level: NoiseSuppression = .voice

    var body: some View {
        ZStack {
            ScreenBackground().ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    activationCard

                    Text("SUMBER AUDIO")
                        .font(.vaud(11, .bold))
                        .tracking(1.4)
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.leading, 4)

                    VStack(spacing: 0) {
                        ForEach(Array(MicSource.allCases.enumerated()), id: \.element.id) { index, source in
                            sourceRow(source)
                            if index < MicSource.allCases.count - 1 {
                                Divider()
                                    .overlay(Color.white.opacity(0.08))
                                    .padding(.horizontal, 14)
                            }
                        }
                    }
                    .glass(22)

                    suppressionCard

                    Text("iOS tidak menyediakan pemilih mic fisik per kapsul. Mode Mic depan / Mic belakang memakai mic bawaan perangkat; Stereo lebar meminta dua kanal masukan. Pengaturan sistem iOS tidak diubah.")
                        .font(.vaud(11))
                        .foregroundStyle(.white.opacity(0.42))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)

                    VAUDButton(title: "Selesai", icon: "checkmark", kind: .primary, identifier: "mic-sheet-done") {
                        dismiss()
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 20)
                .padding(.top, 26)
                .padding(.bottom, 30)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .onAppear { syncFromModel() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Mikrofon")
                    .font(.vaud(24, .bold))
                    .foregroundStyle(.white)
                Text("Suara mic direkam sebagai track tambahan di samping soundtrack — bisa dinyalakan kapan saja, tidak wajib saat merekam.")
                    .font(.vaud(12))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button {
                Haptics.tap()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Tutup")
        }
    }

    private var activationCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(mic.isEnabled ? Color.vaudPurple.opacity(0.22) : Color.white.opacity(0.06))
                Image(systemName: mic.isEnabled ? "mic.fill" : "mic.slash.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(mic.isEnabled ? Color.vaudPurple : Color.white.opacity(0.65))
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text("Mikrofon aktif")
                    .font(.vaud(15, .semibold))
                    .foregroundStyle(.white)
                Text(activationDetail)
                    .font(.vaud(11))
                    .foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            Toggle("", isOn: Binding(get: { mic.isEnabled }, set: { mic.setEnabled($0); Haptics.tap() }))
                .labelsHidden()
                .tint(.vaudPurple)
                .accessibilityIdentifier("mic-enabled-switch")
                .accessibilityLabel("Mikrofon aktif")
        }
        .padding(14)
        .glass(22)
    }

    private var activationDetail: String {
        if let error = mic.lastError { return error }
        if mic.isEnabled { return mic.isCapturing ? "Sedang merekam masukan mic." : "Siap — masukan tampil di meter kamera." }
        return "Nonaktif — hanya soundtrack yang terekam."
    }

    private func sourceRow(_ source: MicSource) -> some View {
        let selected = mic.source == source
        return Button {
            Haptics.tap()
            mic.source = source
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.title)
                        .font(.vaud(14, .semibold))
                        .foregroundStyle(.white)
                    Text(source.detail)
                        .font(.vaud(11))
                        .foregroundStyle(.white.opacity(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(selected ? Color.vaudPurple : Color.white.opacity(0.3))
                    .padding(.top, 2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mic-source-\(source.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var suppressionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Noise suppression")
                        .font(.vaud(14, .semibold))
                        .foregroundStyle(.white)
                    Text(suppressionDetail)
                        .font(.vaud(11))
                        .foregroundStyle(.white.opacity(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Toggle("", isOn: $suppressionOn)
                    .labelsHidden()
                    .tint(.vaudPurple)
                    .accessibilityIdentifier("noise-suppression-switch")
                    .accessibilityLabel("Noise suppression")
            }

            if suppressionOn {
                Picker("Level", selection: $level) {
                    Text(NoiseSuppression.voice.title).tag(NoiseSuppression.voice)
                    Text(NoiseSuppression.high.title).tag(NoiseSuppression.high)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("noise-suppression-level")
            }
        }
        .padding(14)
        .glass(22)
        .onChange(of: suppressionOn) { on in
            Haptics.tap()
            mic.noiseSuppression = on ? level : .off
        }
        .onChange(of: level) { newLevel in
            Haptics.tap()
            if suppressionOn { mic.noiseSuppression = newLevel }
        }
    }

    private var suppressionDetail: String {
        switch mic.noiseSuppression {
        case .off: return "Suara mic apa adanya."
        case .voice: return "Voice processing iOS: kurangi bising sekitar + echo."
        case .high: return "Voice processing + gate offline di track mic."
        }
    }

    private func syncFromModel() {
        switch mic.noiseSuppression {
        case .off:
            suppressionOn = false
            level = .voice
        case .voice:
            suppressionOn = true
            level = .voice
        case .high:
            suppressionOn = true
            level = .high
        }
    }
}
