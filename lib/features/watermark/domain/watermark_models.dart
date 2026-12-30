import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../../../core/utils/normalized_rect.dart';

/// Native FFmpeg watermark removal strategies.
enum WatermarkMode {
  smartClone('Smart Clone'),
  autoCornerCrop('Corner Crop'),
  edgeInpaint('Edge Inpaint'),
  privacyBlur('Privacy Blur');

  const WatermarkMode(this.label);

  final String label;
}

/// Sampling side for [WatermarkMode.smartClone] neighbor texture patching.
enum CloneSampleDirection {
  auto('Auto'),
  above('Above'),
  below('Below'),
  left('Left'),
  right('Right');

  const CloneSampleDirection(this.label);

  final String label;
}

/// One-click corner placement presets for watermark removal boxes.
enum WatermarkCorner {
  topLeft('Top-Left'),
  topRight('Top-Right'),
  bottomLeft('Bottom-Left'),
  bottomRight('Bottom-Right');

  const WatermarkCorner(this.label);

  final String label;

  static const double defaultWidth = 0.22;
  static const double defaultHeight = 0.09;
  static const double defaultMargin = 0.02;

  NormalizedRect presetRect() {
    final left = switch (this) {
      WatermarkCorner.topLeft || WatermarkCorner.bottomLeft => defaultMargin,
      WatermarkCorner.topRight ||
      WatermarkCorner.bottomRight => 1.0 - defaultWidth - defaultMargin,
    };
    final top = switch (this) {
      WatermarkCorner.topLeft || WatermarkCorner.topRight => defaultMargin,
      WatermarkCorner.bottomLeft ||
      WatermarkCorner.bottomRight => 1.0 - defaultHeight - defaultMargin,
    };
    return NormalizedRect(
      left: left,
      top: top,
      width: defaultWidth,
      height: defaultHeight,
    ).clamped();
  }
}

/// Single normalized watermark bounding box relative to the raw video frame.
@immutable
class WatermarkBox {
  const WatermarkBox({required this.id, required this.rect});

  final String id;
  final NormalizedRect rect;

  WatermarkBox copyWith({String? id, NormalizedRect? rect}) {
    return WatermarkBox(id: id ?? this.id, rect: rect ?? this.rect);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WatermarkBox && other.id == id && other.rect == rect;
  }

  @override
  int get hashCode => Object.hash(id, rect);
}

/// All watermark removal settings for the project.
@immutable
class WatermarkSettings {
  const WatermarkSettings({
    this.boxes = const [],
    this.mode = WatermarkMode.smartClone,
    this.cloneDirection = CloneSampleDirection.auto,
    this.grainMatch = true,
    this.edgeZoomPercent = 0.08,
    this.directionalCrop,
    this.showWireframes = true,
  });

  final List<WatermarkBox> boxes;
  final WatermarkMode mode;
  final CloneSampleDirection cloneDirection;

  /// Adds subtle localized film/sensor grain over `Edge Inpaint` (`delogo`)
  /// so the interpolated patch blends into natural footage.
  final bool grainMatch;

  /// Uniform crop-and-scale zoom factor (`0.0..0.25`) used when
  /// [directionalCrop] is null in [WatermarkMode.autoCornerCrop].
  final double edgeZoomPercent;

  /// Optional aspect-ratio-preserving directional crop (`width == height` in
  /// normalized frame space) computed by Auto-Crop to clear corner marks while
  /// losing half as much picture as centered zoom.
  final NormalizedRect? directionalCrop;

  /// Whether wireframe overlays are visible while paused (always auto-hidden
  /// during active playback).
  final bool showWireframes;

  WatermarkSettings copyWith({
    List<WatermarkBox>? boxes,
    WatermarkMode? mode,
    CloneSampleDirection? cloneDirection,
    bool? grainMatch,
    double? edgeZoomPercent,
    NormalizedRect? directionalCrop,
    bool clearDirectionalCrop = false,
    bool? showWireframes,
  }) {
    return WatermarkSettings(
      boxes: boxes ?? this.boxes,
      mode: mode ?? this.mode,
      cloneDirection: cloneDirection ?? this.cloneDirection,
      grainMatch: grainMatch ?? this.grainMatch,
      edgeZoomPercent: (edgeZoomPercent ?? this.edgeZoomPercent).clamp(
        0.0,
        0.25,
      ),
      directionalCrop: clearDirectionalCrop
          ? null
          : (directionalCrop ?? this.directionalCrop),
      showWireframes: showWireframes ?? this.showWireframes,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WatermarkSettings &&
        const ListEquality<WatermarkBox>().equals(other.boxes, boxes) &&
        other.mode == mode &&
        other.cloneDirection == cloneDirection &&
        other.grainMatch == grainMatch &&
        other.edgeZoomPercent == edgeZoomPercent &&
        other.directionalCrop == directionalCrop &&
        other.showWireframes == showWireframes;
  }

  @override
  int get hashCode => Object.hash(
    const ListEquality<WatermarkBox>().hash(boxes),
    mode,
    cloneDirection,
    grainMatch,
    edgeZoomPercent,
    directionalCrop,
    showWireframes,
  );
}
