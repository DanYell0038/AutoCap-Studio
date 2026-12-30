# 🎬 AutoCap Studio

Tired of video editors locking basic auto-captions behind monthly subscriptions, adding watermarks to your exports, or uploading your private footage to the cloud?  
AutoCap Studio was built to solve that—a completely free, open-source, 100% offline AI video editor ;)

## 1. WHAT IS IT ❓

- AutoCap Studio is a local AI video editor designed for fast, high-retention content creation without paywalls or cloud dependencies.
- It automatically transcribes speech with millisecond precision, styles captions, removes corner watermarks cleanly, and exports up to 4K directly on your device.
- Built for **Windows (64-bit)** and **Android**.

## 2. WHAT CAN IT DO ✨

- 🎙️ **Millisecond AI Auto-Captions** — Generates accurate, word-level captions completely offline with zero internet connection required.
- 🔥 **6 Viral Caption Styles** — Switch between ready-to-use presets with live preview and crisp bundled typography (`Poppins`, `Inter`, `Anton`, `JetBrainsMono`).
- 🪄 **Smart Clone Watermark Removal** — Cleanly removes corner logos and watermarks without leaving blurry patches behind.
- 🎞️ **1-Pass 4K Export** — Exports smooth, high-resolution video with zero app watermarks and no length or usage limits.
- 🔒 **100% Offline & Private** — Every video, audio track, and subtitle file stays strictly on your own machine.

<!-- Drag and drop your V3 promo video (.mp4) or a screenshot of the editor right here in GitHub's editor -->

## 3. HOW DOES IT WORK ⚙️

- 📱 Built with **Flutter & Dart** for a smooth, responsive interface across Windows and Android.
- 🧠 Powered locally by **sherpa-onnx** for on-device speech recognition and **FFmpeg / libass** for video processing and caption rendering.
- 🛡️ Designed with security in mind—uses strict process isolation, sanitized subtitle parsing, and local-only file handling with zero telemetry.

## 4. HOW TO USE IT 🖱️

- Import any video file from your device.
- Generate AI captions in one click and review or edit the timing and text directly in the editor.
- Choose from the 6 built-in caption styles and customize the look in real time.
- Select any corner watermark area to apply **Smart Clone** removal if needed.
- Choose your output settings and hit **Export** for a clean, watermark-free render.

<!-- Drag and drop a screenshot of the caption editor / export view right here -->

## 5. HOW TO RUN IT 🚀

### Windows
1. 📥 Download `AutoCapStudio-Windows-x64.zip` from the [Releases](https://github.com/DanYell0038/AutoCap-Studio/releases/latest) page.
2. 📂 Extract the **entire** ZIP folder (do not launch the `.exe` from inside the compressed archive).
3. ▶️ Run `autocap_studio.exe`. *(If Windows SmartScreen appears because this open-source build is unsigned, click **More info → Run anyway**.)*
4. ✅ You are ready to edit!

### Android
1. 📥 Download `AutoCapStudio-Android.apk` from the [Releases](https://github.com/DanYell0038/AutoCap-Studio/releases/latest) page.
2. 📲 Install the APK on your device.
3. ✅ Launch **AutoCap Studio** and start editing offline.

*(Optional: Verify any download against `SHA256SUMS.txt` on the Releases page, or build directly from source using `flutter pub get` and `flutter build windows --release` / `flutter build apk --release`.)*

## 6. LICENSE & SECURITY 📄

- Licensed under the **GNU General Public License v3.0 ([LICENSE](LICENSE))** — free to use, study, and share.
- Third-party attributions are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- To report a vulnerability privately, please refer to [SECURITY.md](SECURITY.md).

## 7. NOTE: Work in Progress 🔧

AutoCap Studio is actively maintained—regular bug fixes, performance improvements, and new features are on the way. Feedback and contributions are always welcome!
