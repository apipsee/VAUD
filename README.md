# VAUD — Audio · Video · Sync

Aplikasi iPhone untuk merekam video selfie sambil memutar soundtrack pilihanmu, lengkap dengan
visualizer FFT real-time dan ekspor MP4 9:16.

Palet: **Purple `#A855F7`** · **Black `#000000`** · **White `#FFFFFF`** — navigasi ikon-only dengan
liquid glass tipis.

## Fitur

| Fitur | Status |
| --- | --- |
| Pratinjau kamera selfie real-time (kamera depan) | ✅ |
| Impor audio dari **Files** (Music, iCloud Drive, On My iPhone) | ✅ |
| Impor dari **Music Library** perangkat (lagu non-DRM yang sudah diunduh) | ✅ |
| Visualizer **FFT** mengikuti audio file yang diputar (bukan mikrofon) | ✅ |
| Rekam video sambil soundtrack diputar bersamaan | ✅ |
| Export **MP4 9:16** (1080p, H.264 + AAC) | ✅ |
| Preview 3 detik → Bagikan (TikTok / IG / sheet sistem) atau Rekam lagi | ✅ |
| Simpan ke Fotos | ✅ |
| Galeri rekaman, folder Good / Junk, urutan soundtrack, pengaturan | ✅ |

### Bottom nav (5 ikon, tanpa label teks)

| Ikon | Tab | Isi |
| --- | --- | --- |
| 🏠 | **Home** | Perekam: kamera ±70% layar, tombol audio kiri atas, visualizer, tombol record |
| 📸 | **Gallery** | Grid rekaman 9:16 (thumbnail, durasi, badge folder) → detail, bagikan, simpan, hapus |
| ⏳ | **Sort** | Library soundtrack + opsi urutan: Terbaru / Judul / Durasi |
| 📁 | **Folders** | Folder **Good** dan **Junk** + daftar "Belum dirapikan" dengan tombol cepat |
| ⚙️ | **Settings** | Tentang VAUD, cara pakai, penyimpanan, status izin, tautan |

Icon specification: single color — ungu (`#A855F7`) saat aktif, abu-abu saat non-aktif. Semua
touch target ≥ 44 pt. Transisi: fade sederhana + perubahan opacity saat tap.

## User flow (6 langkah)

1. Buka VAUD → pratinjau kamera selfie.
2. Tap ikon audio (kiri atas kamera) → pilih **Files** / **Music Library**.
3. Visualizer FFT aktif mengikuti audio file yang diputar.
4. Tap tombol **Record** → video merekam dan soundtrack diputar bersamaan.
5. Stop → preview 3 detik → **Bagikan ke TikTok / IG** atau **Rekam lagi**.
6. Hasil juga tersimpan di tab **Gallery** dan bisa dirapikan ke **Good / Junk**.

## Catatan teknis

- **Native Swift / SwiftUI + AVFoundation** (bukan React Native + Expo). Alasan: `expo-av` tidak bisa
  melakukan FFT dari file yang diputar atau mux audio ke video di Expo Go. Stack yang dipakai:
  - `AVCaptureSession` + `AVCaptureMovieFileOutput` → rekam video kamera depan (tanpa mikrofon).
  - `AVAudioEngine` + `AVAudioPlayerNode` + tap di `mainMixerNode` → playback file + FFT real-time.
  - `Accelerate` (`vDSP_fft_zrip`) → 32 bar log-spaced (45 Hz – 15 kHz), fast attack + exponential release.
  - `AVMutableComposition` + `AVAssetExportSession` → MP4 9:16 (preset 1920×1080 / 1280×720).
  - `AVPlayerLooper` → preview video hasil rekaman.
- Audio yang direkam **hanya dari file soundtrack** (tidak ada input mikrofon di capture session),
  sehingga tidak perlu izin mikrofon.
- Semua proses berjalan di perangkat. Tidak ada server, akun, atau iklan.
- Target: iOS 16+, iPhone (portrait only), dioptimalkan untuk iPhone 11 Pro (375×812).

## Struktur proyek

```
VAUD/
├── project.yml                  # XcodeGen: app + unit test + UI test + scheme
├── Info.plist                   # izin kamera, Music, Fotos (add-only), launch screen
├── VAUD/
│   ├── VAUDApp.swift
│   ├── Theme.swift              # palet, layout, glass modifier, format helpers, haptics
│   ├── Models.swift             # Track, Take, TakeFolder, TakeResult, alerts
│   ├── Recorder.swift           # orkestrasi record → mux → preview
│   ├── Components.swift         # tombol glass, toast, pickers (Files, Music), share sheet
│   ├── Audio/
│   │   ├── AudioEngine.swift    # playback + mixer tap → bars
│   │   └── SpectrumAnalyzer.swift
│   ├── Camera/
│   │   ├── CameraController.swift
│   │   └── CameraPreviewView.swift
│   ├── Stores/
│   │   └── LibraryStore.swift   # tracks.json + takes.json + file di Documents/
│   ├── Video/
│   │   ├── VideoExporter.swift  # mux + export MP4
│   │   ├── ThumbnailLoader.swift
│   │   ├── LoopingPlayerView.swift
│   │   └── PhotoLibrarySaver.swift
│   └── Views/                   # RootView, TabBar, HomeView, VisualizerPanel,
│                                # RecordButton, ResultOverlay, GalleryView,
│                                # TakeDetailView, SortView, FoldersView, SettingsView
├── VAUDTests/                   # unit test: FFT, exporter (mux), store
├── VAUDUITests/                 # UI smoke test + screenshot tiap tab
├── scripts/make_icon.py         # generator ikon 1024×1024
└── .github/workflows/ios.yml    # build IPA unsigned + unit/UI test di simulator
```

## Build lokal

Butuh macOS + Xcode 16 + [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
xcodegen generate
xcodebuild -project VAUD.xcodeproj -scheme VAUD \
  -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Package IPA unsigned:

```bash
mkdir -p build/Payload && cp -R build/DerivedData/Build/Products/Release-iphoneos/VAUD.app build/Payload/
cd build && zip -r VAUD-unsigned.ipa Payload
```

Test di simulator:

```bash
xcodebuild test -project VAUD.xcodeproj -scheme VAUD \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=latest'
```

## CI (GitHub Actions)

Workflow `.github/workflows/ios.yml` jalan di `macos-15-intel`:

1. **Build unsigned IPA** → artifact `VAUD-unsigned` berisi `VAUD-unsigned.ipa`.
2. **Unit + UI tests** → `VAUDTests` (FFT, mux/export, store) dan `VAUDUITests` (smoke test 5 tab + menu
   sumber audio), screenshot tiap tab diekspor ke artifact `VAUD-test-artifacts`.

## Rilis

IPA unsigned diunggah ke tab **Releases** (mis. `v1.0.0`). Untuk memasang di iPhone fisik, gunakan
Sideloadly / AltStore / Xcode (re-sign dengan Apple ID sendiri) karena build ini tidak ditandatangani.

## Versi 2 (setelah ini)

- Lirik overlay
- Multi-track audio
- Advanced editing tools
