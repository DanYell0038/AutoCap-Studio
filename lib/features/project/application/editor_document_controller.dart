import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/history_stack.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/utils/normalized_rect.dart';
import '../../captions/domain/caption_models.dart';
import '../../captions/domain/caption_sanitizer.dart';
import '../../watermark/domain/watermark_models.dart';
import '../../watermark/domain/watermark_solver.dart';
import 'playback_controller.dart';
import 'project_controller.dart';

/// Combined undoable document covering caption and watermark edits.
@immutable
class EditorDocument {
  const EditorDocument({
    this.captions = const CaptionTrack(),
    this.watermark = const WatermarkSettings(),
  });

  final CaptionTrack captions;
  final WatermarkSettings watermark;

  EditorDocument copyWith({
    CaptionTrack? captions,
    WatermarkSettings? watermark,
  }) {
    return EditorDocument(
      captions: captions ?? this.captions,
      watermark: watermark ?? this.watermark,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EditorDocument &&
        other.captions == captions &&
        other.watermark == watermark;
  }

  @override
  int get hashCode => Object.hash(captions, watermark);
}

/// Manages undo/redo history for caption and watermark edits.
class EditorDocumentController extends Notifier<HistoryStack<EditorDocument>> {
  @override
  HistoryStack<EditorDocument> build() {
    return const HistoryStack<EditorDocument>(present: EditorDocument());
  }

  EditorDocument get _current => state.present;

  void updateCaptionSettings(
    CaptionSettings Function(CaptionSettings current) transform, {
    String? coalesceKey,
  }) {
    final nextSettings = transform(_current.captions.settings);
    final nextDoc = _current.copyWith(
      captions: _current.captions.copyWith(settings: nextSettings),
    );
    state = state.push(nextDoc, coalesceKey: coalesceKey);
  }

  /// Stores freshly transcribed (or imported) words in 1.0x source-clip space.
  ///
  /// Cues are dynamically chunked and speed-synced via [syncedCuesProvider], so
  /// changing global playback speed or toggling 1/2/3 words per cue updates
  /// immediately without re-running transcription.
  void setSourceWords(List<CaptionWord> words) {
    final cleanWords = CaptionSanitizer.sanitizeWords(words);
    final nextDoc = _current.copyWith(
      captions: _current.captions.copyWith(
        sourceWords: cleanWords,
        cues: const <CaptionCue>[],
      ),
    );
    state = state.push(nextDoc);
  }

  /// Directly sets manual cues (also populates `sourceWords` at current speed).
  void setCues(List<CaptionCue> cues) {
    final sanitized = CaptionSanitizer.sanitizeCues(
      cues,
      maxWordsPerCue: _current.captions.settings.wordsPerCue,
    );
    final project = ref.read(projectControllerProvider);
    final offset = _current.captions.settings.timingOffset;
    final wordsInSource = <CaptionWord>[
      for (final cue in sanitized)
        for (final w in cue.words)
          CaptionWord(
            text: w.text,
            start: CaptionSanitizer.outputToSourceTime(
              outputTime: w.start,
              playbackSpeed: project.playbackSpeed,
              timingOffset: offset,
            ),
            end: CaptionSanitizer.outputToSourceTime(
              outputTime: w.end,
              playbackSpeed: project.playbackSpeed,
              timingOffset: offset,
            ),
          ),
    ];

    final nextDoc = _current.copyWith(
      captions: _current.captions.copyWith(
        sourceWords: CaptionSanitizer.sanitizeWords(wordsInSource),
        cues: sanitized,
      ),
    );
    state = state.push(nextDoc);
  }

  /// Edits a single word inside the currently synced cues and converts its
  /// output timestamps back into 1.0x source-clip space so subsequent speed
  /// changes preserve the edit.
  void updateCueWords(
    CaptionCue originalCue,
    List<CaptionWord> updatedOutputWords,
  ) {
    final project = ref.read(projectControllerProvider);
    final settings = _current.captions.settings;
    final currentCues = ref.read(syncedCuesProvider);

    final rebuiltWords = <CaptionWord>[];
    for (final cue in currentCues) {
      final wordsForCue = cue.id == originalCue.id
          ? updatedOutputWords
          : cue.words;
      for (final w in wordsForCue) {
        final text = w.text.trim();
        if (text.isEmpty) continue;
        final srcStart = CaptionSanitizer.outputToSourceTime(
          outputTime: w.start,
          playbackSpeed: project.playbackSpeed,
          timingOffset: settings.timingOffset,
        );
        final srcEnd = CaptionSanitizer.outputToSourceTime(
          outputTime: w.end,
          playbackSpeed: project.playbackSpeed,
          timingOffset: settings.timingOffset,
        );
        rebuiltWords.add(
          CaptionWord(
            text: text,
            start: srcStart,
            end: srcEnd > srcStart
                ? srcEnd
                : srcStart + CaptionSanitizer.minTokenDuration,
          ),
        );
      }
    }

    setSourceWords(rebuiltWords);
  }

  void deleteCue(CaptionCue target) {
    updateCueWords(target, const <CaptionWord>[]);
  }

  /// Nudges global caption timing offset by [delta] (clamped to `[-5.0s, +5.0s]`).
  void nudgeTimingOffset(Duration delta) {
    updateCaptionSettings(
      (s) => s.copyWith(timingOffset: s.timingOffset + delta),
    );
  }

  /// Computes the global `timingOffset` that aligns [cue]'s first word exactly
  /// with [playheadPosition] and commits it as a single undoable step.
  /// Returns the newly applied offset.
  Duration syncCueToPlayhead(CaptionCue cue, Duration playheadPosition) {
    final currentOffset = _current.captions.settings.timingOffset;
    // Recover unshifted cue start at current playback speed.
    final rawCueStart = cue.start - currentOffset;
    final nextOffset = CaptionSanitizer.computeSyncToPlayheadOffset(
      playheadPosition: playheadPosition,
      rawCueStartAtSpeed: rawCueStart,
    );
    updateCaptionSettings((s) => s.copyWith(timingOffset: nextOffset));
    return nextOffset;
  }

  void clearCaptions() {
    if (_current.captions.sourceWords.isEmpty &&
        _current.captions.cues.isEmpty) {
      return;
    }
    state = state.push(
      _current.copyWith(
        captions: _current.captions.copyWith(
          sourceWords: const <CaptionWord>[],
          cues: const <CaptionCue>[],
        ),
      ),
    );
  }

  void addWatermarkBox(WatermarkCorner corner) {
    final box = WatermarkBox(id: newId('wm'), rect: corner.presetRect());
    final updatedBoxes = List<WatermarkBox>.unmodifiable(<WatermarkBox>[
      ..._current.watermark.boxes,
      box,
    ]);
    state = state.push(
      _current.copyWith(
        watermark: _current.watermark.copyWith(boxes: updatedBoxes),
      ),
    );
  }

  void applyCornerPreset(String id, WatermarkCorner corner) {
    final updatedBoxes = _current.watermark.boxes
        .map(
          (box) => box.id == id ? box.copyWith(rect: corner.presetRect()) : box,
        )
        .toList();
    state = state.push(
      _current.copyWith(
        watermark: _current.watermark.copyWith(
          boxes: List<WatermarkBox>.unmodifiable(updatedBoxes),
        ),
      ),
    );
  }

  void updateWatermarkBox(
    String id,
    NormalizedRect rect, {
    String? coalesceKey,
  }) {
    final clamped = rect.clamped();
    final updatedBoxes = _current.watermark.boxes
        .map((box) => box.id == id ? box.copyWith(rect: clamped) : box)
        .toList();
    state = state.push(
      _current.copyWith(
        watermark: _current.watermark.copyWith(
          boxes: List<WatermarkBox>.unmodifiable(updatedBoxes),
        ),
      ),
      coalesceKey: coalesceKey,
    );
  }

  void removeWatermarkBox(String id) {
    final updatedBoxes = _current.watermark.boxes
        .where((box) => box.id != id)
        .toList();
    if (updatedBoxes.length == _current.watermark.boxes.length) return;
    state = state.push(
      _current.copyWith(
        watermark: _current.watermark.copyWith(
          boxes: List<WatermarkBox>.unmodifiable(updatedBoxes),
        ),
      ),
    );
  }

  void setWatermarkMode(WatermarkMode mode) {
    state = state.push(
      _current.copyWith(watermark: _current.watermark.copyWith(mode: mode)),
    );
  }

  void setCloneDirection(CloneSampleDirection direction) {
    state = state.push(
      _current.copyWith(
        watermark: _current.watermark.copyWith(cloneDirection: direction),
      ),
    );
  }

  void setGrainMatch(bool enabled) {
    state = state.push(
      _current.copyWith(
        watermark: _current.watermark.copyWith(grainMatch: enabled),
      ),
    );
  }

  void setShowWireframes(bool show) {
    state = state.push(
      _current.copyWith(
        watermark: _current.watermark.copyWith(showWireframes: show),
      ),
    );
  }

  /// Computes the minimal directional corner crop that clears all current
  /// watermark boxes and switches mode to [WatermarkMode.autoCornerCrop].
  /// Returns `true` if a directional crop was computed and applied.
  bool applyAutoCornerCrop() {
    final crop = WatermarkSolver.computeAutoCornerCrop(
      _current.watermark.boxes,
    );
    if (crop == null) return false;
    state = state.push(
      _current.copyWith(
        watermark: _current.watermark.copyWith(
          mode: WatermarkMode.autoCornerCrop,
          directionalCrop: crop,
        ),
      ),
    );
    return true;
  }

  void clearDirectionalCrop() {
    if (_current.watermark.directionalCrop == null) return;
    state = state.push(
      _current.copyWith(
        watermark: _current.watermark.copyWith(clearDirectionalCrop: true),
      ),
    );
  }

  void setEdgeZoomPercent(double percent, {String? coalesceKey}) {
    state = state.push(
      _current.copyWith(
        watermark: _current.watermark.copyWith(
          edgeZoomPercent: percent,
          clearDirectionalCrop: true,
        ),
      ),
      coalesceKey: coalesceKey,
    );
  }

  void undo() {
    state = state.undo();
  }

  void redo() {
    state = state.redo();
  }

  void endCoalescing() {
    state = state.endCoalescing();
  }
}

final editorHistoryProvider =
    NotifierProvider<EditorDocumentController, HistoryStack<EditorDocument>>(
      EditorDocumentController.new,
    );

final editorDocumentProvider = Provider<EditorDocument>(
  (ref) => ref.watch(editorHistoryProvider).present,
);

/// Live, sanitized, speed-synced single-line cues derived from
/// `CaptionTrack.sourceWords`, `CaptionSettings`, and `Project.playbackSpeed`.
final syncedCuesProvider = Provider<List<CaptionCue>>((ref) {
  final track = ref.watch(editorDocumentProvider.select((d) => d.captions));
  final playbackSpeed = ref.watch(
    projectControllerProvider.select((p) => p.playbackSpeed),
  );
  final maxOut = ref.watch(
    projectControllerProvider.select(
      (p) => p.clips.isEmpty ? null : p.outputDuration,
    ),
  );

  if (track.sourceWords.isNotEmpty) {
    return CaptionSanitizer.buildCuesFromSourceWords(
      sourceWords: track.sourceWords,
      playbackSpeed: playbackSpeed,
      wordsPerCue: track.settings.wordsPerCue,
      timingOffset: track.settings.timingOffset,
      maxOutputDuration: maxOut,
    );
  }

  if (track.cues.isEmpty) return const <CaptionCue>[];
  return CaptionSanitizer.sanitizeCues(
    track.cues,
    maxWordsPerCue: track.settings.wordsPerCue,
    timingOffset: track.settings.timingOffset,
  );
});

/// Returns the single cue visible at the current playhead timestamp (and its
/// active word index), or `null` during silence.
final activeCaptionStateProvider =
    Provider<({CaptionCue cue, int activeWordIndex})?>((ref) {
      final cues = ref.watch(syncedCuesProvider);
      final position = ref.watch(
        playbackControllerProvider.select((p) => p.position),
      );
      final cue = CaptionSanitizer.activeCueAt(cues, position);
      if (cue == null) return null;
      final wordIndex = CaptionSanitizer.activeWordIndexAt(cue, position);
      return (cue: cue, activeWordIndex: wordIndex);
    });
