import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/video_viewport_mapper.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../captions/presentation/caption_overlay.dart';
import '../../../watermark/domain/watermark_models.dart';
import '../../../watermark/presentation/watermark_canvas_layer.dart';
import '../../application/editor_document_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/project_controller.dart';
import '../../data/media_import_service.dart';

/// Live video stage with hardware-accelerated `media_kit_video` rendering,
/// direct caption vertical Y-drag with 50% / 78% snap guides, live directional
/// Auto Corner Crop preview, and distraction-free watermark canvas controls.
class VideoStage extends ConsumerStatefulWidget {
  const VideoStage({super.key, this.onImportTap});

  final VoidCallback? onImportTap;

  static const double centerSnapY = 0.50;
  static const double safeZoneSnapY = 0.78;
  static const double snapThreshold = 0.018;

  /// Snaps raw normalized Y to `0.50` (center) or `0.78` (safe zone) when
  /// within [snapThreshold].
  static ({double y, double? snappedTo}) snapCaptionY(double rawY) {
    final clamped = rawY.clamp(0.05, 0.95);
    if ((clamped - centerSnapY).abs() <= snapThreshold) {
      return (y: centerSnapY, snappedTo: centerSnapY);
    }
    if ((clamped - safeZoneSnapY).abs() <= snapThreshold) {
      return (y: safeZoneSnapY, snappedTo: safeZoneSnapY);
    }
    return (y: clamped, snappedTo: null);
  }

  @override
  ConsumerState<VideoStage> createState() => _VideoStageState();
}

class _VideoStageState extends ConsumerState<VideoStage> {
  bool _isDraggingCaption = false;
  double? _activeSnapY;

  Future<void> _importClips(BuildContext context) async {
    if (widget.onImportTap != null) {
      widget.onImportTap!();
      return;
    }
    final result = await ref
        .read(mediaImportServiceProvider)
        .pickAndImportClips();
    if (!context.mounted) return;
    if (result.errors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Import issue: ${result.errors.first}')),
      );
    }
  }

  /// Builds the exact viewport transform matching [WatermarkMode.autoCornerCrop]
  /// (either directional corner crop or uniform centered zoom).
  Matrix4 _buildCropMatrix(WatermarkSettings watermark, Size videoRectSize) {
    if (watermark.mode != WatermarkMode.autoCornerCrop) {
      return Matrix4.identity();
    }

    final dirCrop = watermark.directionalCrop;
    if (dirCrop != null && dirCrop.width > 0.05) {
      final scale = 1.0 / dirCrop.width;
      final tx = -dirCrop.left * videoRectSize.width * scale;
      final ty = -dirCrop.top * videoRectSize.height * scale;
      return Matrix4.identity()
        ..translateByDouble(tx, ty, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1);
    }

    if (watermark.edgeZoomPercent > 0.001) {
      final scale = 1.0 / (1.0 - watermark.edgeZoomPercent).clamp(0.5, 1.0);
      final tx = -(scale - 1.0) * videoRectSize.width / 2;
      final ty = -(scale - 1.0) * videoRectSize.height / 2;
      return Matrix4.identity()
        ..translateByDouble(tx, ty, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1);
    }

    return Matrix4.identity();
  }

  String? _cropBadgeText(WatermarkSettings watermark) {
    if (watermark.mode != WatermarkMode.autoCornerCrop) return null;
    final dirCrop = watermark.directionalCrop;
    if (dirCrop != null) {
      final pct = ((1.0 - dirCrop.width) * 100).round();
      return 'CORNER CROP -$pct%';
    }
    if (watermark.edgeZoomPercent > 0.001) {
      return 'EDGE ZOOM +${(watermark.edgeZoomPercent * 100).round()}%';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectControllerProvider);
    final doc = ref.watch(editorDocumentProvider);
    final syncedCues = ref.watch(syncedCuesProvider);
    final activeCaption = ref.watch(activeCaptionStateProvider);
    final editor = ref.read(editorHistoryProvider.notifier);
    final videoController = ref
        .read(playbackControllerProvider.notifier)
        .videoController;

    final captions = doc.captions.settings;
    final watermark = doc.watermark;
    final videoSize = project.primaryVideoSize ?? const Size(1920, 1080);
    final cropBadge = _cropBadgeText(watermark);

    return ColoredBox(
      color: AppColors.canvas,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.g3),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final containerSize = Size(
              constraints.maxWidth,
              constraints.maxHeight,
            );
            final mapper = VideoViewportMapper(
              containerSize: containerSize,
              videoSize: videoSize,
            );
            final rect = mapper.videoRect;
            final captionAnchor = mapper.normalizedToScreen(
              Offset(0.5, captions.verticalPosition),
            );
            final showCaption =
                mapper.isValid && (syncedCues.isEmpty || activeCaption != null);

            final captionWords = activeCaption != null
                ? activeCaption.cue.words.map((w) => w.text).toList()
                : const <String>['YOUR', 'CAPTION'];
            final activeWordIdx = activeCaption?.activeWordIndex ?? 1;
            final cueKey = activeCaption?.cue.id ?? 'sample_preview';

            return Stack(
              children: [
                if (mapper.isValid)
                  Positioned.fromRect(
                    rect: rect,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppSpacing.rXs),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xFF040405),
                          borderRadius: BorderRadius.circular(AppSpacing.rXs),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: project.clips.isEmpty
                            ? EmptyState(
                                icon: Icons.movie_creation_outlined,
                                title: 'Import clips to begin',
                                subtitle: 'MP4, MOV, or MKV · multi-clip ready',
                                compact: rect.height < 260,
                                action: FilledButton.icon(
                                  onPressed: () => _importClips(context),
                                  icon: const Icon(Icons.add_rounded, size: 15),
                                  label: const Text('Import clips'),
                                ),
                              )
                            : ClipRect(
                                child: Transform(
                                  transform: _buildCropMatrix(
                                    watermark,
                                    rect.size,
                                  ),
                                  child: videoController != null
                                      ? Video(
                                          controller: videoController,
                                          controls: null,
                                          fill: const Color(0xFF040405),
                                        )
                                      : Center(
                                          child: Text(
                                            project.clips.first.displayName,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodyMedium,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                ),
                              ),
                      ),
                    ),
                  ),
                // Distraction-free interactive multi-box watermark canvas
                if (mapper.isValid && watermark.boxes.isNotEmpty)
                  WatermarkCanvasLayer(mapper: mapper),
                // Snap guides shown while dragging caption vertical Y position
                if (mapper.isValid && _isDraggingCaption) ...[
                  _SnapGuideLine(
                    rect: rect,
                    yNorm: VideoStage.centerSnapY,
                    label: '50% CENTER',
                    active: _activeSnapY == VideoStage.centerSnapY,
                  ),
                  _SnapGuideLine(
                    rect: rect,
                    yNorm: VideoStage.safeZoneSnapY,
                    label: '78% SAFE',
                    active: _activeSnapY == VideoStage.safeZoneSnapY,
                  ),
                ],
                // Live single-line "Come & Go" caption overlay with direct Y-drag
                if (showCaption && project.clips.isNotEmpty)
                  Positioned(
                    left: rect.left + rect.width * 0.05,
                    width: (rect.width * 0.90).clamp(0.0, double.infinity),
                    top: (captionAnchor.dy - 36).clamp(
                      rect.top,
                      (rect.bottom - 52).clamp(rect.top, rect.bottom),
                    ),
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onVerticalDragStart: (_) {
                        setState(() => _isDraggingCaption = true);
                      },
                      onVerticalDragUpdate: (details) {
                        if (rect.height <= 0) return;
                        final currentY = ref
                            .read(editorDocumentProvider)
                            .captions
                            .settings
                            .verticalPosition;
                        final rawNext =
                            currentY + (details.delta.dy / rect.height);
                        final snapped = VideoStage.snapCaptionY(rawNext);
                        setState(() => _activeSnapY = snapped.snappedTo);
                        editor.updateCaptionSettings(
                          (s) => s.copyWith(verticalPosition: snapped.y),
                          coalesceKey: 'caption_y_drag',
                        );
                      },
                      onVerticalDragEnd: (_) {
                        editor.endCoalescing();
                        setState(() {
                          _isDraggingCaption = false;
                          _activeSnapY = null;
                        });
                      },
                      onVerticalDragCancel: () {
                        editor.endCoalescing();
                        setState(() {
                          _isDraggingCaption = false;
                          _activeSnapY = null;
                        });
                      },
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeUpDown,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          alignment: Alignment.center,
                          child: CaptionOverlay(
                            cueKey: cueKey,
                            words: captionWords,
                            activeWordIndex: activeWordIdx,
                            settings: captions,
                            videoRectHeight: rect.height,
                          ),
                        ),
                      ),
                    ),
                  ),
                // Resolution & active Crop telemetry badges
                if (mapper.isValid)
                  Positioned(
                    left: rect.left + 8,
                    top: rect.top + 8,
                    child: IgnorePointer(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.panel.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(
                                AppSpacing.rXs,
                              ),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              '${videoSize.width.round()}×${videoSize.height.round()}',
                              style: AppTypography.mono(size: 10),
                            ),
                          ),
                          if (cropBadge != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.accent,
                                borderRadius: BorderRadius.circular(
                                  AppSpacing.rXs,
                                ),
                              ),
                              child: Text(
                                cropBadge,
                                style: AppTypography.mono(
                                  size: 10,
                                  weight: FontWeight.w700,
                                  color: AppColors.accentInk,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SnapGuideLine extends StatelessWidget {
  const _SnapGuideLine({
    required this.rect,
    required this.yNorm,
    required this.label,
    required this.active,
  });

  final Rect rect;
  final double yNorm;
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final y = rect.top + rect.height * yNorm;
    final color = active ? AppColors.signal : AppColors.textMuted;

    return Positioned(
      left: rect.left,
      width: rect.width,
      top: y - 9,
      child: IgnorePointer(
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: active ? 1.5 : 1,
                color: color.withValues(alpha: active ? 0.95 : 0.45),
              ),
            ),
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: active
                    ? AppColors.signal
                    : AppColors.panel.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(AppSpacing.rXs),
                border: Border.all(color: color),
              ),
              child: Text(
                label,
                style: AppTypography.mono(
                  size: 9,
                  weight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
