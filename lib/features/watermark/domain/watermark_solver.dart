import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/utils/normalized_rect.dart';
import 'watermark_models.dart';

/// Resolved neighbor sample source rectangle and direction for `Smart Clone`.
@immutable
class ClonePatchSolution {
  const ClonePatchSolution({
    required this.sourceRect,
    required this.resolvedDirection,
    required this.featherPx,
  });

  final PixelRect sourceRect;
  final CloneSampleDirection resolvedDirection;
  final int featherPx;
}

/// Pure-Dart geometric solver for `Smart Clone` neighbor sampling, feathered
/// border sizing, and minimal-loss directional `Auto Corner Crop`.
abstract final class WatermarkSolver {
  /// Computes a lightweight soft-edge feather radius (~15% of min box side,
  /// clamped to `2..12px`) so cloned texture blends without a rectangular seam.
  static int computeFeatherPx(PixelRect box) {
    final minSide = math.min(box.width, box.height);
    return (minSide * 0.15).round().clamp(2, 12);
  }

  /// Strictly clamps any [PixelRect] inside `[0, frameWidth]` x `[0, frameHeight]`
  /// with minimum safe dimensions (`>= minSize`, defaulting to `2px`) so FFmpeg
  /// `crop` / `overlay` / `boxblur` filters can never receive out-of-bounds or
  /// zero-sized coordinates.
  static PixelRect clampBoxToFrame(
    PixelRect rect, {
    required int frameWidth,
    required int frameHeight,
    int minSize = 2,
  }) {
    if (frameWidth <= 0 || frameHeight <= 0) {
      return const PixelRect(x: 0, y: 0, width: 2, height: 2);
    }
    final safeMinW = math.min(math.max(1, minSize), frameWidth);
    final safeMinH = math.min(math.max(1, minSize), frameHeight);
    final w = rect.width.clamp(safeMinW, frameWidth);
    final h = rect.height.clamp(safeMinH, frameHeight);
    final x = rect.x.clamp(0, frameWidth - w);
    final y = rect.y.clamp(0, frameHeight - h);
    return PixelRect(x: x, y: y, width: w, height: h);
  }

  /// Resolves a clean, strictly in-frame, non-overlapping neighbor sample
  /// rectangle of the exact same size as [target] for `Smart Clone`.
  ///
  /// Returns `null` if [target] is too large to fit a non-overlapping neighbor
  /// anywhere inside `[frameWidth] x [frameHeight]` (signaling fallback to
  /// `Edge Inpaint` / `delogo`).
  static ClonePatchSolution? resolveCloneSource(
    PixelRect target, {
    required int frameWidth,
    required int frameHeight,
    CloneSampleDirection preferred = CloneSampleDirection.auto,
  }) {
    if (frameWidth < 4 || frameHeight < 4) {
      return null;
    }

    final safeTarget = clampBoxToFrame(
      target,
      frameWidth: frameWidth,
      frameHeight: frameHeight,
    );
    if (safeTarget.width >= frameWidth || safeTarget.height >= frameHeight) {
      return null;
    }

    final candidates = _buildNonOverlappingCandidates(
      safeTarget,
      frameWidth: frameWidth,
      frameHeight: frameHeight,
    );
    if (candidates.isEmpty) {
      return null;
    }

    final feather = computeFeatherPx(safeTarget);

    // Honor explicit user direction if it fits cleanly without overlapping.
    if (preferred != CloneSampleDirection.auto &&
        candidates.containsKey(preferred)) {
      return ClonePatchSolution(
        sourceRect: candidates[preferred]!,
        resolvedDirection: preferred,
        featherPx: feather,
      );
    }

    // Auto selection: pick the valid in-frame side with maximum inward
    // clearance from the nearest frame edge (preferring vertical sampling for
    // wide horizontal banners, horizontal sampling for tall vertical marks).
    final isWide = safeTarget.width >= safeTarget.height;
    CloneSampleDirection? bestDir;
    double bestScore = -1;

    for (final entry in candidates.entries) {
      final dir = entry.key;
      final rect = entry.value;
      // Clearance from edges for the sampled patch.
      final clearance = switch (dir) {
        CloneSampleDirection.above => safeTarget.y.toDouble() / frameHeight,
        CloneSampleDirection.below =>
          (frameHeight - safeTarget.bottom).toDouble() / frameHeight,
        CloneSampleDirection.left => safeTarget.x.toDouble() / frameWidth,
        CloneSampleDirection.right =>
          (frameWidth - safeTarget.right).toDouble() / frameWidth,
        CloneSampleDirection.auto => 0.0,
      };
      // Prefer sampling across the shorter dimension (e.g., Above/Below a wide
      // bottom-right logo samples immediately adjacent clean background).
      final axisBonus =
          (isWide &&
                  (dir == CloneSampleDirection.above ||
                      dir == CloneSampleDirection.below)) ||
              (!isWide &&
                  (dir == CloneSampleDirection.left ||
                      dir == CloneSampleDirection.right))
          ? 0.20
          : 0.0;
      final score = clearance + axisBonus;
      if (score > bestScore && rect.width == safeTarget.width) {
        bestScore = score;
        bestDir = dir;
      }
    }

    if (bestDir == null) return null;
    return ClonePatchSolution(
      sourceRect: candidates[bestDir]!,
      resolvedDirection: bestDir,
      featherPx: feather,
    );
  }

  /// Resolves the normalized sample rectangle for live preview display.
  static ({NormalizedRect source, CloneSampleDirection direction})?
  resolveNormalizedClonePreview(
    NormalizedRect target, {
    CloneSampleDirection preferred = CloneSampleDirection.auto,
  }) {
    const refW = 1000;
    const refH = 1000;
    final px = target.toPixelRect(refW, refH, even: false);
    final sol = resolveCloneSource(
      px,
      frameWidth: refW,
      frameHeight: refH,
      preferred: preferred,
    );
    if (sol == null) return null;
    return (
      source: NormalizedRect(
        left: sol.sourceRect.x / refW,
        top: sol.sourceRect.y / refH,
        width: sol.sourceRect.width / refW,
        height: sol.sourceRect.height / refH,
      ).clamped(minSize: 0),
      direction: sol.resolvedDirection,
    );
  }

  /// Calculates the minimal aspect-ratio-preserving directional crop (`width ==
  /// height` in normalized space) anchored away from [boxes] so corner/edge
  /// watermarks are pushed completely out of frame while losing roughly half
  /// as much picture as centered uniform zoom.
  ///
  /// Returns `null` if [boxes] is empty.
  static NormalizedRect? computeAutoCornerCrop(
    List<WatermarkBox> boxes, {
    double safetyMargin = 0.01,
    double minKeepRatio = 0.70,
  }) {
    if (boxes.isEmpty) return null;

    var trimLeft = 0.0;
    var trimRight = 0.0;
    var trimTop = 0.0;
    var trimBottom = 0.0;

    for (final box in boxes) {
      final r = box.rect.clamped();
      // Cost of clearing this box from each of the 4 frame edges.
      final costLeft = (r.right + safetyMargin).clamp(0.0, 0.5);
      final costRight = (1.0 - r.left + safetyMargin).clamp(0.0, 0.5);
      final costTop = (r.bottom + safetyMargin).clamp(0.0, 0.5);
      final costBottom = (1.0 - r.top + safetyMargin).clamp(0.0, 0.5);

      final minH = math.min(costLeft, costRight);
      final minV = math.min(costTop, costBottom);

      if (minV <= minH) {
        if (costTop <= costBottom) {
          trimTop = math.max(trimTop, costTop);
        } else {
          trimBottom = math.max(trimBottom, costBottom);
        }
      } else {
        if (costLeft <= costRight) {
          trimLeft = math.max(trimLeft, costLeft);
        } else {
          trimRight = math.max(trimRight, costRight);
        }
      }
    }

    final availW = (1.0 - trimLeft - trimRight).clamp(minKeepRatio, 1.0);
    final availH = (1.0 - trimTop - trimBottom).clamp(minKeepRatio, 1.0);
    // Aspect-ratio-preserving crop has identical normalized width & height.
    final keep = math.min(availW, availH).clamp(minKeepRatio, 0.99);

    // Anchor opposite the trimmed edge(s); if neither edge on an axis was
    // trimmed, bias opposite the average box center so corner watermarks stay
    // pushed out cleanly.
    double left;
    if (trimLeft > 0 && trimRight == 0) {
      left = (1.0 - keep).clamp(0.0, 1.0 - keep);
    } else if (trimRight > 0 && trimLeft == 0) {
      left = 0.0;
    } else if (trimLeft > 0 && trimRight > 0) {
      left = trimLeft.clamp(0.0, 1.0 - keep);
    } else {
      final avgX =
          boxes.map((b) => b.rect.centerX).reduce((a, b) => a + b) /
          boxes.length;
      left = avgX >= 0.5 ? 0.0 : (1.0 - keep);
    }

    double top;
    if (trimTop > 0 && trimBottom == 0) {
      top = (1.0 - keep).clamp(0.0, 1.0 - keep);
    } else if (trimBottom > 0 && trimTop == 0) {
      top = 0.0;
    } else if (trimTop > 0 && trimBottom > 0) {
      top = trimTop.clamp(0.0, 1.0 - keep);
    } else {
      final avgY =
          boxes.map((b) => b.rect.centerY).reduce((a, b) => a + b) /
          boxes.length;
      top = avgY >= 0.5 ? 0.0 : (1.0 - keep);
    }

    return NormalizedRect(
      left: left,
      top: top,
      width: keep,
      height: keep,
    ).clamped(minSize: minKeepRatio);
  }

  static Map<CloneSampleDirection, PixelRect> _buildNonOverlappingCandidates(
    PixelRect target, {
    required int frameWidth,
    required int frameHeight,
  }) {
    final out = <CloneSampleDirection, PixelRect>{};
    final w = target.width;
    final h = target.height;
    final clampedX = target.x.clamp(0, frameWidth - w);
    final clampedY = target.y.clamp(0, frameHeight - h);

    // Above: y = target.y - h (strictly non-overlapping when target.y >= h)
    if (target.y >= h) {
      out[CloneSampleDirection.above] = PixelRect(
        x: clampedX,
        y: (target.y - h).clamp(0, frameHeight - h),
        width: w,
        height: h,
      );
    }
    // Below: y = target.bottom
    if (target.bottom + h <= frameHeight) {
      out[CloneSampleDirection.below] = PixelRect(
        x: clampedX,
        y: target.bottom,
        width: w,
        height: h,
      );
    }
    // Left: x = target.x - w
    if (target.x >= w) {
      out[CloneSampleDirection.left] = PixelRect(
        x: (target.x - w).clamp(0, frameWidth - w),
        y: clampedY,
        width: w,
        height: h,
      );
    }
    // Right: x = target.right
    if (target.right + w <= frameWidth) {
      out[CloneSampleDirection.right] = PixelRect(
        x: target.right,
        y: clampedY,
        width: w,
        height: h,
      );
    }

    return out;
  }
}
