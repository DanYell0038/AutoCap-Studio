import 'package:flutter/foundation.dart';

/// Verified official model artifact entry from `k2-fsa/sherpa-onnx` releases.
@immutable
class ModelArtifactSpec {
  const ModelArtifactSpec({
    required this.name,
    required this.url,
    required this.fileName,
    required this.expectedBytes,
    required this.sha256Hex,
    required this.isTarBz2,
  });

  final String name;
  final String url;
  final String fileName;
  final int expectedBytes;
  final String sha256Hex;
  final bool isTarBz2;
}

/// Verified offline English ASR + Silero VAD bundle from official
/// `k2-fsa/sherpa-onnx` `asr-models` release (HTTP HEAD + GitHub SHA-256
/// digests verified).
abstract final class AsrModelManifest {
  static const String bundleId = 'parakeet_tdt_ctc_110m_en_int8';
  static const String displayName = 'English Parakeet 110M (int8) + Silero VAD';

  static const ModelArtifactSpec sileroVad = ModelArtifactSpec(
    name: 'Silero VAD',
    url: 'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx',
    fileName: 'silero_vad.onnx',
    expectedBytes: 643854,
    sha256Hex:
        '9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6',
    isTarBz2: false,
  );

  static const ModelArtifactSpec englishAsr = ModelArtifactSpec(
    name: 'NeMo Parakeet 110M English (int8)',
    url: 'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-parakeet_tdt_ctc_110m-en-36000-int8.tar.bz2',
    fileName: 'sherpa-onnx-nemo-parakeet_tdt_ctc_110m-en-36000-int8.tar.bz2',
    expectedBytes: 104337827,
    sha256Hex:
        '17f945007b52ccd8b7200ffc7c5652e9e8e961dfdf479cefcabd06cf5703630b',
    isTarBz2: true,
  );

  static const List<ModelArtifactSpec> allArtifacts = <ModelArtifactSpec>[
    sileroVad,
    englishAsr,
  ];

  static int get totalDownloadBytes =>
      sileroVad.expectedBytes + englishAsr.expectedBytes;
}

/// Resolved local paths to installed offline ASR + VAD model files.
@immutable
class InstalledAsrModelPaths {
  const InstalledAsrModelPaths({
    required this.rootDir,
    required this.vadModelPath,
    required this.asrModelPath,
    required this.tokensPath,
    required this.diskUsageBytes,
  });

  final String rootDir;
  final String vadModelPath;
  final String asrModelPath;
  final String tokensPath;
  final int diskUsageBytes;
}
