import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import '../../captions/domain/caption_models.dart';
import '../domain/asr_model_manifest.dart';
import '../domain/bpe_word_merger.dart';

/// Handle for cancelling an in-flight offline `sherpa_onnx` transcription job.
class SherpaTranscriptionJob {
  SherpaTranscriptionJob({
    required this.result,
    required void Function() onCancel,
  }) : _cancelFn = onCancel;

  final Future<List<CaptionWord>> result;
  final void Function() _cancelFn;

  void cancel() => _cancelFn();
}

/// Thrown when an offline transcription job is cancelled by the user.
class TranscriptionCancelledException implements Exception {
  const TranscriptionCancelledException();
}

/// Executes Silero VAD + quantized English NeMo Parakeet CTC (`sherpa_onnx`)
/// inside a dedicated background Dart [Isolate] with live progress and
/// cooperative cancellation so native C++ ONNX handles are always freed
/// cleanly (`vad.free()`, `recognizer.free()`, `stream.free()`).
abstract final class SherpaIsolateTranscriber {
  static SherpaTranscriptionJob start({
    required String wavPath,
    required InstalledAsrModelPaths modelPaths,
    void Function(double progress, String status)? onProgress,
  }) {
    final completer = Completer<List<CaptionWord>>();
    final receivePort = ReceivePort();
    Isolate? worker;
    SendPort? cancelPort;
    Timer? forceKillTimer;
    var cancelled = false;

    void cleanup({bool forceKill = false}) {
      forceKillTimer?.cancel();
      forceKillTimer = null;
      receivePort.close();
      if (forceKill) {
        worker?.kill(priority: Isolate.immediate);
      }
      worker = null;
      cancelPort = null;
    }

    receivePort.listen((dynamic message) {
      if (message is! Map<Object?, Object?>) return;
      final type = message['type'];
      if (type == 'ready') {
        final port = message['cancelPort'];
        if (port is SendPort) {
          cancelPort = port;
          if (cancelled) {
            port.send('cancel');
          }
        }
      } else if (type == 'progress') {
        if (cancelled) return;
        final fraction = (message['fraction'] as num?)?.toDouble() ?? 0.0;
        final status = message['status'] as String? ?? '';
        onProgress?.call(fraction, status);
      } else if (type == 'cancelled') {
        cleanup();
        if (!completer.isCompleted) {
          completer.completeError(const TranscriptionCancelledException());
        }
      } else if (type == 'done') {
        final rawWords = message['words'] as List<Object?>? ?? const [];
        final words = <CaptionWord>[];
        for (final entry in rawWords) {
          if (entry is Map<Object?, Object?>) {
            words.add(
              CaptionWord(
                text: entry['text'] as String? ?? '',
                start: Duration(microseconds: (entry['startUs'] as int?) ?? 0),
                end: Duration(microseconds: (entry['endUs'] as int?) ?? 0),
              ),
            );
          }
        }
        cleanup();
        if (!completer.isCompleted) {
          completer.complete(words);
        }
      } else if (type == 'error') {
        final err = message['message'] as String? ?? 'Offline ASR failed';
        cleanup();
        if (!completer.isCompleted) {
          completer.completeError(StateError(err));
        }
      }
    });

    final payload = _WorkerPayload(
      sendPort: receivePort.sendPort,
      wavPath: wavPath,
      vadModelPath: modelPaths.vadModelPath,
      asrModelPath: modelPaths.asrModelPath,
      tokensPath: modelPaths.tokensPath,
    );

    unawaited(
      Isolate.spawn<_WorkerPayload>(
            _isolateEntry,
            payload,
            onError: receivePort.sendPort,
          )
          .then((spawned) {
            if (cancelled) {
              spawned.kill(priority: Isolate.immediate);
            } else {
              worker = spawned;
            }
          })
          .catchError((Object error, StackTrace st) {
            cleanup(forceKill: true);
            if (!completer.isCompleted) {
              completer.completeError(error, st);
            }
          }),
    );

    return SherpaTranscriptionJob(
      result: completer.future,
      onCancel: () {
        if (cancelled) return;
        cancelled = true;
        // Request cooperative shutdown first so C++ handles free cleanly in
        // `finally`, with a hard fallback kill timer if native decode blocks.
        cancelPort?.send('cancel');
        forceKillTimer = Timer(const Duration(milliseconds: 1500), () {
          cleanup(forceKill: true);
        });
        if (!completer.isCompleted) {
          completer.completeError(const TranscriptionCancelledException());
        }
      },
    );
  }

  static Future<void> _isolateEntry(_WorkerPayload args) async {
    sherpa_onnx.VoiceActivityDetector? vad;
    sherpa_onnx.OfflineRecognizer? recognizer;
    final controlPort = ReceivePort();
    var cancelRequested = false;

    controlPort.listen((dynamic msg) {
      if (msg == 'cancel') {
        cancelRequested = true;
      }
    });

    args.sendPort.send(<String, Object>{
      'type': 'ready',
      'cancelPort': controlPort.sendPort,
    });

    try {
      // Validate WAV and model files exist and are non-empty before native FFI.
      for (final requiredPath in <String>[
        args.wavPath,
        args.vadModelPath,
        args.asrModelPath,
        args.tokensPath,
      ]) {
        final f = File(requiredPath);
        if (!f.existsSync() || f.lengthSync() <= 0) {
          throw StateError(
            'Required audio or offline model file is missing or empty.',
          );
        }
      }

      args.sendPort.send(<String, Object>{
        'type': 'progress',
        'fraction': 0.05,
        'status': 'Initializing offline speech engine…',
      });

      // Bindings are isolate-local in sherpa_onnx 2.0.4.
      sherpa_onnx.initBindings();

      if (cancelRequested) {
        args.sendPort.send(const <String, Object>{'type': 'cancelled'});
        return;
      }

      final wave = sherpa_onnx.readWave(args.wavPath);
      if (wave.samples.isEmpty || wave.sampleRate <= 0) {
        args.sendPort.send(<String, Object>{
          'type': 'done',
          'words': const <Map<String, Object>>[],
        });
        return;
      }

      args.sendPort.send(<String, Object>{
        'type': 'progress',
        'fraction': 0.15,
        'status': 'Detecting speech segments (Silero VAD)…',
      });

      final sampleRate = wave.sampleRate;
      const windowSize = 512;
      final vadConfig = sherpa_onnx.VadModelConfig(
        sileroVad: sherpa_onnx.SileroVadModelConfig(
          model: args.vadModelPath,
          threshold: 0.45,
          minSilenceDuration: 0.35,
          minSpeechDuration: 0.2,
          maxSpeechDuration: 15.0,
        ),
        sampleRate: sampleRate,
      );

      final audioSeconds = math.max(
        30.0,
        (wave.samples.length / sampleRate) + 10.0,
      );
      vad = sherpa_onnx.VoiceActivityDetector(
        config: vadConfig,
        bufferSizeInSeconds: audioSeconds,
      );

      final segments = <sherpa_onnx.SpeechSegment>[];
      var offset = 0;
      var chunkCount = 0;
      while (offset + windowSize <= wave.samples.length) {
        if ((chunkCount++ & 0x3F) == 0) {
          await Future<void>.delayed(Duration.zero);
          if (cancelRequested) {
            args.sendPort.send(const <String, Object>{'type': 'cancelled'});
            return;
          }
        }
        final chunk = Float32List.sublistView(
          wave.samples,
          offset,
          offset + windowSize,
        );
        vad.acceptWaveform(chunk);
        offset += windowSize;
        while (!vad.isEmpty()) {
          segments.add(vad.front());
          vad.pop();
        }
      }

      if (offset < wave.samples.length) {
        final padded = Float32List(windowSize);
        padded.setRange(0, wave.samples.length - offset, wave.samples, offset);
        vad.acceptWaveform(padded);
      }
      vad.flush();
      while (!vad.isEmpty()) {
        segments.add(vad.front());
        vad.pop();
      }

      if (cancelRequested) {
        args.sendPort.send(const <String, Object>{'type': 'cancelled'});
        return;
      }

      if (segments.isEmpty) {
        args.sendPort.send(<String, Object>{
          'type': 'done',
          'words': const <Map<String, Object>>[],
        });
        return;
      }

      args.sendPort.send(<String, Object>{
        'type': 'progress',
        'fraction': 0.30,
        'status': 'Loading quantized English model…',
      });

      final threads = math.max(
        1,
        math.min(4, Platform.numberOfProcessors ~/ 2),
      );
      final recConfig = sherpa_onnx.OfflineRecognizerConfig(
        model: sherpa_onnx.OfflineModelConfig(
          nemoCtc: sherpa_onnx.OfflineNemoEncDecCtcModelConfig(
            model: args.asrModelPath,
          ),
          tokens: args.tokensPath,
          numThreads: threads,
        ),
      );
      recognizer = sherpa_onnx.OfflineRecognizer(recConfig);

      final allWords = <Map<String, Object>>[];
      for (var i = 0; i < segments.length; i++) {
        await Future<void>.delayed(Duration.zero);
        if (cancelRequested) {
          args.sendPort.send(const <String, Object>{'type': 'cancelled'});
          return;
        }

        final seg = segments[i];
        if (seg.samples.isEmpty) continue;

        final stream = recognizer.createStream();
        try {
          stream.acceptWaveform(samples: seg.samples, sampleRate: sampleRate);
          recognizer.decode(stream);
          final result = recognizer.getResult(stream);

          final segStartUs = (seg.start * 1000000 / sampleRate).round();
          final segDurUs = (seg.samples.length * 1000000 / sampleRate).round();

          final merged = BpeWordMerger.mergeTokens(
            tokens: result.tokens,
            timestampsSeconds: result.timestamps,
            segmentStartOffset: Duration(microseconds: segStartUs),
            segmentDuration: Duration(microseconds: segDurUs),
          );

          for (final word in merged) {
            allWords.add(<String, Object>{
              'text': word.text,
              'startUs': word.start.inMicroseconds,
              'endUs': word.end.inMicroseconds,
            });
          }
        } finally {
          stream.free();
        }

        final fraction = 0.30 + 0.68 * ((i + 1) / segments.length);
        args.sendPort.send(<String, Object>{
          'type': 'progress',
          'fraction': fraction,
          'status': 'Transcribing segment ${i + 1} of ${segments.length}…',
        });
      }

      args.sendPort.send(<String, Object>{'type': 'done', 'words': allWords});
    } catch (error) {
      args.sendPort.send(<String, Object>{
        'type': 'error',
        'message': '$error',
      });
    } finally {
      try {
        recognizer?.free();
      } catch (_) {}
      try {
        vad?.free();
      } catch (_) {}
      controlPort.close();
    }
  }
}

class _WorkerPayload {
  const _WorkerPayload({
    required this.sendPort,
    required this.wavPath,
    required this.vadModelPath,
    required this.asrModelPath,
    required this.tokensPath,
  });

  final SendPort sendPort;
  final String wavPath;
  final String vadModelPath;
  final String asrModelPath;
  final String tokensPath;
}
