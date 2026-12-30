import 'package:flutter/foundation.dart';

/// Integer pixel rectangle inside a video frame.
@immutable
class PixelRect {
  const PixelRect({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final int x;
  final int y;
  final int width;
  final int height;

  int get right => x + width;
  int get bottom => y + height;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PixelRect &&
        other.x == x &&
        other.y == y &&
        other.width == width &&
        other.height == height;
  }

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() => 'PixelRect(x: $x, y: $y, w: $width, h: $height)';
}

/// Rectangle expressed in normalized coordinates (`0.0..1.0`) relative to the
/// raw video frame, independent of display letterboxing or export resolution.
@immutable
class NormalizedRect {
  const NormalizedRect({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  factory NormalizedRect.fromLTRB(
    double left,
    double top,
    double right,
    double bottom,
  ) {
    return NormalizedRect(
      left: left,
      top: top,
      width: right - left,
      height: bottom - top,
    );
  }

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;
  double get centerX => left + width / 2;
  double get centerY => top + height / 2;

  /// Clamps position and dimensions so the rectangle stays completely inside
  /// the unit square `[0, 1] x [0, 1]` with at least [minSize].
  NormalizedRect clamped({double minSize = 0.01}) {
    final safeMin = minSize.clamp(0.0, 1.0);
    final w = width.clamp(safeMin, 1.0);
    final h = height.clamp(safeMin, 1.0);
    final l = left.clamp(0.0, 1.0 - w);
    final t = top.clamp(0.0, 1.0 - h);
    return NormalizedRect(left: l, top: t, width: w, height: h);
  }

  /// Translates by ([dx], [dy]) and clamps inside the unit square preserving
  /// current size (up to 1.0).
  NormalizedRect translate(double dx, double dy) {
    return NormalizedRect(
      left: left + dx,
      top: top + dy,
      width: width,
      height: height,
    ).clamped(minSize: 0);
  }

  /// Maps this normalized rect to integer pixel coordinates in a
  /// `[frameWidth] x [frameHeight]` video frame.
  ///
  /// When [even] is true, coordinates and dimensions are floored to even
  /// integers (`(v ~/ 2) * 2`) while ensuring width/height >= 2 and staying
  /// strictly within frame bounds.
  PixelRect toPixelRect(int frameWidth, int frameHeight, {bool even = true}) {
    if (frameWidth <= 0 || frameHeight <= 0) {
      return const PixelRect(x: 0, y: 0, width: 0, height: 0);
    }

    final norm = clamped(minSize: 0);
    final maxW = even ? (frameWidth ~/ 2) * 2 : frameWidth;
    final maxH = even ? (frameHeight ~/ 2) * 2 : frameHeight;

    int x = (norm.left * frameWidth).round();
    int y = (norm.top * frameHeight).round();
    int w = (norm.width * frameWidth).round();
    int h = (norm.height * frameHeight).round();

    if (even) {
      x = (x ~/ 2) * 2;
      y = (y ~/ 2) * 2;
      w = (w ~/ 2) * 2;
      h = (h ~/ 2) * 2;
    }

    final minW = maxW < 2 ? maxW : 2;
    final minH = maxH < 2 ? maxH : 2;

    w = w.clamp(minW, maxW);
    h = h.clamp(minH, maxH);
    x = x.clamp(0, maxW - w);
    y = y.clamp(0, maxH - h);

    if (even) {
      x = (x ~/ 2) * 2;
      y = (y ~/ 2) * 2;
      w = (w ~/ 2) * 2;
      h = (h ~/ 2) * 2;
    }

    return PixelRect(x: x, y: y, width: w, height: h);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is NormalizedRect &&
        other.left == left &&
        other.top == top &&
        other.width == width &&
        other.height == height;
  }

  @override
  int get hashCode => Object.hash(left, top, width, height);

  @override
  String toString() =>
      'NormalizedRect(l: ${left.toStringAsFixed(3)}, '
      't: ${top.toStringAsFixed(3)}, '
      'w: ${width.toStringAsFixed(3)}, '
      'h: ${height.toStringAsFixed(3)})';
}
