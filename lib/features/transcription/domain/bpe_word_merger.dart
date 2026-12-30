import '../../captions/domain/caption_models.dart';

/// Merges SentencePiece / BPE subword tokens and per-token timestamps emitted
/// by `sherpa_onnx` into clean whole words with tight, realistic start/end
/// durations (preventing CTC trailing-word hold into silence).
abstract final class BpeWordMerger {
  static const String _sentencePieceSpace = '\u2581'; // '▁'
  static const Duration _minWordDuration = Duration(milliseconds: 80);
  static const Duration _lastTokenTailPad = Duration(milliseconds: 170);

  static final RegExp _specialTokenPattern = RegExp(
    r'^<(blk|blank|unk|s|/s|pad|sos|eos|nospeech)>$',
    caseSensitive: false,
  );

  static final RegExp _attachedPunctuationPattern = RegExp(
    r'''^[.,!?;:%)\]}'"’]+$''',
  );

  static final RegExp _contractionSuffixPattern = RegExp(
    r"""^['’](s|t|re|ve|ll|d|m|em|all|cause)$""",
    caseSensitive: false,
  );

  /// Computes a realistic upper duration ceiling for a spoken word based on
  /// its character length so trailing/isolated words never linger in silence.
  static Duration naturalCeilingForWord(String word) {
    final letters = word.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').length;
    final ms = (160 + letters * 65).clamp(240, 720);
    return Duration(milliseconds: ms);
  }

  /// Converts [tokens] + [timestampsSeconds] from a VAD speech segment starting
  /// at [segmentStartOffset] (with total length [segmentDuration]) into clean
  /// [CaptionWord]s in 1.0x source timeline space.
  static List<CaptionWord> mergeTokens({
    required List<String> tokens,
    required List<double> timestampsSeconds,
    Duration segmentStartOffset = Duration.zero,
    Duration? segmentDuration,
  }) {
    if (tokens.isEmpty) return const <CaptionWord>[];

    final count = tokens.length;
    final hasTimestamps = timestampsSeconds.length == count;
    final segDurUs = segmentDuration?.inMicroseconds ?? 0;

    final builders = <_WordBuilder>[];
    var lastMonotonicStart = segmentStartOffset;

    for (var i = 0; i < count; i++) {
      final raw = tokens[i];
      if (raw.isEmpty || _specialTokenPattern.hasMatch(raw.trim())) {
        continue;
      }

      final startsNewBoundary =
          raw.startsWith(_sentencePieceSpace) || raw.startsWith(' ');
      final stripped = raw.replaceAll(_sentencePieceSpace, ' ').trim();
      if (stripped.isEmpty) {
        continue;
      }

      final double tokenSec;
      if (hasTimestamps) {
        tokenSec = timestampsSeconds[i];
      } else if (segDurUs > 0) {
        tokenSec = (segDurUs / 1e6) * (i / count);
      } else {
        tokenSec = i * 0.15;
      }

      var absStart =
          segmentStartOffset +
          Duration(microseconds: (tokenSec.clamp(0.0, 86400.0) * 1e6).round());
      if (absStart < lastMonotonicStart) {
        absStart = lastMonotonicStart;
      } else {
        lastMonotonicStart = absStart;
      }

      final shouldAttachToPrevious =
          builders.isNotEmpty &&
          (!startsNewBoundary ||
              _attachedPunctuationPattern.hasMatch(stripped) ||
              _contractionSuffixPattern.hasMatch(stripped) ||
              stripped == "'" ||
              stripped == '’' ||
              builders.last.endsWithOpenApostrophe);

      if (shouldAttachToPrevious) {
        builders.last.append(stripped, absStart);
      } else {
        builders.add(_WordBuilder(text: stripped, start: absStart));
      }
    }

    if (builders.isEmpty) return const <CaptionWord>[];

    final segmentEnd = segmentDuration != null
        ? segmentStartOffset + segmentDuration
        : null;

    final words = <CaptionWord>[];
    for (var i = 0; i < builders.length; i++) {
      final current = builders[i];
      final cleanText = current.text.trim();
      if (cleanText.isEmpty) continue;

      final ceilingEnd = current.start + naturalCeilingForWord(cleanText);
      final tokenTailEnd = current.lastTokenStart + _lastTokenTailPad;
      final tightNaturalEnd = tokenTailEnd > ceilingEnd
          ? tokenTailEnd
          : ceilingEnd;

      Duration end;
      if (i + 1 < builders.length) {
        final nextStart = builders[i + 1].start;
        if (nextStart > current.start) {
          end = nextStart < tightNaturalEnd ? nextStart : tightNaturalEnd;
        } else {
          end = current.start + _minWordDuration;
        }
      } else {
        // Final word of VAD segment: clamp strictly to tight natural ceiling
        // AND segmentEnd so captions disappear crisply when speech stops.
        end = tightNaturalEnd;
        if (segmentEnd != null &&
            segmentEnd > current.start &&
            segmentEnd < end) {
          end = segmentEnd;
        }
      }

      if (end <= current.start) {
        end = current.start + _minWordDuration;
      }

      words.add(CaptionWord(text: cleanText, start: current.start, end: end));
    }

    return List<CaptionWord>.unmodifiable(words);
  }
}

class _WordBuilder {
  _WordBuilder({required String text, required this.start})
    : _buffer = StringBuffer(text),
      lastTokenStart = start;

  final StringBuffer _buffer;
  final Duration start;
  Duration lastTokenStart;

  String get text => _buffer.toString();

  bool get endsWithOpenApostrophe {
    final s = text;
    if (s.isEmpty) return false;
    final last = s[s.length - 1];
    return last == "'" || last == '’';
  }

  void append(String piece, Duration tokenStart) {
    _buffer.write(piece);
    if (tokenStart > lastTokenStart) {
      lastTokenStart = tokenStart;
    }
  }
}
