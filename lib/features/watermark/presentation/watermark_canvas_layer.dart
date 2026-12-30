import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/normalized_rect.dart';
import '../../../core/utils/video_viewport_mapper.dart';
import '../../project/application/editor_document_controller.dart';
import '../../project/application/playback_controller.dart';
import '../application/watermark_selection_provider.dart';
import '../domain/watermark_models.dart';
import '../domain/watermark_solver.dart';

enum WatermarkResizeCorner { topLeft, topRight, bottomLeft, bottomRight }

/// Interactive distraction-free multi-box watermark overlay rendered strictly
/// inside the raw video frame via [VideoViewportMapper].
///
/// - Automatically fades out wireframes & resize handles during active playback
///   (and honors the `Preview / Wireframe` toggle).
/// - Never smears a foggy `BackdropFilter` over footage in `Smart Clone` or
///   `Edge Inpaint` modes; shows clean source-sample geometry when paused.
class WatermarkCanvasLayer extends ConsumerWidget {
  const WatermarkCanvasLayer({super.key, required this.mapper});

  final VideoViewportMapper mapper;

  static const double _minNormWidth = 0.04;
  static const double _minNormHeight = 0.03;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!mapper.isValid) return const SizedBox.shrink();

    final wm = ref.watch(editorDocumentProvider.select((d) => d.watermark));
    final isPlaying = ref.watch(
      playbackControllerProvider.select((p) => p.isPlaying),
    );
    final selectedId = ref.watch(selectedWatermarkBoxIdProvider);
    final editor = ref.read(editorHistoryProvider.notifier);
    final selector = ref.read(selectedWatermarkBoxIdProvider.notifier);

    final showHandles = !isPlaying && wm.showWireframes;
    final isCornerCrop = wm.mode == WatermarkMode.autoCornerCrop;
    final isPrivacyBlur = wm.mode == WatermarkMode.privacyBlur;

    return Stack(
      children: [
        // Live Privacy Blur patch (only in Privacy Blur mode, stays active during playback).
        if (isPrivacyBlur)
          for (final box in wm.boxes)
            Positioned.fromRect(
              rect: mapper.normalizedRectToScreen(box.rect),
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppSpacing.rXs),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: ColoredBox(
                      color: AppColors.canvas.withValues(alpha: 0.14),
                    ),
                  ),
                ),
              ),
            ),
        // Smart Clone source-sample region guide (shown subtly when paused & wireframes enabled).
        if (showHandles && wm.mode == WatermarkMode.smartClone)
          for (final box in wm.boxes)
            if (box.id == selectedId || wm.boxes.length == 1)
              _buildCloneSourceGuide(box, wm.cloneDirection),
        // Wireframes + 4-corner resize handles (auto-hidden during playback).
        for (var i = 0; i < wm.boxes.length; i++)
          _InteractiveWatermarkBox(
            key: ValueKey<String>(wm.boxes[i].id),
            index: i,
            box: wm.boxes[i],
            mode: wm.mode,
            cloneDirection: wm.cloneDirection,
            visible: showHandles,
            dimmed: isCornerCrop,
            selected: wm.boxes[i].id == selectedId,
            screenRect: mapper.normalizedRectToScreen(wm.boxes[i].rect),
            onSelect: () => selector.select(wm.boxes[i].id),
            onTranslate: (delta) {
              if (mapper.videoRect.width <= 0 || mapper.videoRect.height <= 0) {
                return;
              }
              final ndx = delta.dx / mapper.videoRect.width;
              final ndy = delta.dy / mapper.videoRect.height;
              final next = wm.boxes[i].rect.translate(ndx, ndy);
              editor.updateWatermarkBox(
                wm.boxes[i].id,
                next,
                coalesceKey: 'wm_drag_${wm.boxes[i].id}',
              );
            },
            onResize: (corner, delta) {
              if (mapper.videoRect.width <= 0 || mapper.videoRect.height <= 0) {
                return;
              }
              final ndx = delta.dx / mapper.videoRect.width;
              final ndy = delta.dy / mapper.videoRect.height;
              final next = resizeNormalizedRect(
                wm.boxes[i].rect,
                corner: corner,
                ndx: ndx,
                ndy: ndy,
              );
              editor.updateWatermarkBox(
                wm.boxes[i].id,
                next,
                coalesceKey: 'wm_resize_${wm.boxes[i].id}',
              );
            },
            onInteractionEnd: editor.endCoalescing,
          ),
      ],
    );
  }

  Widget _buildCloneSourceGuide(
    WatermarkBox box,
    CloneSampleDirection preferred,
  ) {
    final preview = WatermarkSolver.resolveNormalizedClonePreview(
      box.rect,
      preferred: preferred,
    );
    if (preview == null) return const SizedBox.shrink();

    final srcRect = mapper.normalizedRectToScreen(preview.source);
    return Positioned.fromRect(
      rect: srcRect,
      child: IgnorePointer(
        child: CustomPaint(
          painter: _DashedBorderPainter(
            color: AppColors.success.withValues(alpha: 0.7),
            radius: AppSpacing.rXs,
          ),
          child: Align(
            alignment: Alignment.topLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: AppColors.canvas.withValues(alpha: 0.78),
                borderRadius: const BorderRadius.only(
                  bottomRight: Radius.circular(AppSpacing.rXs),
                ),
              ),
              child: Text(
                'SAMPLE',
                style: AppTypography.mono(
                  size: 8,
                  weight: FontWeight.w600,
                  color: AppColors.success,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Pure helper for 4-corner normalized resizing clamped strictly to `[0, 1]`.
  static NormalizedRect resizeNormalizedRect(
    NormalizedRect current, {
    required WatermarkResizeCorner corner,
    required double ndx,
    required double ndy,
  }) {
    var left = current.left;
    var top = current.top;
    var right = current.right;
    var bottom = current.bottom;

    switch (corner) {
      case WatermarkResizeCorner.topLeft:
        left = (left + ndx).clamp(0.0, right - _minNormWidth);
        top = (top + ndy).clamp(0.0, bottom - _minNormHeight);
      case WatermarkResizeCorner.topRight:
        right = (right + ndx).clamp(left + _minNormWidth, 1.0);
        top = (top + ndy).clamp(0.0, bottom - _minNormHeight);
      case WatermarkResizeCorner.bottomLeft:
        left = (left + ndx).clamp(0.0, right - _minNormWidth);
        bottom = (bottom + ndy).clamp(top + _minNormHeight, 1.0);
      case WatermarkResizeCorner.bottomRight:
        right = (right + ndx).clamp(left + _minNormWidth, 1.0);
        bottom = (bottom + ndy).clamp(top + _minNormHeight, 1.0);
    }

    return NormalizedRect.fromLTRB(
      left,
      top,
      right,
      bottom,
    ).clamped(minSize: _minNormHeight);
  }
}

class _InteractiveWatermarkBox extends StatelessWidget {
  const _InteractiveWatermarkBox({
    super.key,
    required this.index,
    required this.box,
    required this.mode,
    required this.cloneDirection,
    required this.visible,
    required this.dimmed,
    required this.selected,
    required this.screenRect,
    required this.onSelect,
    required this.onTranslate,
    required this.onResize,
    required this.onInteractionEnd,
  });

  final int index;
  final WatermarkBox box;
  final WatermarkMode mode;
  final CloneSampleDirection cloneDirection;
  final bool visible;
  final bool dimmed;
  final bool selected;
  final Rect screenRect;
  final VoidCallback onSelect;
  final ValueChanged<Offset> onTranslate;
  final void Function(WatermarkResizeCorner corner, Offset delta) onResize;
  final VoidCallback onInteractionEnd;

  String _modeBadge() {
    return switch (mode) {
      WatermarkMode.smartClone => () {
        final preview = WatermarkSolver.resolveNormalizedClonePreview(
          box.rect,
          preferred: cloneDirection,
        );
        final arrow = switch (preview?.direction) {
          CloneSampleDirection.above => '↑',
          CloneSampleDirection.below => '↓',
          CloneSampleDirection.left => '←',
          CloneSampleDirection.right => '→',
          _ => '•',
        };
        return 'CLONE $arrow';
      }(),
      WatermarkMode.autoCornerCrop => 'CROP',
      WatermarkMode.edgeInpaint => 'INPAINT',
      WatermarkMode.privacyBlur => 'BLUR',
    };
  }

  @override
  Widget build(BuildContext context) {
    final borderColor = selected
        ? AppColors.accent
        : (dimmed ? AppColors.textMuted : AppColors.textSecondary);

    return Positioned.fromRect(
      rect: screenRect,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 160),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onSelect,
                  onPanStart: (_) => onSelect(),
                  onPanUpdate: (d) => onTranslate(d.delta),
                  onPanEnd: (_) => onInteractionEnd(),
                  onPanCancel: onInteractionEnd,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.move,
                    child: CustomPaint(
                      painter: mode == WatermarkMode.smartClone && !selected
                          ? _DashedBorderPainter(
                              color: borderColor.withValues(alpha: 0.85),
                              radius: AppSpacing.rXs,
                            )
                          : null,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.accent.withValues(alpha: 0.06)
                              : Colors.transparent,
                          border: mode == WatermarkMode.smartClone && !selected
                              ? null
                              : Border.all(
                                  color: borderColor,
                                  width: selected ? 1.5 : 1.0,
                                ),
                          borderRadius: BorderRadius.circular(AppSpacing.rXs),
                        ),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? AppColors.accent
                                  : AppColors.canvas.withValues(alpha: 0.85),
                              borderRadius: const BorderRadius.only(
                                bottomRight: Radius.circular(AppSpacing.rXs),
                              ),
                            ),
                            child: Text(
                              'WM ${index + 1} · ${_modeBadge()}',
                              style: AppTypography.mono(
                                size: 9,
                                weight: FontWeight.w700,
                                color: selected
                                    ? AppColors.accentInk
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _CornerHandle(
                alignment: Alignment.topLeft,
                active: selected,
                cursor: SystemMouseCursors.resizeUpLeftDownRight,
                onDragStart: onSelect,
                onDragUpdate: (d) => onResize(WatermarkResizeCorner.topLeft, d),
                onDragEnd: onInteractionEnd,
              ),
              _CornerHandle(
                alignment: Alignment.topRight,
                active: selected,
                cursor: SystemMouseCursors.resizeUpRightDownLeft,
                onDragStart: onSelect,
                onDragUpdate: (d) =>
                    onResize(WatermarkResizeCorner.topRight, d),
                onDragEnd: onInteractionEnd,
              ),
              _CornerHandle(
                alignment: Alignment.bottomLeft,
                active: selected,
                cursor: SystemMouseCursors.resizeUpRightDownLeft,
                onDragStart: onSelect,
                onDragUpdate: (d) =>
                    onResize(WatermarkResizeCorner.bottomLeft, d),
                onDragEnd: onInteractionEnd,
              ),
              _CornerHandle(
                alignment: Alignment.bottomRight,
                active: selected,
                cursor: SystemMouseCursors.resizeUpLeftDownRight,
                onDragStart: onSelect,
                onDragUpdate: (d) =>
                    onResize(WatermarkResizeCorner.bottomRight, d),
                onDragEnd: onInteractionEnd,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CornerHandle extends StatelessWidget {
  const _CornerHandle({
    required this.alignment,
    required this.active,
    required this.cursor,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final Alignment alignment;
  final bool active;
  final MouseCursor cursor;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    const hitSize = 20.0;
    const dotSize = 9.0;

    return Positioned(
      left: alignment.x < 0 ? -hitSize / 2 : null,
      right: alignment.x > 0 ? -hitSize / 2 : null,
      top: alignment.y < 0 ? -hitSize / 2 : null,
      bottom: alignment.y > 0 ? -hitSize / 2 : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => onDragStart(),
        onPanUpdate: (d) => onDragUpdate(d.delta),
        onPanEnd: (_) => onDragEnd(),
        onPanCancel: onDragEnd,
        child: MouseRegion(
          cursor: cursor,
          child: SizedBox(
            width: hitSize,
            height: hitSize,
            child: Center(
              child: Container(
                width: dotSize,
                height: dotSize,
                decoration: BoxDecoration(
                  color: active ? AppColors.accent : AppColors.textSecondary,
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(color: AppColors.canvas, width: 1.5),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    const dashLen = 5.0;
    const gapLen = 3.5;

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = (distance + dashLen).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashLen + gapLen;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
