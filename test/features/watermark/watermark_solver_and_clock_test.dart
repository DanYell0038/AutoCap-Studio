import 'package:autocap_studio/core/utils/normalized_rect.dart';
import 'package:autocap_studio/features/project/domain/interpolated_playback_clock.dart';
import 'package:autocap_studio/features/watermark/domain/watermark_models.dart';
import 'package:autocap_studio/features/watermark/domain/watermark_solver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WatermarkSolver Smart Clone & Auto Corner Crop', () {
    test('picks clean non-overlapping in-frame neighbor for Bottom-Right watermark', () {
      const target = PixelRect(x: 1460, y: 960, width: 420, height: 96);
      final sol = WatermarkSolver.resolveCloneSource(
        target,
        frameWidth: 1920,
        frameHeight: 1080,
      );

      expect(sol, isNotNull);
      expect(sol!.resolvedDirection, CloneSampleDirection.above);
      expect(sol.sourceRect.width, target.width);
      expect(sol.sourceRect.height, target.height);
      expect(sol.sourceRect.x, inInclusiveRange(0, 1920 - target.width));
      expect(sol.sourceRect.y, inInclusiveRange(0, 1080 - target.height));
      // Strictly non-overlapping: source bottom <= target top
      expect(sol.sourceRect.bottom, lessThanOrEqualTo(target.y));
      expect(sol.featherPx, inInclusiveRange(2, 12));
    });

    test('honors explicit direction when in-frame and falls back to null for huge box', () {
      const target = PixelRect(x: 500, y: 500, width: 200, height: 80);
      final leftSol = WatermarkSolver.resolveCloneSource(
        target,
        frameWidth: 1920,
        frameHeight: 1080,
        preferred: CloneSampleDirection.left,
      );
      expect(leftSol?.resolvedDirection, CloneSampleDirection.left);
      expect(leftSol?.sourceRect.right, lessThanOrEqualTo(target.x));

      // Box covering 70% of both width & height has no non-overlapping neighbor.
      const huge = PixelRect(x: 200, y: 100, width: 1400, height: 800);
      expect(
        WatermarkSolver.resolveCloneSource(
          huge,
          frameWidth: 1920,
          frameHeight: 1080,
        ),
        isNull,
      );
    });

    test('computeAutoCornerCrop clears Bottom-Right watermark while losing half as much picture', () {
      final brBox = WatermarkBox(
        id: 'br',
        rect: WatermarkCorner.bottomRight.presetRect(),
      );
      final crop = WatermarkSolver.computeAutoCornerCrop(<WatermarkBox>[brBox]);

      expect(crop, isNotNull);
      // Aspect-ratio-preserving: normalized width == normalized height.
      expect(crop!.width, closeTo(crop.height, 1e-6));
      // Anchored to top-left (away from bottom-right corner!).
      expect(crop.left, closeTo(0.0, 1e-6));
      expect(crop.top, closeTo(0.0, 1e-6));
      // Strictly clears the watermark top (0.89) while retaining ~88% (> 76% centered zoom).
      expect(crop.bottom, lessThanOrEqualTo(brBox.rect.top));
      expect(crop.width, greaterThan(0.85));
    });
  });

  group('InterpolatedPlaybackClock', () {
    test(
      'interpolates smoothly at 60fps and reconciles only past 40ms drift',
      () {
        final clock = InterpolatedPlaybackClock();
        const maxDur = Duration(seconds: 30);

        clock.anchor(
          timelinePosition: const Duration(seconds: 2),
          nowUs: 1000000,
          playbackSpeed: 1.2,
          isRunning: true,
        );

        // 16ms later -> 2.016s
        expect(
          clock.sample(nowUs: 1016000, maxDuration: maxDur),
          const Duration(milliseconds: 2016),
        );

        // Incoming coarse stream position within 40ms (e.g. 20ms drift) does NOT jump.
        final ignoredSmallDrift = clock.reconcile(
          streamOutputPosition: const Duration(milliseconds: 2000),
          nowUs: 1020000,
          maxDuration: maxDur,
        );
        expect(ignoredSmallDrift, isFalse);

        // Drift > 40ms (e.g. 120ms behind after buffering) re-anchors immediately.
        final correctedLargeDrift = clock.reconcile(
          streamOutputPosition: const Duration(milliseconds: 2000),
          nowUs: 1120000,
          maxDuration: maxDur,
        );
        expect(correctedLargeDrift, isTrue);
        expect(
          clock.sample(nowUs: 1120000, maxDuration: maxDur),
          const Duration(seconds: 2),
        );

        // When paused, position holds steady regardless of wall-clock progression.
        clock.anchor(
          timelinePosition: const Duration(seconds: 5),
          nowUs: 2000000,
          playbackSpeed: 1.0,
          isRunning: false,
        );
        expect(
          clock.sample(nowUs: 5000000, maxDuration: maxDur),
          const Duration(seconds: 5),
        );
      },
    );
  });
}
