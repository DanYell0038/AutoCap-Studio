import 'package:autocap_studio/core/utils/normalized_rect.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NormalizedRect', () {
    test('clamped keeps rect inside unit square with minSize', () {
      const r = NormalizedRect(left: -0.2, top: 0.95, width: 0.3, height: 0.2);
      final clamped = r.clamped();

      expect(clamped.left, 0.0);
      expect(clamped.top, closeTo(0.8, 1e-9));
      expect(clamped.width, 0.3);
      expect(clamped.height, 0.2);
      expect(clamped.right, closeTo(0.3, 1e-9));
      expect(clamped.bottom, closeTo(1.0, 1e-9));

      const tiny = NormalizedRect(left: 0.5, top: 0.5, width: 0.0, height: 0.0);
      expect(tiny.clamped().width, 0.01);
      expect(tiny.clamped().height, 0.01);
    });

    test('translate clamps cleanly at frame edges', () {
      const r = NormalizedRect(left: 0.7, top: 0.8, width: 0.2, height: 0.1);
      final moved = r.translate(0.5, 0.5);
      expect(moved.left, closeTo(0.8, 1e-9));
      expect(moved.top, closeTo(0.9, 1e-9));
      expect(moved.width, 0.2);
      expect(moved.height, 0.1);
    });

    test('toPixelRect maps cleanly to 1080p and 4K with even dimensions', () {
      const r = NormalizedRect(
        left: 0.76,
        top: 0.89,
        width: 0.22,
        height: 0.09,
      );

      final hd = r.toPixelRect(1920, 1080);
      expect(hd.x.isEven, isTrue);
      expect(hd.y.isEven, isTrue);
      expect(hd.width.isEven, isTrue);
      expect(hd.height.isEven, isTrue);
      expect(hd.right, lessThanOrEqualTo(1920));
      expect(hd.bottom, lessThanOrEqualTo(1080));

      final uhd = r.toPixelRect(3840, 2160);
      expect(uhd.x.isEven, isTrue);
      expect(uhd.y.isEven, isTrue);
      expect(uhd.width.isEven, isTrue);
      expect(uhd.height.isEven, isTrue);
      expect(uhd.right, lessThanOrEqualTo(3840));
      expect(uhd.bottom, lessThanOrEqualTo(2160));
      expect(uhd.width, greaterThan(hd.width));
    });

    test('toPixelRect floors odd values to even and enforces min size 2', () {
      const odd = NormalizedRect(
        left: 0.1003,
        top: 0.1009,
        width: 0.0001,
        height: 0.0001,
      );
      final px = odd.toPixelRect(1919, 1079);

      expect(px.x.isEven, isTrue);
      expect(px.y.isEven, isTrue);
      expect(px.width, 2);
      expect(px.height, 2);
      expect(px.right, lessThanOrEqualTo(1918));
      expect(px.bottom, lessThanOrEqualTo(1078));
    });

    test('toPixelRect handles full-frame and zero-size frames', () {
      const full = NormalizedRect(left: 0, top: 0, width: 1, height: 1);
      final px = full.toPixelRect(1921, 1081);
      expect(px, const PixelRect(x: 0, y: 0, width: 1920, height: 1080));

      expect(
        full.toPixelRect(0, 1080),
        const PixelRect(x: 0, y: 0, width: 0, height: 0),
      );
    });
  });
}
