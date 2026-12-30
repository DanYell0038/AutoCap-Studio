# Third-Party Notices & Attributions

AutoCap Studio is licensed under the **GNU General Public License v3.0 (GPL-3.0)** (see [LICENSE](LICENSE)) and incorporates or relies on the following open-source projects, libraries, models, and fonts.

---

## Core Frameworks & Native Engines

### Flutter & Dart SDK
- **Project:** https://flutter.dev / https://dart.dev
- **License:** BSD 3-Clause License
- **Copyright:** Copyright 2014 The Flutter Authors / Google LLC.

### FFmpeg (`ffmpeg_kit_extended_flutter`, `libx264`, `libass`)
- **FFmpeg Project:** https://ffmpeg.org
- **Wrapper:** `ffmpeg_kit_extended_flutter` (GPL video bundle: `type: "video"`, `gpl: true`)
- **License:** GNU General Public License v3.0 (GPL-3.0) / LGPL v2.1+ (GPL-3.0 governs the combined distribution due to `libx264`).
- **Notes:** FFmpeg is a trademark of Fabrice Bellard. Full GPL-3.0 license text is included in [LICENSE](LICENSE).

### sherpa-onnx & Pretrained Offline Speech Models
- **Project:** https://github.com/k2-fsa/sherpa-onnx
- **License:** Apache License 2.0
- **Copyright:** Next-gen Kaldi (`k2-fsa`) contributors.
- **Optional On-Demand Downloaded Models (not bundled in source repo):**
  - **NVIDIA NeMo Parakeet TDT-CTC 110M (English, int8 quantized):** Creative Commons Attribution 4.0 (CC-BY-4.0), packaged by `k2-fsa/sherpa-onnx`.
  - **Silero VAD:** MIT License, Copyright (c) 2020-present Silero Team.

### media_kit (`media_kit`, `media_kit_video`, `media_kit_libs_video`, `libmpv`)
- **Project:** https://github.com/media-kit/media-kit
- **License:** MIT License (Dart packages); `libmpv` under GPL-2.0+ / LGPL-2.1+.

---

## Bundled Fonts (SIL Open Font License 1.1)

All bundled font license texts are shipped verbatim under `assets/fonts/licenses/`:

- **Inter** — SIL Open Font License 1.1 (`assets/fonts/licenses/Inter-OFL.txt`), designed by Rasmus Andersson.
- **Poppins** — SIL Open Font License 1.1 (`assets/fonts/licenses/Poppins-OFL.txt`), designed by Indian Type Foundry.
- **Anton** — SIL Open Font License 1.1 (`assets/fonts/licenses/Anton-OFL.txt`), designed by Vernon Adams.
- **JetBrains Mono** — SIL Open Font License 1.1 (`assets/fonts/licenses/JetBrainsMono-OFL.txt`), Copyright JetBrains s.r.o.

---

## Additional Dart & Flutter Dependencies

- `flutter_riverpod` — MIT License
- `archive` — MIT License
- `collection`, `crypto`, `http`, `path`, `path_provider` — BSD 3-Clause License
- `file_picker` — MIT License
- `flutter_secure_storage` — BSD 3-Clause License
- `gal` — MIT License
- `share_plus` — BSD 3-Clause License
- `material_ui` — MIT / BSD License (see pub.dev package metadata)
