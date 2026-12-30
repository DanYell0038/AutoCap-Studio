import 'caption_models.dart';

/// Deterministic single-line "Come & Go" caption sanitizer and chunker.
///
/// Guarantees:
/// - Chronological ordering by `(start, end)`.
/// - All empty / whitespace-only tokens and empty cues removed.
/// - Strictly non-overlapping cues (`cue[i].end <= cue[i+1].start`) and
///   strictly positive durations (`start < end`).
/// - Every cue contains at most `wordsPerCue` (`1..3`) words, splitting cleanly
///   across silence gaps so nothing lingers during silence.
/// - At any timestamp `t`, [activeCueAt] returns at most ONE cue (or `null`
///   during silence).
abstract final class CaptionSanitizer {
  /// Minimum non-zero duration assigned when a token has zero/inverted length.
  static const Duration minTokenDuration = Duration(milliseconds: 50);

  /// Silence gap between consecutive words that forces a new cue boundary.
  static const Duration silenceBreakThreshold = Duration(milliseconds: 550);

  /// Upper safety cap on word count to prevent memory/CPU DoS.
  static const int maxWordCount = 50000;

  /// Upper safety cap on cue count to prevent memory/CPU DoS.
  static const int maxCueCount = 10000;

  /// Maximum length of a single caption token.
  static const int maxTokenLength = 200;

  /// Upper bound on finite caption timestamps (24 hours).
  static const Duration maxTimestamp = Duration(hours: 24);

  /// Scales [sourceWords] (recorded in 1.0x trimmed-clips timeline space) to
  /// output timeline space for [playbackSpeed], applies [timingOffset], and
  /// chunks/sanitizes into strict non-overlapping single-line cues.
  static List<CaptionCue> buildCuesFromSourceWords({
    required List<CaptionWord> sourceWords,
    required double playbackSpeed,
    required int wordsPerCue,
    Duration timingOffset = Duration.zero,
    Duration? maxOutputDuration,
  }) {
    final speed = playbackSpeed <= 0 ? 1.0 : playbackSpeed;
    final scaled = <CaptionWord>[];
    for (final word in sourceWords) {
      final text = word.text.trim();
      if (text.isEmpty) continue;
      final outStartUs =
          (word.start.inMicroseconds / speed).round() +
          timingOffset.inMicroseconds;
      final outEndUs =
          (word.end.inMicroseconds / speed).round() +
          timingOffset.inMicroseconds;

      final clampedStartUs = outStartUs < 0 ? 0 : outStartUs;
      var clampedEndUs = outEndUs <= clampedStartUs
          ? clampedStartUs + minTokenDuration.inMicroseconds
          : outEndUs;

      if (maxOutputDuration != null) {
        final maxUs = maxOutputDuration.inMicroseconds;
        if (clampedStartUs >= maxUs) continue;
        if (clampedEndUs > maxUs) clampedEndUs = maxUs;
        if (clampedEndUs <= clampedStartUs) continue;
      }

      scaled.add(
        CaptionWord(
          text: text,
          start: Duration(microseconds: clampedStartUs),
          end: Duration(microseconds: clampedEndUs),
        ),
      );
    }

    return chunkWords(scaled, wordsPerCue: wordsPerCue);
  }

  /// Sanitizes raw [words] and chunks them into single-line cues of at most
  /// [wordsPerCue] (`1..3`) words with strict non-overlapping timestamps.
  static List<CaptionCue> chunkWords(
    List<CaptionWord> words, {
    int wordsPerCue = 2,
  }) {
    final maxWords = wordsPerCue.clamp(1, 3);
    final cleanWords = sanitizeWords(words);
    if (cleanWords.isEmpty) return const <CaptionCue>[];

    final cues = <CaptionCue>[];
    var bucket = <CaptionWord>[];
    var cueIndex = 0;

    void flushBucket() {
      if (bucket.isEmpty) return;
      cues.add(
        CaptionCue(
          id: 'cue_$cueIndex',
          words: List<CaptionWord>.unmodifiable(bucket),
        ),
      );
      cueIndex += 1;
      bucket = <CaptionWord>[];
    }

    for (final word in cleanWords) {
      if (bucket.isNotEmpty) {
        final gap = word.start - bucket.last.end;
        final endsSentence = _endsWithHardPunctuation(bucket.last.text);
        if (bucket.length >= maxWords ||
            gap >= silenceBreakThreshold ||
            endsSentence) {
          flushBucket();
        }
      }
      bucket.add(word);
    }
    flushBucket();

    return sanitizeCues(cues, maxWordsPerCue: maxWords);
  }

  /// Sorts, cleans, and strictly clamps overlapping timestamps across a list
  /// of words (`word[i].end <= word[i+1].start`).
  static List<CaptionWord> sanitizeWords(List<CaptionWord> rawWords) {
    final cleaned = <CaptionWord>[];
    for (final w in rawWords) {
      if (cleaned.length >= maxWordCount) break;
      final text = _cleanToken(w.text);
      if (text.isEmpty) continue;
      final rawStart = w.start.isNegative ? Duration.zero : w.start;
      final start = rawStart > maxTimestamp ? maxTimestamp : rawStart;
      final rawEnd = w.end <= start ? start + minTokenDuration : w.end;
      final end = rawEnd > maxTimestamp ? maxTimestamp : rawEnd;
      if (end <= start) continue;
      cleaned.add(CaptionWord(text: text, start: start, end: end));
    }

    if (cleaned.isEmpty) return const <CaptionWord>[];

    cleaned.sort((a, b) {
      final cmp = a.start.compareTo(b.start);
      if (cmp != 0) return cmp;
      return a.end.compareTo(b.end);
    });

    final result = <CaptionWord>[];
    for (var i = 0; i < cleaned.length; i++) {
      var current = cleaned[i];
      if (i + 1 < cleaned.length) {
        final nextStart = cleaned[i + 1].start;
        if (current.end > nextStart) {
          if (nextStart > current.start) {
            current = current.copyWith(end: nextStart);
          } else {
            // Identical start times: nudge next word forward only if needed by
            // clamping current to a minimal slice or skipping zero-width.
            final midpointUs =
                current.start.inMicroseconds +
                ((current.end.inMicroseconds - current.start.inMicroseconds) ~/
                    2);
            final clampedEnd = Duration(
              microseconds: midpointUs > current.start.inMicroseconds
                  ? midpointUs
                  : current.start.inMicroseconds + 1000,
            );
            current = current.copyWith(end: clampedEnd);
            cleaned[i + 1] = cleaned[i + 1].copyWith(
              start: clampedEnd,
              end: cleaned[i + 1].end <= clampedEnd
                  ? clampedEnd + minTokenDuration
                  : cleaned[i + 1].end,
            );
          }
        }
      }

      if (current.end > current.start) {
        result.add(current);
      }
    }

    return List<CaptionWord>.unmodifiable(result);
  }

  /// Sanitizes an arbitrary list of [CaptionCue]s: removes empty tokens/cues,
  /// splits any cue exceeding [maxWordsPerCue] if specified, sorts
  /// chronologically, and strictly enforces `cue[i].end <= cue[i+1].start`.
  static List<CaptionCue> sanitizeCues(
    List<CaptionCue> rawCues, {
    int? maxWordsPerCue,
    Duration timingOffset = Duration.zero,
  }) {
    final normalized = <CaptionCue>[];
    var fallbackIdx = 0;

    for (final cue in rawCues) {
      if (normalized.length >= maxCueCount) break;
      final shiftedWords = <CaptionWord>[];
      for (final w in cue.words) {
        final text = _cleanToken(w.text);
        if (text.isEmpty) continue;
        final sUs = w.start.inMicroseconds + timingOffset.inMicroseconds;
        final eUs = w.end.inMicroseconds + timingOffset.inMicroseconds;
        final clampedSUs = sUs.clamp(0, maxTimestamp.inMicroseconds);
        final rawEUs = eUs <= clampedSUs
            ? clampedSUs + minTokenDuration.inMicroseconds
            : eUs;
        final clampedEUs = rawEUs.clamp(
          clampedSUs,
          maxTimestamp.inMicroseconds,
        );
        if (clampedEUs <= clampedSUs) continue;
        final safeS = Duration(microseconds: clampedSUs);
        final safeE = Duration(microseconds: clampedEUs);
        shiftedWords.add(CaptionWord(text: text, start: safeS, end: safeE));
      }

      final cleanWords = sanitizeWords(shiftedWords);
      if (cleanWords.isEmpty) continue;

      if (maxWordsPerCue != null) {
        final limit = maxWordsPerCue.clamp(1, 3);
        for (var i = 0; i < cleanWords.length; i += limit) {
          final slice = cleanWords.sublist(
            i,
            (i + limit).clamp(0, cleanWords.length),
          );
          final id = i == 0 && cue.id.trim().isNotEmpty
              ? cue.id
              : 'cue_${fallbackIdx++}';
          normalized.add(CaptionCue(id: id, words: slice));
        }
      } else {
        final id = cue.id.trim().isNotEmpty ? cue.id : 'cue_${fallbackIdx++}';
        normalized.add(CaptionCue(id: id, words: cleanWords));
      }
    }

    if (normalized.isEmpty) return const <CaptionCue>[];

    normalized.sort((a, b) {
      final cmp = a.start.compareTo(b.start);
      if (cmp != 0) return cmp;
      return a.end.compareTo(b.end);
    });

    final result = <CaptionCue>[];
    for (var i = 0; i < normalized.length; i++) {
      var cue = normalized[i];
      if (i + 1 < normalized.length) {
        final nextStart = normalized[i + 1].start;
        if (cue.end > nextStart) {
          if (nextStart > cue.start) {
            cue = _clampCueEnd(cue, nextStart);
          } else {
            // Identical start times: allocate a non-overlapping boundary.
            final splitEnd = Duration(
              microseconds: cue.start.inMicroseconds + 1000,
            );
            cue = _clampCueEnd(cue, splitEnd);
            normalized[i + 1] = _clampCueStart(normalized[i + 1], splitEnd);
          }
        }
      }
      if (cue.words.isNotEmpty && cue.end > cue.start) {
        result.add(cue);
      }
    }

    return List<CaptionCue>.unmodifiable(result);
  }

  /// Returns the single cue visible at [timestamp], or `null` during silence.
  ///
  /// Because sanitized cues are strictly sorted and non-overlapping, at most
  /// ONE cue matches `cue.start <= timestamp && timestamp < cue.end`.
  static CaptionCue? activeCueAt(List<CaptionCue> cues, Duration timestamp) {
    if (cues.isEmpty || timestamp.isNegative) return null;

    var low = 0;
    var high = cues.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final cue = cues[mid];
      if (timestamp < cue.start) {
        high = mid - 1;
      } else if (timestamp >= cue.end) {
        low = mid + 1;
      } else {
        return cue;
      }
    }
    return null;
  }

  /// Returns the active word index within [cue] at [timestamp].
  static int activeWordIndexAt(CaptionCue cue, Duration timestamp) {
    if (cue.words.isEmpty) return -1;
    for (var i = 0; i < cue.words.length; i++) {
      final word = cue.words[i];
      if (timestamp < word.end) {
        return i;
      }
    }
    return cue.words.length - 1;
  }

  /// Converts an edited output-timeline timestamp back into 1.0x source-clip
  /// space so future playback speed changes keep edits locked to speech.
  static Duration outputToSourceTime({
    required Duration outputTime,
    required double playbackSpeed,
    Duration timingOffset = Duration.zero,
  }) {
    final speed = playbackSpeed <= 0 ? 1.0 : playbackSpeed;
    final unshiftedUs = outputTime.inMicroseconds - timingOffset.inMicroseconds;
    final clampedUs = unshiftedUs < 0 ? 0 : unshiftedUs;
    return Duration(microseconds: (clampedUs * speed).round());
  }

  /// Computes the global [CaptionSettings.timingOffset] needed so a cue whose
  /// unshifted start time is [rawCueStartAtSpeed] lands exactly on
  /// [playheadPosition], clamped to `[-5.00s, +5.00s]`.
  static Duration computeSyncToPlayheadOffset({
    required Duration playheadPosition,
    required Duration rawCueStartAtSpeed,
  }) {
    final deltaMs = (playheadPosition - rawCueStartAtSpeed).inMilliseconds;
    return Duration(
      milliseconds: deltaMs.clamp(
        CaptionSettings.minTimingOffsetMs,
        CaptionSettings.maxTimingOffsetMs,
      ),
    );
  }

  static CaptionCue _clampCueEnd(CaptionCue cue, Duration maxEnd) {
    final updated = <CaptionWord>[];
    for (final w in cue.words) {
      if (w.start >= maxEnd) break;
      final clampedEnd = w.end > maxEnd ? maxEnd : w.end;
      if (clampedEnd > w.start) {
        updated.add(w.copyWith(end: clampedEnd));
      }
    }
    return cue.copyWith(words: List<CaptionWord>.unmodifiable(updated));
  }

  static CaptionCue _clampCueStart(CaptionCue cue, Duration minStart) {
    final updated = <CaptionWord>[];
    var cursor = minStart;
    for (final w in cue.words) {
      final s = w.start < cursor ? cursor : w.start;
      final e = w.end <= s ? s + minTokenDuration : w.end;
      updated.add(w.copyWith(start: s, end: e));
      cursor = e;
    }
    return cue.copyWith(words: List<CaptionWord>.unmodifiable(updated));
  }

  static String _cleanToken(String raw) {
    if (raw.isEmpty) return '';
    final buf = StringBuffer();
    for (final unit in raw.codeUnits) {
      if (unit == 0x0A || unit == 0x0D || unit == 0x09) {
        buf.write(' ');
      } else if (unit < 0x20 || unit == 0x7F) {
        continue;
      } else {
        buf.writeCharCode(unit);
      }
    }
    final cleaned = buf.toString().trim();
    if (cleaned.length <= maxTokenLength) return cleaned;
    return cleaned.substring(0, maxTokenLength);
  }

  static bool _endsWithHardPunctuation(String text) {
    if (text.isEmpty) return false;
    final last = text[text.length - 1];
    return last == '.' || last == '!' || last == '?';
  }
}
