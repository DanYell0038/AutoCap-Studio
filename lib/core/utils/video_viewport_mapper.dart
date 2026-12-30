import 'dart:math' as math;
import 'dart:ui';

import 'normalized_rect.dart';

/// Converts between display container coordinates and normalized (`0..1`)
/// raw-video coordinates, accounting for `BoxFit.contain` letterboxing or
/// pillarboxing.
class VideoViewportMapper {
  VideoViewportMapper({required this.containerSize, required this.videoSize})
    : videoRect = _computeVideoRect(containerSize, videoSize);

  final Size containerSize;
  final Size videoSize;
  final Rect videoRect;

  bool get isValid => videoRect.width > 0 && videoRect.height > 0;

  static Rect _computeVideoRect(Size container, Size video) {
    if (container.width <= 0 ||
        container.height <= 0 ||
        video.width <= 0 ||
        video.height <= 0) {
      return Rect.zero;
    }

    final scale = math.min(
      container.width / video.width,
      container.height / video.height,
    );
    final fittedW = video.width * scale;
    final fittedH = video.height * scale;
    final left = (container.width - fittedW) / 2;
    final top = (container.height - fittedH) / 2;
    return Rect.fromLTWH(left, top, fittedW, fittedH);
  }

  /// Maps a point in container coordinates to a normalized point clamped to
  /// `[0, 1] x [0, 1]`.
  Offset screenToNormalized(Offset point) {
    if (!isValid) {
      return Offset.zero;
    }
    final nx = ((point.dx - videoRect.left) / videoRect.width).clamp(0.0, 1.0);
    final ny = ((point.dy - videoRect.top) / videoRect.height).clamp(0.0, 1.0);
    return Offset(nx, ny);
  }

  /// Maps a normalized point (`0..1`) back to container coordinates.
  Offset normalizedToScreen(Offset normalized) {
    if (!isValid) {
      return Offset.zero;
    }
    return Offset(
      videoRect.left + normalized.dx * videoRect.width,
      videoRect.top + normalized.dy * videoRect.height,
    );
  }

  /// Maps a [NormalizedRect] to a display [Rect] inside the container.
  Rect normalizedRectToScreen(NormalizedRect rect) {
    if (!isValid) {
      return Rect.zero;
    }
    return Rect.fromLTWH(
      videoRect.left + rect.left * videoRect.width,
      videoRect.top + rect.top * videoRect.height,
      rect.width * videoRect.width,
      rect.height * videoRect.height,
    );
  }

  /// Maps a display [Rect] in container coordinates to a clamped
  /// [NormalizedRect] inside the raw video frame.
  NormalizedRect screenRectToNormalized(Rect rect) {
    if (!isValid) {
      return const NormalizedRect(left: 0, top: 0, width: 0, height: 0);
    }
    final topLeft = screenToNormalized(rect.topLeft);
    final bottomRight = screenToNormalized(rect.bottomRight);
    return NormalizedRect.fromLTRB(
      topLeft.dx,
      topLeft.dy,
      bottomRight.dx,
      bottomRight.dy,
    ).clamped(minSize: 0);
  }
}
