import 'dart:convert';
import 'dart:io';

import 'ass_subtitle_generator.dart';
import 'caption_models.dart';
import 'caption_sanitizer.dart';

/// Thrown when an imported `.srt` or `.ass` subtitle file violates safety
/// limits (e.g. exceeds the 10 MB file size cap).
class SubtitleImportException implements Exception {
  const SubtitleImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Hardened `.SRT` and `.ASS` subtitle importer with strict file-size and
/// cue-count limits, ASS override tag stripping, control-character removal,
/// and resilient malformed-cue recovery.
abstract final class SubtitleParser {
  /// Maximum allowed subtitle file size (10 MB) to prevent memory/CPU DoS.
  static const int maxFileSizeBytes = 10 * 1024 * 1024;

  /// Maximum allowed cue count parsed from a single subtitle file.
  static const int maxCueCount = 10000;

  /// Upper bound on valid cue timestamps (24 hours).
  static const Duration maxTimestamp = Duration(hours: 24);

  static final RegExp _srtTimingRegex = RegExp(
    r'^\s*(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})\s*-->\s*'
    r'(\d{1,2}):(\d{2}):(\d{2})[,.](\d{1,3})',
  );

  static final RegExp _assTimeRegex = RegExp(
    r'^\s*(\d{1,2}):(\d{2}):(\d{2})[.,](\d{1,3})\s*$',
  );

  /// Safely reads and parses an `.srt` or `.ass` [file], enforcing the 10 MB
  /// size limit BEFORE loading file bytes into memory.
  static Future<List<CaptionCue>> parseFile(File file) async {
    if (!file.existsSync()) {
      throw const SubtitleImportException('Subtitle file does not exist.');
    }
    final byteLength = file.lengthSync();
    if (byteLength <= 0) {
      throw const SubtitleImportException('Subtitle file is empty.');
    }
    if (byteLength > maxFileSizeBytes) {
      throw const SubtitleImportException(
        'Subtitle file exceeds the 10 MB safety limit.',
      );
    }

    final bytes = await file.readAsBytes();
    final content = utf8.decode(bytes, allowMalformed: true);
    final lower = file.path.toLowerCase();
    if (lower.endsWith('.ass') || lower.endsWith('.ssa')) {
      return parseAss(content);
    }
    return parseSrt(content);
  }

  /// Parses SubRip (`.srt`) content into strictly sanitized, non-overlapping
  /// [CaptionCue]s, capping input size and cue count and gracefully skipping
  /// malformed blocks.
  static List<CaptionCue> parseSrt(String content) {
    _enforceStringSizeCap(content);
    final normalized = content
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');

    final blocks = normalized.split(RegExp(r'\n{2,}'));
    final cues = <CaptionCue>[];

    for (final block in blocks) {
      if (cues.length >= maxCueCount) break;
      final lines = block
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.length < 2) continue;

      var timingIndex = -1;
      RegExpMatch? timingMatch;
      for (var i = 0; i < lines.length && i < 3; i++) {
        final match = _srtTimingRegex.firstMatch(lines[i]);
        if (match != null) {
          timingIndex = i;
          timingMatch = match;
          break;
        }
      }
      if (timingMatch == null || timingIndex + 1 >= lines.length) {
        continue;
      }

      final start = _parseTimeParts(
        timingMatch.group(1)!,
        timingMatch.group(2)!,
        timingMatch.group(3)!,
        timingMatch.group(4)!,
        isCentiseconds: false,
      );
      final end = _parseTimeParts(
        timingMatch.group(5)!,
        timingMatch.group(6)!,
        timingMatch.group(7)!,
        timingMatch.group(8)!,
        isCentiseconds: false,
      );
      if (start == null || end == null || end <= start) continue;

      final rawText = lines.sublist(timingIndex + 1).join(' ');
      final sanitizedText = AssSubtitleGenerator.sanitizeAssText(
        _stripHtmlAndAssBlocks(rawText),
      );
      final cue = _buildCueFromSanitizedText(
        id: 'srt_${cues.length}',
        text: sanitizedText,
        start: start,
        end: end,
      );
      if (cue != null) {
        cues.add(cue);
      }
    }

    return CaptionSanitizer.sanitizeCues(cues);
  }

  /// Parses Advanced SubStation Alpha (`.ass` / `.ssa`) dialogue lines into
  /// strictly sanitized, non-overlapping [CaptionCue]s, stripping all raw
  /// `{...}` override tag blocks and enforcing size/cue caps.
  static List<CaptionCue> parseAss(String content) {
    _enforceStringSizeCap(content);
    final lines = content
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n');

    final cues = <CaptionCue>[];
    for (final line in lines) {
      if (cues.length >= maxCueCount) break;
      final trimmed = line.trimLeft();
      if (!trimmed.startsWith('Dialogue:')) continue;

      final payload = trimmed.substring('Dialogue:'.length);
      // ASS Dialogue format has 9 commas before the Text field.
      final fields = _splitWithLimit(payload, ',', 10);
      if (fields.length < 10) continue;

      final start = _parseAssTimestamp(fields[1]);
      final end = _parseAssTimestamp(fields[2]);
      if (start == null || end == null || end <= start) continue;

      final rawText = fields[9];
      final sanitizedText = AssSubtitleGenerator.sanitizeAssText(
        _stripHtmlAndAssBlocks(rawText),
      );
      final cue = _buildCueFromSanitizedText(
        id: 'ass_${cues.length}',
        text: sanitizedText,
        start: start,
        end: end,
      );
      if (cue != null) {
        cues.add(cue);
      }
    }

    return CaptionSanitizer.sanitizeCues(cues);
  }

  static void _enforceStringSizeCap(String content) {
    // Fast UTF-16 length guard before UTF-8 counting.
    if (content.length > maxFileSizeBytes) {
      throw const SubtitleImportException(
        'Subtitle content exceeds the 10 MB safety limit.',
      );
    }
    if (utf8.encode(content).length > maxFileSizeBytes) {
      throw const SubtitleImportException(
        'Subtitle content exceeds the 10 MB safety limit.',
      );
    }
  }

  static String _stripHtmlAndAssBlocks(String raw) {
    // Strip well-formed ASS override blocks `{...}` and basic HTML tags `<...>`.
    return raw
        .replaceAll(RegExp(r'\{[^}]*\}'), ' ')
        .replaceAll(RegExp(r'<[^>]*>'), ' ');
  }

  static CaptionCue? _buildCueFromSanitizedText({
    required String id,
    required String text,
    required Duration start,
    required Duration end,
  }) {
    final tokens = text
        .split(RegExp(r'\s+'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return null;

    final totalUs = (end - start).inMicroseconds;
    if (totalUs <= 0) return null;

    final stepUs = totalUs ~/ tokens.length;
    final words = <CaptionWord>[];
    for (var i = 0; i < tokens.length; i++) {
      final wStartUs = start.inMicroseconds + i * stepUs;
      final wEndUs = (i + 1 == tokens.length)
          ? end.inMicroseconds
          : start.inMicroseconds + (i + 1) * stepUs;
      if (wEndUs > wStartUs) {
        words.add(
          CaptionWord(
            text: tokens[i],
            start: Duration(microseconds: wStartUs),
            end: Duration(microseconds: wEndUs),
          ),
        );
      }
    }
    if (words.isEmpty) return null;
    return CaptionCue(id: id, words: List<CaptionWord>.unmodifiable(words));
  }

  static Duration? _parseAssTimestamp(String raw) {
    final match = _assTimeRegex.firstMatch(raw);
    if (match == null) return null;
    return _parseTimeParts(
      match.group(1)!,
      match.group(2)!,
      match.group(3)!,
      match.group(4)!,
      isCentiseconds: true,
    );
  }

  static Duration? _parseTimeParts(
    String hStr,
    String mStr,
    String sStr,
    String fracStr, {
    required bool isCentiseconds,
  }) {
    final h = int.tryParse(hStr);
    final m = int.tryParse(mStr);
    final s = int.tryParse(sStr);
    final fracRaw = int.tryParse(fracStr);
    if (h == null || m == null || s == null || fracRaw == null) return null;
    if (h < 0 || m < 0 || m >= 60 || s < 0 || s >= 60 || fracRaw < 0) {
      return null;
    }

    int ms;
    if (isCentiseconds) {
      ms = fracStr.length == 3
          ? fracRaw
          : (fracStr.length == 2 ? fracRaw * 10 : fracRaw * 100);
    } else {
      ms = fracStr.length == 3
          ? fracRaw
          : (fracStr.length == 2 ? fracRaw * 10 : fracRaw * 100);
    }
    if (ms >= 1000) ms = 999;

    final dur = Duration(hours: h, minutes: m, seconds: s, milliseconds: ms);
    if (dur.isNegative || dur > maxTimestamp) return null;
    return dur;
  }

  static List<String> _splitWithLimit(String input, String sep, int limit) {
    final parts = <String>[];
    var start = 0;
    while (parts.length < limit - 1) {
      final idx = input.indexOf(sep, start);
      if (idx == -1) break;
      parts.add(input.substring(start, idx));
      start = idx + sep.length;
    }
    parts.add(input.substring(start));
    return parts;
  }
}
