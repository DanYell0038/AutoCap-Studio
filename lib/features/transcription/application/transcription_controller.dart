import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/media_security.dart';
import '../../captions/domain/caption_models.dart';
import '../../media_engine/application/media_engine_provider.dart';
import '../../media_engine/domain/ffmpeg_execution.dart';
import '../../project/application/editor_document_controller.dart';
import '../../project/application/project_controller.dart';
import '../data/audio_extractor_service.dart';
import '../data/gemini_byok_transcriber.dart';
import '../data/sherpa_isolate_transcriber.dart';
import '../domain/asr_model_manifest.dart';
import '../domain/transcription_engine_kind.dart';
import 'model_manager_controller.dart';
import 'transcription_settings_controller.dart';

@immutable
class TranscriptionJobState {
  const TranscriptionJobState({
    this.isRunning = false,
    this.progress = 0.0,
    this.statusMessage = '',
    this.errorMessage,
  });

  final bool isRunning;
  final double progress;
  final String statusMessage;
  final String? errorMessage;

  TranscriptionJobState copyWith({
    bool? isRunning,
    double? progress,
    String? statusMessage,
    String? errorMessage,
    bool clearError = false,
  }) {
    return TranscriptionJobState(
      isRunning: isRunning ?? this.isRunning,
      progress: progress ?? this.progress,
      statusMessage: statusMessage ?? this.statusMessage,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Orchestrates 16 kHz mono WAV extraction (trimmed video clips only, never
/// background music) + offline `sherpa_onnx` isolate OR optional Gemini BYOK
/// transcription + piping clean word timestamps into `EditorDocumentController`.
class TranscriptionController extends Notifier<TranscriptionJobState> {
  MediaExecutionHandle? _activeExtractHandle;
  SherpaTranscriptionJob? _activeSherpaJob;
  GeminiByokTranscriber? _activeGemini;
  bool _cancelled = false;
  bool _busyLock = false;

  @override
  TranscriptionJobState build() {
    ref.onDispose(_cancelActiveJobsOnly);
    return const TranscriptionJobState();
  }

  Future<bool> runTranscription({
    InstalledAsrModelPaths? overrideModelPaths,
  }) async {
    // Synchronous busy lock prevents rapid double-taps from spawning duplicate
    // FFmpeg/ONNX jobs across async gaps before `state.isRunning` flips.
    if (_busyLock || state.isRunning) return false;
    _busyLock = true;

    String? tempWavPath;
    try {
      final project = ref.read(projectControllerProvider);
      if (project.clips.isEmpty) {
        state = const TranscriptionJobState(
          errorMessage: 'Import at least one video clip before transcribing.',
        );
        return false;
      }

      final engine = ref.read(mediaEngineProvider);
      if (engine == null) {
        state = const TranscriptionJobState(
          errorMessage: 'MediaEngine is not initialized.',
        );
        return false;
      }

      final settings = ref.read(transcriptionSettingsProvider);
      InstalledAsrModelPaths? modelPaths;
      String? geminiKey;

      if (settings.engine == TranscriptionEngineKind.offlineSherpa) {
        modelPaths =
            overrideModelPaths ?? ref.read(modelManagerProvider).installedPaths;
        if (modelPaths == null) {
          state = const TranscriptionJobState(
            errorMessage: 'Download the offline English model first.',
          );
          return false;
        }
      } else {
        geminiKey = await ref
            .read(transcriptionSettingsProvider.notifier)
            .readGeminiApiKey();
        if (geminiKey == null || geminiKey.trim().isEmpty) {
          state = const TranscriptionJobState(
            errorMessage:
                'Add your Gemini API key in Settings to use Cloud mode.',
          );
          return false;
        }
      }

      _cancelled = false;
      state = const TranscriptionJobState(
        isRunning: true,
        progress: 0.04,
        statusMessage: 'Extracting 16 kHz speech audio from video clips…',
      );

      // 1. Extract 16 kHz mono WAV from trimmed video clips ONLY (1.0x source,
      //    strictly excluding background music).
      final extraction = await AudioExtractorService.startExtract(
        engine: engine,
        clips: project.clips,
        onProgress: (p) {
          if (_cancelled) return;
          state = state.copyWith(
            progress: (0.04 + p.fraction * 0.22).clamp(0.04, 0.26),
            statusMessage: 'Extracting speech audio…',
          );
        },
      );
      tempWavPath = extraction.wavPath;
      _activeExtractHandle = extraction.handle;

      if (_cancelled) {
        await extraction.handle.cancel();
        state = const TranscriptionJobState();
        return false;
      }

      final extractRes = await extraction.handle.done;
      _activeExtractHandle = null;

      if (_cancelled || extractRes.cancelled) {
        state = const TranscriptionJobState();
        return false;
      }
      if (!extractRes.success) {
        throw StateError(
          'Audio extraction failed (exit ${extractRes.exitCode}). '
          '${extractRes.logFilePath != null ? 'Log: ${extractRes.logFilePath}' : ''}',
        );
      }

      // 2. Run ASR backend.
      List<CaptionWord> words;
      if (settings.engine == TranscriptionEngineKind.offlineSherpa) {
        final job = SherpaIsolateTranscriber.start(
          wavPath: tempWavPath,
          modelPaths: modelPaths!,
          onProgress: (fraction, status) {
            if (_cancelled) return;
            state = state.copyWith(
              progress: (0.26 + fraction * 0.72).clamp(0.26, 0.98),
              statusMessage: status,
            );
          },
        );
        _activeSherpaJob = job;
        if (_cancelled) {
          job.cancel();
        }
        words = await job.result;
        _activeSherpaJob = null;
      } else {
        final gemini = GeminiByokTranscriber();
        _activeGemini = gemini;
        if (_cancelled) {
          gemini.cancel();
        }
        words = await gemini.transcribeWav(
          wavPath: tempWavPath,
          apiKey: geminiKey!,
          modelId: settings.geminiModelId,
          onProgress: (fraction, status) {
            if (_cancelled) return;
            state = state.copyWith(
              progress: (0.26 + fraction * 0.72).clamp(0.26, 0.98),
              statusMessage: status,
            );
          },
        );
        _activeGemini = null;
      }

      if (_cancelled) {
        state = const TranscriptionJobState();
        return false;
      }

      // 3. Commit source-space words into undoable editor document.
      ref.read(editorHistoryProvider.notifier).setSourceWords(words);

      state = TranscriptionJobState(
        progress: 1.0,
        statusMessage: words.isEmpty
            ? 'No speech detected in clips.'
            : 'Generated ${words.length} words.',
      );
      return true;
    } on TranscriptionCancelledException {
      state = const TranscriptionJobState();
      return false;
    } on NoAudioTrackException catch (e) {
      state = TranscriptionJobState(errorMessage: e.message);
      return false;
    } catch (error) {
      if (_cancelled) {
        state = const TranscriptionJobState();
        return false;
      }
      state = TranscriptionJobState(
        errorMessage: MediaSecurity.formatUserError(error),
      );
      return false;
    } finally {
      _activeExtractHandle = null;
      _activeSherpaJob = null;
      _activeGemini = null;
      _busyLock = false;
      if (tempWavPath != null) {
        try {
          final f = File(tempWavPath);
          if (f.existsSync()) {
            await f.delete();
          }
        } catch (_) {}
      }
    }
  }

  void _cancelActiveJobsOnly() {
    _cancelled = true;
    final extract = _activeExtractHandle;
    if (extract != null) {
      unawaited(extract.cancel());
    }
    _activeSherpaJob?.cancel();
    _activeGemini?.cancel();
  }

  void cancel() {
    _cancelActiveJobsOnly();
    state = const TranscriptionJobState();
  }
}

final transcriptionControllerProvider =
    NotifierProvider<TranscriptionController, TranscriptionJobState>(
      TranscriptionController.new,
    );
