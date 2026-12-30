import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:path/path.dart' as p;

import '../../../core/utils/media_security.dart';
import '../domain/ffmpeg_execution.dart';
import '../domain/media_capabilities.dart';
import '../domain/media_engine.dart';
import '../domain/media_info.dart';
import 'ffmpeg_progress_parser.dart';
import 'ffprobe_parser.dart';
import 'stderr_log_writer.dart';

/// [MediaEngine] backed by `ffmpeg_kit_extended_flutter` (Dart FFI).
class FfmpegKitExtendedEngine implements MediaEngine {
  static final Set<FFmpegSession> _activeSessions = <FFmpegSession>{};

  /// Cancels all in-flight FFmpegKit FFI sessions (called on app exit).
  static void cancelAllActiveSessions() {
    for (final session in _activeSessions.toList()) {
      try {
        session.cancel();
      } catch (_) {}
    }
    _activeSessions.clear();
  }

  @override
  String get backendName => 'FFmpegKitExtended (FFI)';

  static const List<String> _knownHwEncoders = <String>[
    'h264_mediacodec',
    'h264_nvenc',
    'h264_qsv',
    'h264_amf',
  ];

  @override
  Future<MediaCapabilities> detectCapabilities() async {
    FFmpegKitExtended.requireInitialized();

    final filters = _parseCommaList(FFmpegKitExtended.getRegisteredFilters());
    final encoders = _parseCommaList(FFmpegKitExtended.getRegisteredEncoders());

    final hasLibx264 = encoders.contains('libx264');
    final hasLibass = filters.contains('ass') || filters.contains('subtitles');
    final hasDelogo = filters.contains('delogo');
    final hasBoxblur = filters.contains('boxblur');
    final hwEncoders = _knownHwEncoders
        .where(encoders.contains)
        .toList(growable: false);

    return MediaCapabilities(
      backendName: backendName,
      ffmpegVersion: FFmpegKitExtended.getFFmpegVersion(),
      isGpl: FFmpegKitExtended.isGpl(),
      bundleType: FFmpegKitExtended.getBundleType(),
      hasLibx264: hasLibx264,
      hasLibass: hasLibass,
      hasDelogo: hasDelogo,
      hasBoxblur: hasBoxblur,
      availableHardwareEncoders: hwEncoders,
      usingFallbackExe: false,
    );
  }

  @override
  MediaExecutionHandle executeFfmpeg(
    List<String> arguments, {
    Duration? expectedDuration,
    void Function(MediaProgress progress)? onProgress,
    void Function(String logLine)? onLog,
  }) {
    FFmpegKitExtended.requireInitialized();

    final hardenedArgs = MediaSecurity.ensureFfmpegSecurityArgs(arguments);
    final session = FFmpegKit.createSessionFromArguments(hardenedArgs);
    _activeSessions.add(session);
    final stderrBuffer = StringBuffer();

    session.setLogCallback((log) {
      final line = log.message;
      stderrBuffer.write(line);
      onLog?.call(line);
      if (onProgress != null) {
        final parsed = FfmpegProgressParser.parseLine(
          line,
          expectedDuration: expectedDuration,
        );
        if (parsed != null) {
          onProgress(parsed);
        }
      }
    });

    if (onProgress != null) {
      session.setStatisticsCallback((stats) {
        if (stats.time >= 0) {
          onProgress(
            FfmpegProgressParser.fromProcessedTime(
              Duration(milliseconds: stats.time),
              expectedDuration: expectedDuration,
              speed: stats.speed,
            ),
          );
        }
      });
    }

    final future = _runSession(session, hardenedArgs, stderrBuffer);
    return MediaExecutionHandle(
      done: future,
      onCancel: () async {
        session.cancel();
        _activeSessions.remove(session);
      },
    );
  }

  Future<MediaExecutionResult> _runSession(
    FFmpegSession session,
    List<String> arguments,
    StringBuffer stderrBuffer,
  ) async {
    try {
      await session.executeAsync();
      final exitCode = session.getReturnCode();
      final success = ReturnCode.isSuccess(exitCode);
      final cancelled = ReturnCode.isCancel(exitCode);
      final fullLogs = session.getLogsAsString() ?? stderrBuffer.toString();

      String? logFilePath;
      if (!success && !cancelled) {
        logFilePath = await StderrLogWriter.writeFailureLog(
          backendName: backendName,
          arguments: arguments,
          exitCode: exitCode,
          stderr: fullLogs,
        );
      }

      return MediaExecutionResult(
        success: success,
        cancelled: cancelled,
        exitCode: exitCode,
        stderr: fullLogs,
        logFilePath: logFilePath,
      );
    } finally {
      _activeSessions.remove(session);
    }
  }

  @override
  Future<MediaInfo> probe(String path) async {
    FFmpegKitExtended.requireInitialized();
    final canonicalPath = MediaSecurity.validateLocalInputFile(path);

    final args = MediaSecurity.ensureFfprobeSecurityArgs(<String>[
      '-v',
      'quiet',
      '-print_format',
      'json',
      '-show_format',
      '-show_streams',
      '-i',
      canonicalPath,
    ]);
    final command = FFmpegKitExtended.argumentsToString(args);
    final session = await FFprobeKit.executeAsync(command);
    final exitCode = session.getReturnCode();
    final output = session.getOutput() ?? '';
    if (!ReturnCode.isSuccess(exitCode) || output.trim().isEmpty) {
      throw ProcessException(
        'ffprobe',
        <String>[p.basename(canonicalPath)],
        'FFprobe failed with code $exitCode: ${session.getLogsAsString() ?? ''}',
        exitCode,
      );
    }
    return FfprobeParser.parseJson(output);
  }

  @override
  Future<String?> extractThumbnail(
    String videoPath, {
    required String outputPath,
    Duration position = const Duration(milliseconds: 500),
    int maxWidth = 320,
  }) async {
    final canonicalVideo = MediaSecurity.validateLocalInputFile(videoPath);
    final safeWidth = maxWidth.clamp(16, 1920);
    final seekSeconds = (position.inMilliseconds / 1000.0).toStringAsFixed(3);
    final handle = executeFfmpeg(<String>[
      '-y',
      '-ss',
      seekSeconds,
      '-i',
      canonicalVideo,
      '-frames:v',
      '1',
      '-vf',
      'scale=$safeWidth:-2:force_original_aspect_ratio=decrease',
      '-q:v',
      '4',
      outputPath,
    ]);
    final result = await handle.done;
    if (result.success && File(outputPath).existsSync()) {
      return outputPath;
    }
    // Retry at 0s in case the clip is shorter than `position`.
    if (position > Duration.zero) {
      final retry = executeFfmpeg(<String>[
        '-y',
        '-ss',
        '0',
        '-i',
        canonicalVideo,
        '-frames:v',
        '1',
        '-vf',
        'scale=$safeWidth:-2:force_original_aspect_ratio=decrease',
        '-q:v',
        '4',
        outputPath,
      ]);
      final retryResult = await retry.done;
      if (retryResult.success && File(outputPath).existsSync()) {
        return outputPath;
      }
    }
    return null;
  }

  static Set<String> _parseCommaList(String csv) {
    return csv
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();
  }
}
