import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/gemini_byok_transcriber.dart';
import '../domain/transcription_engine_kind.dart';

@immutable
class TranscriptionSettingsState {
  const TranscriptionSettingsState({
    this.engine = TranscriptionEngineKind.offlineSherpa,
    this.geminiModelId = GeminiByokTranscriber.defaultModelId,
    this.hasGeminiApiKey = false,
  });

  final TranscriptionEngineKind engine;
  final String geminiModelId;
  final bool hasGeminiApiKey;

  TranscriptionSettingsState copyWith({
    TranscriptionEngineKind? engine,
    String? geminiModelId,
    bool? hasGeminiApiKey,
  }) {
    return TranscriptionSettingsState(
      engine: engine ?? this.engine,
      geminiModelId: geminiModelId ?? this.geminiModelId,
      hasGeminiApiKey: hasGeminiApiKey ?? this.hasGeminiApiKey,
    );
  }
}

/// Persists BYOK Gemini API key and transcription engine preferences securely
/// via `flutter_secure_storage`.
class TranscriptionSettingsController
    extends Notifier<TranscriptionSettingsState> {
  static const String _keyApiKey = 'autocap_gemini_api_key';
  static const String _keyModelId = 'autocap_gemini_model_id';
  static const String _keyEngine = 'autocap_asr_engine';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  @override
  TranscriptionSettingsState build() {
    Future<void>.microtask(_load);
    return const TranscriptionSettingsState();
  }

  Future<void> _load() async {
    try {
      final apiKey = await _storage.read(key: _keyApiKey);
      final modelId = await _storage.read(key: _keyModelId);
      final engineRaw = await _storage.read(key: _keyEngine);

      final engine = engineRaw == TranscriptionEngineKind.cloudGemini.name
          ? TranscriptionEngineKind.cloudGemini
          : TranscriptionEngineKind.offlineSherpa;

      state = TranscriptionSettingsState(
        engine: engine,
        geminiModelId: (modelId != null && modelId.trim().isNotEmpty)
            ? modelId.trim()
            : GeminiByokTranscriber.defaultModelId,
        hasGeminiApiKey: apiKey != null && apiKey.trim().isNotEmpty,
      );
    } catch (_) {
      // Safe fallback in headless tests without platform channels.
    }
  }

  Future<void> setEngine(TranscriptionEngineKind engine) async {
    state = state.copyWith(engine: engine);
    try {
      await _storage.write(key: _keyEngine, value: engine.name);
    } catch (_) {}
  }

  Future<void> setGeminiModelId(String modelId) async {
    final cleaned = modelId.trim().isEmpty
        ? GeminiByokTranscriber.defaultModelId
        : modelId.trim();
    state = state.copyWith(geminiModelId: cleaned);
    try {
      await _storage.write(key: _keyModelId, value: cleaned);
    } catch (_) {}
  }

  Future<void> saveGeminiApiKey(String apiKey) async {
    final cleaned = apiKey.trim();
    if (cleaned.isEmpty) {
      await clearGeminiApiKey();
      return;
    }
    try {
      await _storage.write(key: _keyApiKey, value: cleaned);
    } catch (_) {}
    state = state.copyWith(hasGeminiApiKey: true);
  }

  Future<void> clearGeminiApiKey() async {
    try {
      await _storage.delete(key: _keyApiKey);
    } catch (_) {}
    state = state.copyWith(hasGeminiApiKey: false);
  }

  Future<String?> readGeminiApiKey() async {
    try {
      return await _storage.read(key: _keyApiKey);
    } catch (_) {
      return null;
    }
  }
}

final transcriptionSettingsProvider =
    NotifierProvider<
      TranscriptionSettingsController,
      TranscriptionSettingsState
    >(TranscriptionSettingsController.new);
