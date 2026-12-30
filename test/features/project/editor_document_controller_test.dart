import 'package:autocap_studio/features/captions/domain/caption_models.dart';
import 'package:autocap_studio/features/project/application/editor_document_controller.dart';
import 'package:autocap_studio/features/watermark/domain/watermark_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EditorDocumentController', () {
    test('caption settings support undo/redo and clamping', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final editor = container.read(editorHistoryProvider.notifier);

      editor.updateCaptionSettings((s) => s.copyWith(wordsPerCue: 9));
      expect(
        container.read(editorDocumentProvider).captions.settings.wordsPerCue,
        3,
      );

      editor.updateCaptionSettings((s) => s.copyWith(wordsPerCue: 0));
      expect(
        container.read(editorDocumentProvider).captions.settings.wordsPerCue,
        1,
      );

      editor.undo();
      expect(
        container.read(editorDocumentProvider).captions.settings.wordsPerCue,
        3,
      );

      editor.redo();
      expect(
        container.read(editorDocumentProvider).captions.settings.wordsPerCue,
        1,
      );
    });

    test('coalesces slider drag updates into a single undo step', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final editor = container.read(editorHistoryProvider.notifier);

      editor.updateCaptionSettings(
        (s) => s.copyWith(fontSize: 60),
        coalesceKey: 'font_size',
      );
      editor.updateCaptionSettings(
        (s) => s.copyWith(fontSize: 72),
        coalesceKey: 'font_size',
      );
      editor.endCoalescing();

      expect(
        container.read(editorDocumentProvider).captions.settings.fontSize,
        72,
      );
      editor.undo();
      expect(
        container.read(editorDocumentProvider).captions.settings.fontSize,
        const CaptionSettings().fontSize,
      );
    });

    test('watermark add, edgeZoom clamp, remove, and undo', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final editor = container.read(editorHistoryProvider.notifier);

      editor.addWatermarkBox(WatermarkCorner.bottomRight);
      expect(container.read(editorDocumentProvider).watermark.boxes.length, 1);

      final boxId = container
          .read(editorDocumentProvider)
          .watermark
          .boxes
          .first
          .id;
      editor.setEdgeZoomPercent(0.5);
      expect(
        container.read(editorDocumentProvider).watermark.edgeZoomPercent,
        0.25,
      );

      editor.removeWatermarkBox(boxId);
      expect(container.read(editorDocumentProvider).watermark.boxes, isEmpty);

      editor.undo();
      expect(container.read(editorDocumentProvider).watermark.boxes.length, 1);
    });

    test('timingOffset expands to [-5.0s, +5.0s] and syncCueToPlayhead computes exact delta', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final editor = container.read(editorHistoryProvider.notifier);

      editor.updateCaptionSettings(
        (s) => s.copyWith(timingOffset: const Duration(seconds: -8)),
      );
      expect(
        container.read(editorDocumentProvider).captions.settings.timingOffset,
        const Duration(seconds: -5),
      );

      editor.updateCaptionSettings(
        (s) => s.copyWith(timingOffset: const Duration(seconds: 7)),
      );
      expect(
        container.read(editorDocumentProvider).captions.settings.timingOffset,
        const Duration(seconds: 5),
      );

      // Reset offset and load source words starting at 2.00s.
      editor.updateCaptionSettings(
        (s) => s.copyWith(timingOffset: Duration.zero),
      );
      editor.setSourceWords(const <CaptionWord>[
        CaptionWord(
          text: 'Sync',
          start: Duration(milliseconds: 2000),
          end: Duration(milliseconds: 2400),
        ),
        CaptionWord(
          text: 'now',
          start: Duration(milliseconds: 2400),
          end: Duration(milliseconds: 2800),
        ),
      ]);

      final cue = container.read(syncedCuesProvider).first;
      // Playhead is at 1.84s when narrator speaks "Sync" -> delta = -0.16s.
      final applied = editor.syncCueToPlayhead(
        cue,
        const Duration(milliseconds: 1840),
      );
      expect(applied, const Duration(milliseconds: -160));
      expect(
        container.read(syncedCuesProvider).first.start,
        const Duration(milliseconds: 1840),
      );

      // Undo reverts sync in 1 step.
      editor.undo();
      expect(
        container.read(editorDocumentProvider).captions.settings.timingOffset,
        Duration.zero,
      );
    });
  });
}
