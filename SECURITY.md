# Security Policy

## Supported Versions

Security fixes are provided for the latest release line on the `main` branch:

| Version | Supported |
| ------- | --------- |
| `0.1.x` | Yes       |
| `< 0.1` | No        |

## Reporting a Vulnerability

Please **do not** report security vulnerabilities through public GitHub issues.

Instead, report vulnerabilities confidentially using **GitHub Private Vulnerability Reporting**:

1. Navigate to the repository's **Security** tab on GitHub.
2. Click **Advisories** → **Report a vulnerability**.
3. Include as much detail as possible:
   - Affected platform (**Windows** / **Android**) and app version
   - Step-by-step reproduction steps or a minimal proof-of-concept media/subtitle file
   - Impact assessment and any suggested mitigation

### Response Timeline

- **Acknowledgement:** Within 72 hours of submission.
- **Triage & Assessment:** Within 7 days.
- **Fix & Coordinated Disclosure:** We aim to release patches for critical/high issues promptly and credit reporters (unless anonymity is requested).

## Security & Privacy Architecture

- **Offline-First Processing:** Video editing, watermark removal, caption rendering, and default speech recognition (`sherpa-onnx`) run 100% locally on your device.
- **Network Usage (HTTPS-Only):**
  - Cleartext HTTP traffic is disabled (`usesCleartextTraffic="false"` and Android `network_security_config.xml`).
  - Network access is only triggered by two explicit user actions:
    1. **Offline Model Download:** Fetches official `k2-fsa/sherpa-onnx` models over HTTPS with mandatory **SHA-256 checksum verification** and Zip-Slip archive extraction protection.
    2. **Optional Cloud Mode (Gemini BYOK):** Sends extracted speech audio over HTTPS to Google's Gemini API using the user's own API key stored in OS-encrypted secure storage (`flutter_secure_storage`).
- **Process & FFmpeg Hardening:**
  - All FFmpeg/FFprobe executions use `runInShell: false`, explicit argument lists (`List<String>`), `-nostdin`, and `-protocol_whitelist file,pipe`.
  - Bundled Windows binaries are resolved strictly inside the application executable directory (never CWD/PATH) to prevent DLL/binary hijacking.
  - All user captions and filter paths are sanitized and escaped before entering FFmpeg filtergraphs or `libass`.
