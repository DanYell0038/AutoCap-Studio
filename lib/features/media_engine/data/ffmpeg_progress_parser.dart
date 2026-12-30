import '../domain/ffmpeg_execution.dart';

/// Pure-Dart parser for FFmpeg stderr progress lines (`time=HH:MM:SS.cc`).
abstract final class FfmpegProgressParser {
  static final RegExp _timePattern = RegExp(
    r'time=\s*(-?\d+):(\d{2}):(\d{2})(?:\.(\d+))?',
  );
  static final RegExp _speedPattern = RegExp(r'speed=\s*([\d.]+)x');

  /// Parses a single FFmpeg log line into [MediaProgress], or returns `null`
  /// if the line contains no `time=` marker.
  static MediaProgress? parseLine(String line, {Duration? expectedDuration}) {
    final match = _timePattern.firstMatch(line);
    if (match == null) return null;

    final hoursRaw = match.group(1) ?? '';
    if (hoursRaw.startsWith('-')) return null;

    final hours = int.tryParse(hoursRaw) ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '') ?? 0;

    final fracStr = match.group(4) ?? '';
    final micros = _fractionToMicroseconds(fracStr);

    final processed = Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      microseconds: micros,
    );

    final speedMatch = _speedPattern.firstMatch(line);
    final speed = double.tryParse(speedMatch?.group(1) ?? '') ?? 0.0;

    return fromProcessedTime(
      processed,
      expectedDuration: expectedDuration,
      speed: speed,
    );
  }

  /// Builds a [MediaProgress] directly from a processed [Duration].
  static MediaProgress fromProcessedTime(
    Duration processedTime, {
    Duration? expectedDuration,
    double speed = 0.0,
  }) {
    final safeProcessed = processedTime.isNegative
        ? Duration.zero
        : processedTime;
    final totalUs = expectedDuration?.inMicroseconds ?? 0;
    final fraction = totalUs > 0
        ? (safeProcessed.inMicroseconds / totalUs).clamp(0.0, 1.0)
        : 0.0;

    return MediaProgress(
      processedTime: safeProcessed,
      totalDuration: expectedDuration,
      fraction: fraction,
      speed: speed,
    );
  }

  static int _fractionToMicroseconds(String digits) {
    if (digits.isEmpty) return 0;
    final normalized = digits.length >= 6
        ? digits.substring(0, 6)
        : digits.padRight(6, '0');
    return int.tryParse(normalized) ?? 0;
  }
}
