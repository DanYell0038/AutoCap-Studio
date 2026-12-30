/// Available speech-to-text backends.
enum TranscriptionEngineKind {
  /// 100% offline Silero VAD + quantized English sherpa-onnx ASR.
  offlineSherpa('Offline (sherpa-onnx)'),

  /// Optional BYOK Gemini API mode for noisy/music-heavy videos.
  cloudGemini('Cloud (Gemini BYOK)');

  const TranscriptionEngineKind(this.label);

  final String label;
}
