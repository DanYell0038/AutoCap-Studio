import 'package:autocap_studio/core/theme/app_theme.dart';
import 'package:autocap_studio/core/utils/video_viewport_mapper.dart';
import 'package:autocap_studio/features/captions/domain/caption_models.dart';
import 'package:autocap_studio/features/captions/presentation/caption_overlay.dart';
import 'package:autocap_studio/features/project/presentation/shared/video_stage.dart';
import 'package:autocap_studio/features/watermark/domain/watermark_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Watermark corner presets & pixel mapping', () {
    test('all 4 corner presets map cleanly to even pixel coords at 1080p, 9:16, and 4K', () {
      const resolutions = <(int, int)>[
        (1920, 1080),
        (1080, 1920),
        (3840, 2160),
      ];

      for (final (w, h) in resolutions) {
        for (final corner in WatermarkCorner.values) {
          final norm = corner.presetRect();
          expect(norm.left, inInclusiveRange(0.0, 1.0));
          expect(norm.top, inInclusiveRange(0.0, 1.0));
          expect(norm.right, inInclusiveRange(0.0, 1.0));
          expect(norm.bottom, inInclusiveRange(0.0, 1.0));

          final px = norm.toPixelRect(w, h);
          expect(px.x.isEven, isTrue);
          expect(px.y.isEven, isTrue);
          expect(px.width.isEven, isTrue);
          expect(px.height.isEven, isTrue);
          expect(px.x, greaterThanOrEqualTo(0));
          expect(px.y, greaterThanOrEqualTo(0));
          expect(px.right, lessThanOrEqualTo(w));
          expect(px.bottom, lessThanOrEqualTo(h));
        }
      }
    });

    test(
      'letterboxed screen rect maps accurately back to raw frame pixels',
      () {
        final mapper = VideoViewportMapper(
          containerSize: const Size(1000, 1000),
          videoSize: const Size(1920, 1080),
        );

        final preset = WatermarkCorner.bottomRight.presetRect();
        final screenRect = mapper.normalizedRectToScreen(preset);
        // Screen rect must sit strictly inside videoRect, never in letterbox bars.
        expect(screenRect.top, greaterThanOrEqualTo(mapper.videoRect.top));
        expect(screenRect.bottom, lessThanOrEqualTo(mapper.videoRect.bottom));

        final roundTrip = mapper.screenRectToNormalized(screenRect);
        expect(roundTrip.left, closeTo(preset.left, 1e-6));
        expect(roundTrip.top, closeTo(preset.top, 1e-6));
        expect(roundTrip.width, closeTo(preset.width, 1e-6));
        expect(roundTrip.height, closeTo(preset.height, 1e-6));
      },
    );
  });

  group('Caption Y-drag snap guides', () {
    test('snaps magnetically to 50% center and 78% safe zone', () {
      final center = VideoStage.snapCaptionY(0.51);
      expect(center.y, 0.50);
      expect(center.snappedTo, 0.50);

      final safe = VideoStage.snapCaptionY(0.77);
      expect(safe.y, 0.78);
      expect(safe.snappedTo, 0.78);

      final free = VideoStage.snapCaptionY(0.32);
      expect(free.y, 0.32);
      expect(free.snappedTo, isNull);

      expect(VideoStage.snapCaptionY(-0.5).y, 0.05);
      expect(VideoStage.snapCaptionY(1.5).y, 0.95);
    });
  });

  testWidgets('all 6 CaptionOverlay styles render cleanly on single line', (
    tester,
  ) async {
    for (final style in CaptionStyleId.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildStudioTheme(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: CaptionOverlay(
                  cueKey: 'test_${style.name}',
                  words: const <String>['STUDIO', 'QUALITY'],
                  activeWordIndex: 1,
                  settings: CaptionSettings(styleId: style),
                  videoRectHeight: 600,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
