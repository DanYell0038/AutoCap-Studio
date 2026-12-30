/// Formats [duration] as `MM:SS.cc` or `H:MM:SS.cc` with centiseconds.
/// Negative durations are clamped to zero.
String formatTimecode(Duration duration, {bool forceHours = false}) {
  final safeMs = duration.isNegative ? 0 : duration.inMilliseconds;
  final centis = (safeMs ~/ 10) % 100;
  final totalSeconds = safeMs ~/ 1000;
  final seconds = totalSeconds % 60;
  final minutes = (totalSeconds ~/ 60) % 60;
  final hours = totalSeconds ~/ 3600;

  final ss = seconds.toString().padLeft(2, '0');
  final mm = minutes.toString().padLeft(2, '0');
  final cc = centis.toString().padLeft(2, '0');

  if (hours > 0 || forceHours) {
    return '$hours:$mm:$ss.$cc';
  }
  return '$mm:$ss.$cc';
}

/// Formats playback speed like `1.20x`.
String formatSpeed(double speed) => '${speed.toStringAsFixed(2)}x';

/// Formats a signed timing offset like `+0.25s` or `-1.00s`.
String formatSignedSeconds(Duration offset) {
  final seconds = offset.inMilliseconds / 1000.0;
  final sign = seconds >= 0 ? '+' : '';
  return '$sign${seconds.toStringAsFixed(2)}s';
}
