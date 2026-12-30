import 'caption_models.dart';
import 'caption_sanitizer.dart';

/// Pure-Dart SubRip (`.srt`) subtitle generator producing clean, strictly
/// non-overlapping single-line cues.
abstract final class SrtGenerator {
  static String generate({
    required List<CaptionCue> cues,
    required CaptionSettings settings,
  }) {
    final sanitized = CaptionSanitizer.sanitizeCues(
      cues,
      maxWordsPerCue: settings.wordsPerCue,
    );
    if (sanitized.isEmpty) return '';

    final buf = StringBuffer();
    for (var i = 0; i < sanitized.length; i++) {
      final cue = sanitized[i];
      final line = settings.allCaps ? cue.text.toUpperCase() : cue.text;
      buf
        ..writeln('${i + 1}')
        ..writeln(
          '${formatSrtTimestamp(cue.start)} --> ${formatSrtTimestamp(cue.end)}',
        )
        ..writeln(line);
      if (i + 1 < sanitized.length) {
        buf.writeln();
      }
    }
    return buf.toString();
  }

  /// Formats [duration] as `HH:MM:SS,mmm`.
  static String formatSrtTimestamp(Duration duration) {
    final safeMs = duration.isNegative ? 0 : duration.inMilliseconds;
    final ms = safeMs % 1000;
    final totalSec = safeMs ~/ 1000;
    final s = totalSec % 60;
    final m = (totalSec ~/ 60) % 60;
    final h = totalSec ~/ 3600;
    return '${h.toString().padLeft(2, '0')}:'
        '${m.toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')},'
        '${ms.toString().padLeft(3, '0')}';
  }
}
