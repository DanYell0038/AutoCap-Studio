# AutoCap Studio

Open-source, privacy-first video captioning and quick-edit studio for **Windows** and **Android**. Built with Flutter (Dart 3), `media_kit`, `ffmpeg_kit_extended_flutter`, and 100% offline `sherpa_onnx` speech recognition.

---

## Key Features

- **Multi-Clip Timeline & Speed Control:** Import multiple clips, drag-to-reorder, trim start/end points, and set global video playback speed (`0.5x–2.0x`) with pitch-preserved audio (`atempo`) and independent video audio volume/mute.
- **Independent 1.0x Background Music Mixing:** Import full-length MP3/WAV/M4A tracks (never truncated), scrub start offset anywhere across the song to align beat drops, and mix independently at strict `1.0x` speed regardless of video speed.
- **100% Offline Speech-to-Text (`sherpa_onnx`) + Optional Gemini BYOK:**
  - Default mode runs **Silero VAD** + quantized **NeMo Parakeet 110M English (int8)** inside a background Dart `Isolate` on 16 kHz mono speech extracted strictly from trimmed video clips (never background music).
  - Resumable in-app **Model Manager** downloads verified official `k2-fsa/sherpa-onnx` models into `getApplicationSupportDirectory()` with real SHA-256 verification, pause/resume, storage usage readout, and delete.
  - Optional **Cloud Mode (BYOK)** lets you store your own Gemini API key via `flutter_secure_storage` for loud or music-heavy clips.
- **Strict Single-Line "Come & Go" Caption Engine:**
  - Deterministic `CaptionSanitizer` enforces chronological order, zero timestamp overlap (`cue[i].end <= cue[i+1].start`), silence-gap splitting, instant `1 / 2 / 3` words-per-line re-chunking, speed-sync alignment, and at most ONE cue visible at any timestamp.
  - **6 Trending Styles** with preview ↔ burned-in `.ass` parity using bundled OFL fonts (`Inter`, `Poppins`, `Anton`): `Viral Pop`, `Aesthetic`, `Neon Glow`, `Sticker Box`, `Chromatic`, and `Editorial`.
  - Direct canvas vertical Y-drag with `50%` center and `78%` safe-zone magnetic snap guides, custom HSV/hex color picker, inline word & timestamp editor with undo/redo, and one-click `.SRT` / `.ASS` export.
- **Multi-Box Watermark Remover:** Draggable and 4-corner resizable normalized (`0.0–1.0`) boxes mapped cleanly across letterboxed viewports, corner presets, and 3 native FFmpeg modes: **Smart Delogo** (`delogo` with edge clamping), **Smooth Blur Patch** (`crop` + `boxblur` + `overlay`), and **Clean Edge Zoom** (`0%–20%`).
- **Single-Pass High-Quality Export:** Compiles clip normalization, concatenation, speed scaling, independent `1.0x` music mix, watermark removal, and `.ass` burn-in into ONE FFmpeg `filter_complex` pass (`yuv420p`, `+faststart`) with automatic hardware encoder detection (`h264_nvenc` / `h264_qsv` / `h264_amf` / `h264_mediacodec`) and silent runtime fallback to `libx264 -crf 18 -preset fast`.
- **Studio Obsidian Adaptive UI:**
  - **Windows (`>= 900px`):** 3-pane pro workstation with multi-track timeline (`V1`, `CC`, `A1`) and keyboard shortcuts (`Space`, `←`/`→`, `Shift+←`/`→`, `Ctrl+Z`, `Ctrl+Y`, `Ctrl+E`).
  - **Android (`< 900px`):** Fixed interactive video stage, compact scrub bar + mini clip strip, scrollable tool sheet, and floating dark bottom navigation with haptic feedback.

---

## Screenshots

> Add desktop (`1440×900`) and Android (`1080×2400`) screenshots in `docs/screenshots/` and reference them here.

---

## Architecture

Feature-first Clean Architecture with `flutter_riverpod` immutable state and a bounded coalescing `HistoryStack<T>` for caption and watermark undo/redo:

```text
lib/
├── core/
│   ├── theme/          # Studio Obsidian palette, Inter + JetBrains Mono typography, M3 theme
│   ├── utils/          # HistoryStack, NormalizedRect, VideoViewportMapper, timecode
│   └── widgets/        # Hairlines, section headers, studio icon buttons, empty states
└── features/
    ├── project/        # Clips, music, timeline math, media_kit dual-player sync, adaptive shell
    ├── media_engine/   # MediaEngine abstraction, FFmpegKitExtended FFI + Windows ffmpeg.exe fallback
    ├── transcription/  # Model Manager, audio extractor, sherpa_onnx isolate, BPE merger, Gemini BYOK
    ├── captions/       # CaptionSanitizer, CaptionStyleSpec, 6-style CaptionOverlay, ASS/SRT export
    ├── watermark/      # Interactive multi-box canvas handles, corner presets, 3 removal modes
    └── export/         # Single-pass FfmpegCommandBuilder, font staging, HW fallback, native saving
```

---

## Offline Model Info

No `.onnx` weights are committed to this repository. On first offline transcription click, AutoCap Studio prompts to download verified models from the official `k2-fsa/sherpa-onnx` GitHub release (`asr-models`, ~100.1 MB total):

- `silero_vad.onnx` (~0.6 MB, SHA-256 verified)
- `sherpa-onnx-nemo-parakeet_tdt_ctc_110m-en-36000-int8.tar.bz2` (~99.5 MB, SHA-256 verified)

Models are stored locally inside `getApplicationSupportDirectory()/models/` and can be paused, resumed, or deleted at any time from **Settings → Offline Model Storage**.

---

## Build Instructions

### Prerequisites
- Flutter SDK `>= 3.47.0` (tested on `3.50.4`, Dart `3.14.4`)
- **Windows:** Visual Studio 2022 (or Build Tools 2022) with *Desktop development with C++*
- **Android:** Android SDK (`minSdk 26`, `targetSdk 36`), NDK `28.2.13676358`, JDK 17+

### Run & Verify
```bash
flutter pub get
flutter analyze
flutter test
```

### Build Windows Release
```bash
flutter build windows --release
# Package complete Release/ folder (exe + data/ + all DLLs) + SHA256SUMS.txt:
./scripts/package_windows_release.ps1
# Output: dist/AutoCapStudio-Windows-x64.zip & dist/SHA256SUMS.txt
```

### Build Android Release APK
Provide signing credentials via gitignored `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) or environment variables (`AUTOCAP_KEYSTORE_PATH`, `AUTOCAP_KEYSTORE_PASSWORD`, `AUTOCAP_KEY_ALIAS`, `AUTOCAP_KEY_PASSWORD`), then run:
```bash
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk
```

---

## Security & Privacy

- All video editing, caption rendering, and default transcription (`sherpa-onnx`) run 100% locally.
- Cleartext HTTP is disabled (`usesCleartextTraffic="false"`). Network access is used strictly over HTTPS for user-initiated offline model downloads (with mandatory SHA-256 verification) and optional Gemini BYOK cloud transcription.
- See [SECURITY.md](SECURITY.md) for vulnerability reporting and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for full attributions.

---

## License

AutoCap Studio bundles GPL builds of FFmpeg (`libx264` + `libass`) via `ffmpeg_kit_extended_flutter` (`type: "video", gpl: true`) and is licensed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE). Bundled fonts (`Inter`, `JetBrains Mono`, `Poppins`, `Anton`) are licensed under the SIL Open Font License 1.1 (`assets/fonts/licenses/`).
