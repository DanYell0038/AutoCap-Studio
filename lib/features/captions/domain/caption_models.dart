import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

/// A single word with start and end timestamps relative to the output timeline.
@immutable
class CaptionWord {
  const CaptionWord({
    required this.text,
    required this.start,
    required this.end,
  });

  final String text;
  final Duration start;
  final Duration end;

  CaptionWord copyWith({String? text, Duration? start, Duration? end}) {
    return CaptionWord(
      text: text ?? this.text,
      start: start ?? this.start,
      end: end ?? this.end,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CaptionWord &&
        other.text == text &&
        other.start == start &&
        other.end == end;
  }

  @override
  int get hashCode => Object.hash(text, start, end);
}

/// A single-line caption cue containing 1–3 words.
@immutable
class CaptionCue {
  const CaptionCue({required this.id, required this.words});

  final String id;
  final List<CaptionWord> words;

  Duration get start => words.isEmpty ? Duration.zero : words.first.start;
  Duration get end => words.isEmpty ? Duration.zero : words.last.end;
  String get text => words.map((w) => w.text).join(' ');

  CaptionCue copyWith({String? id, List<CaptionWord>? words}) {
    return CaptionCue(id: id ?? this.id, words: words ?? this.words);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CaptionCue &&
        other.id == id &&
        const ListEquality<CaptionWord>().equals(other.words, words);
  }

  @override
  int get hashCode =>
      Object.hash(id, const ListEquality<CaptionWord>().hash(words));
}

/// The 6 caption styles shared between live Flutter preview and ASS export.
enum CaptionStyleId {
  viralPop('Viral Pop', 'Bold outline & pop-in'),
  aesthetic('Aesthetic', 'Clean cinematic white'),
  neonGlow('Neon Glow', 'Frosted dark pill'),
  stickerBox('Sticker Box', 'Solid punchy badge'),
  chromatic('Chromatic', 'RGB split action'),
  editorial('Editorial', 'Active word underline');

  const CaptionStyleId(this.label, this.subtitle);

  final String label;
  final String subtitle;
}

/// Styling, chunking, placement, and timing configuration for captions.
@immutable
class CaptionSettings {
  const CaptionSettings({
    this.styleId = CaptionStyleId.viralPop,
    this.wordsPerCue = 2,
    this.fontSize = 56,
    this.verticalPosition = 0.78,
    this.allCaps = true,
    this.highlightArgb = 0xFFFFD43B,
    this.timingOffset = Duration.zero,
  });

  final CaptionStyleId styleId;

  /// Max words per single-line cue (`1..3`).
  final int wordsPerCue;

  /// Reference font size at 1080p height (`24..120`).
  final double fontSize;

  /// Normalized vertical position in the raw video frame (`0.05..0.95`).
  final double verticalPosition;

  final bool allCaps;
  final int highlightArgb;

  /// Global shift applied to cue timing (`-5000ms..+5000ms`, 10ms precision).
  final Duration timingOffset;

  static const int minTimingOffsetMs = -5000;
  static const int maxTimingOffsetMs = 5000;

  CaptionSettings copyWith({
    CaptionStyleId? styleId,
    int? wordsPerCue,
    double? fontSize,
    double? verticalPosition,
    bool? allCaps,
    int? highlightArgb,
    Duration? timingOffset,
  }) {
    final nextWords = (wordsPerCue ?? this.wordsPerCue).clamp(1, 3);
    final nextSize = (fontSize ?? this.fontSize).clamp(24.0, 120.0);
    final nextY = (verticalPosition ?? this.verticalPosition).clamp(0.05, 0.95);
    final rawOffsetMs = (timingOffset ?? this.timingOffset).inMilliseconds;
    final nextOffset = Duration(
      milliseconds: rawOffsetMs.clamp(minTimingOffsetMs, maxTimingOffsetMs),
    );

    return CaptionSettings(
      styleId: styleId ?? this.styleId,
      wordsPerCue: nextWords,
      fontSize: nextSize,
      verticalPosition: nextY,
      allCaps: allCaps ?? this.allCaps,
      highlightArgb: highlightArgb ?? this.highlightArgb,
      timingOffset: nextOffset,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CaptionSettings &&
        other.styleId == styleId &&
        other.wordsPerCue == wordsPerCue &&
        other.fontSize == fontSize &&
        other.verticalPosition == verticalPosition &&
        other.allCaps == allCaps &&
        other.highlightArgb == highlightArgb &&
        other.timingOffset == timingOffset;
  }

  @override
  int get hashCode => Object.hash(
    styleId,
    wordsPerCue,
    fontSize,
    verticalPosition,
    allCaps,
    highlightArgb,
    timingOffset,
  );
}

/// Complete caption track containing raw source-space words, sanitized cues,
/// and styling settings.
@immutable
class CaptionTrack {
  const CaptionTrack({
    this.sourceWords = const [],
    this.cues = const [],
    this.settings = const CaptionSettings(),
  });

  /// Word-level timestamps in 1.0x source-clip timeline space (trimmed clips
  /// only). Preserved so toggling wordsPerCue (1/2/3) or changing global video
  /// speed re-chunks and re-syncs cues instantaneously without re-transcribing.
  final List<CaptionWord> sourceWords;
  final List<CaptionCue> cues;
  final CaptionSettings settings;

  CaptionTrack copyWith({
    List<CaptionWord>? sourceWords,
    List<CaptionCue>? cues,
    CaptionSettings? settings,
  }) {
    return CaptionTrack(
      sourceWords: sourceWords ?? this.sourceWords,
      cues: cues ?? this.cues,
      settings: settings ?? this.settings,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CaptionTrack &&
        const ListEquality<CaptionWord>().equals(
          other.sourceWords,
          sourceWords,
        ) &&
        const ListEquality<CaptionCue>().equals(other.cues, cues) &&
        other.settings == settings;
  }

  @override
  int get hashCode => Object.hash(
    const ListEquality<CaptionWord>().hash(sourceWords),
    const ListEquality<CaptionCue>().hash(cues),
    settings,
  );
}
