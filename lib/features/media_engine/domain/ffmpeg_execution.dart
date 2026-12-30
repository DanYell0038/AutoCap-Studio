import 'package:flutter/foundation.dart';

/// Live progress snapshot emitted during an FFmpeg execution.
@immutable
class MediaProgress {
  const MediaProgress({
    required this.processedTime,
    required this.totalDuration,
    required this.fraction,
    this.speed = 0.0,
  });

  final Duration processedTime;
  final Duration? totalDuration;

  /// Normalized progress in `0.0..1.0` (0.0 when [totalDuration] is unknown).
  final double fraction;
  final double speed;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MediaProgress &&
        other.processedTime == processedTime &&
        other.totalDuration == totalDuration &&
        other.fraction == fraction &&
        other.speed == speed;
  }

  @override
  int get hashCode =>
      Object.hash(processedTime, totalDuration, fraction, speed);
}

/// Terminal outcome of an FFmpeg execution.
@immutable
class MediaExecutionResult {
  const MediaExecutionResult({
    required this.success,
    required this.cancelled,
    required this.exitCode,
    required this.stderr,
    this.stdout = '',
    this.logFilePath,
  });

  final bool success;
  final bool cancelled;
  final int exitCode;
  final String stdout;
  final String stderr;

  /// Path to the persisted stderr log written on failure, if available.
  final String? logFilePath;
}

/// Handle returned immediately when launching an asynchronous FFmpeg job.
class MediaExecutionHandle {
  MediaExecutionHandle({
    required this.done,
    required Future<void> Function() onCancel,
  }) : _cancelFn = onCancel;

  final Future<MediaExecutionResult> done;
  final Future<void> Function() _cancelFn;

  bool _cancelRequested = false;
  bool get cancelRequested => _cancelRequested;

  Future<void> cancel() async {
    if (_cancelRequested) return;
    _cancelRequested = true;
    await _cancelFn();
  }
}
