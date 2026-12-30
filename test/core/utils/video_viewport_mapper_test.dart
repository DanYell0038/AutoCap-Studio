import 'dart:ui';

import 'package:autocap_studio/core/utils/normalized_rect.dart';
import 'package:autocap_studio/core/utils/video_viewport_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VideoViewportMapper', () {
    test('letterboxes 16:9 video inside square container accurately', () {
      final mapper = VideoViewportMapper(
        containerSize: const Size(1000, 1000),
        videoSize: const Size(1920, 1080),
      );

      expect(mapper.isValid, isTrue);
      expect(mapper.videoRect.left, closeTo(0, 1e-9));
      expect(mapper.videoRect.top, closeTo(218.75, 1e-9));
      expect(mapper.videoRect.width, closeTo(1000, 1e-9));
      expect(mapper.videoRect.height, closeTo(562.5, 1e-9));

      final center = mapper.screenToNormalized(const Offset(500, 500));
      expect(center.dx, closeTo(0.5, 1e-9));
      expect(center.dy, closeTo(0.5, 1e-9));

      // Tap inside top letterbox bar clamps to y = 0.
      final bar = mapper.screenToNormalized(const Offset(500, 50));
      expect(bar.dy, 0.0);
    });

    test('pillarboxes 9:16 portrait video inside landscape container', () {
      final mapper = VideoViewportMapper(
        containerSize: const Size(1000, 500),
        videoSize: const Size(1080, 1920),
      );

      expect(mapper.videoRect.height, closeTo(500, 1e-9));
      expect(mapper.videoRect.width, closeTo(281.25, 1e-9));
      expect(mapper.videoRect.left, closeTo((1000 - 281.25) / 2, 1e-9));

      // Left pillarbox bar clamps to x = 0.
      expect(mapper.screenToNormalized(const Offset(10, 250)).dx, 0.0);
    });

    test('round-trips screen <-> normalized coordinates', () {
      final mapper = VideoViewportMapper(
        containerSize: const Size(1280, 700),
        videoSize: const Size(1920, 1080),
      );
      const original = Offset(612.4, 410.8);
      final roundTrip = mapper.normalizedToScreen(
        mapper.screenToNormalized(original),
      );

      expect(roundTrip.dx, closeTo(original.dx, 1e-9));
      expect(roundTrip.dy, closeTo(original.dy, 1e-9));
    });

    test('maps screen rect to normalized rect and 4K pixel rect', () {
      final mapper = VideoViewportMapper(
        containerSize: const Size(1000, 1000),
        videoSize: const Size(3840, 2160),
      );
      const screenRect = Rect.fromLTWH(500, 500, 250, 100);
      final norm = mapper.screenRectToNormalized(screenRect);
      final rebuilt = mapper.normalizedRectToScreen(norm);

      expect(rebuilt.left, closeTo(screenRect.left, 1e-9));
      expect(rebuilt.top, closeTo(screenRect.top, 1e-9));

      final px = norm.toPixelRect(3840, 2160);
      expect(px.x.isEven, isTrue);
      expect(px.y.isEven, isTrue);
      expect(px.width.isEven, isTrue);
      expect(px.height.isEven, isTrue);
      expect(px.right, lessThanOrEqualTo(3840));
      expect(px.bottom, lessThanOrEqualTo(2160));
    });

    test('handles zero sizes safely', () {
      final mapper = VideoViewportMapper(
        containerSize: Size.zero,
        videoSize: const Size(1920, 1080),
      );
      expect(mapper.isValid, isFalse);
      expect(mapper.videoRect, Rect.zero);
      expect(mapper.screenToNormalized(const Offset(10, 20)), Offset.zero);
      expect(mapper.normalizedToScreen(const Offset(0.5, 0.5)), Offset.zero);
      expect(
        mapper.normalizedRectToScreen(
          const NormalizedRect(left: 0.1, top: 0.1, width: 0.2, height: 0.2),
        ),
        Rect.zero,
      );
    });
  });
}
