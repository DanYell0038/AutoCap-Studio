import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/timecode.dart';
import '../../../../core/widgets/hairline.dart';
import '../../../../core/widgets/studio_icon_button.dart';
import '../../../media_engine/application/media_engine_provider.dart';
import '../../application/editor_document_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/project_controller.dart';
import '../../data/thumbnail_cache_service.dart';

/// 160px desktop multi-track timeline (`V1`, `CC`, `A1`) with Vermilion
/// playhead needle, cached clip thumbnails, and smooth 60fps scrubbing.
class TimelinePanel extends ConsumerWidget {
  const TimelinePanel({super.key});

  static const double _labelWidth = 44;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(projectControllerProvider);
    final playback = ref.watch(playbackControllerProvider);
    final cues = ref.watch(syncedCuesProvider);
    final thumbnails = ref.watch(thumbnailCacheProvider);
    final caps = ref.watch(mediaCapabilitiesProvider);
    final playbackCtrl = ref.read(playbackControllerProvider.notifier);

    final totalMs = project.outputDuration.inMilliseconds;
    final progress = totalMs > 0
        ? (playback.position.inMilliseconds / totalMs).clamp(0.0, 1.0)
        : 0.0;

    void seekAt(double localX, double trackWidth) {
      if (trackWidth <= 0 || totalMs <= 0) return;
      final ratio = (localX / trackWidth).clamp(0.0, 1.0);
      playbackCtrl.seekTo(Duration(milliseconds: (ratio * totalMs).round()));
    }

    return Container(
      height: AppSpacing.timelineHeight,
      color: AppColors.panel,
      child: Column(
        children: [
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.g2),
            child: Row(
              children: [
                StudioIconButton(
                  icon: playback.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  tooltip: playback.isPlaying
                      ? 'Pause (Space)'
                      : 'Play (Space)',
                  size: 26,
                  active: playback.isPlaying,
                  onPressed: playbackCtrl.togglePlay,
                ),
                const SizedBox(width: AppSpacing.g2),
                Text(
                  formatTimecode(playback.position),
                  style: AppTypography.mono(
                    size: 11,
                    color: AppColors.textPrimary,
                  ),
                ),
                const Spacer(),
                if (caps.warningMessage != null)
                  Tooltip(
                    message: caps.warningMessage!,
                    child: const Padding(
                      padding: EdgeInsets.only(right: AppSpacing.g2),
                      child: Icon(
                        Icons.warning_amber_rounded,
                        size: 15,
                        color: AppColors.signal,
                      ),
                    ),
                  ),
                Text(
                  formatSpeed(project.playbackSpeed),
                  style: AppTypography.mono(
                    size: 11,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const HorizontalHairline(),
          Expanded(
            child: Row(
              children: [
                Container(
                  width: _labelWidth,
                  color: AppColors.panel,
                  child: const Column(
                    children: [
                      _TrackLabel('V1'),
                      HorizontalHairline(),
                      _TrackLabel('CC'),
                      HorizontalHairline(),
                      _TrackLabel('A1'),
                    ],
                  ),
                ),
                const VerticalHairline(),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final trackW = constraints.maxWidth;
                      final playheadX = progress * trackW;

                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (d) => seekAt(d.localPosition.dx, trackW),
                        onHorizontalDragUpdate: (d) =>
                            seekAt(d.localPosition.dx, trackW),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Column(
                              children: [
                                Expanded(
                                  child: _TrackLane(
                                    child: project.clips.isEmpty
                                        ? const _LaneHint('No video clips')
                                        : Row(
                                            children: [
                                              for (final clip in project.clips)
                                                Expanded(
                                                  flex: clip
                                                      .trimmedDuration
                                                      .inMilliseconds
                                                      .clamp(1, 1 << 30),
                                                  child: _LaneBlock(
                                                    label: clip.displayName,
                                                    thumbnailPath:
                                                        thumbnails[clip.id],
                                                    color: AppColors.card,
                                                    borderColor:
                                                        AppColors.border,
                                                  ),
                                                ),
                                            ],
                                          ),
                                  ),
                                ),
                                const HorizontalHairline(),
                                Expanded(
                                  child: _TrackLane(
                                    child: cues.isEmpty || totalMs <= 0
                                        ? const _LaneHint('No captions')
                                        : LayoutBuilder(
                                            builder: (context, ccBox) {
                                              final laneW = ccBox.maxWidth;
                                              return Stack(
                                                children: [
                                                  for (final cue in cues)
                                                    Positioned(
                                                      left:
                                                          (cue.start.inMilliseconds /
                                                                  totalMs)
                                                              .clamp(0.0, 1.0) *
                                                          laneW,
                                                      width:
                                                          ((cue.end.inMilliseconds -
                                                                      cue
                                                                          .start
                                                                          .inMilliseconds) /
                                                                  totalMs *
                                                                  laneW)
                                                              .clamp(
                                                                4.0,
                                                                laneW,
                                                              ),
                                                      top: 0,
                                                      bottom: 0,
                                                      child: _LaneBlock(
                                                        label: cue.text,
                                                        color: AppColors.success
                                                            .withValues(
                                                              alpha: 0.16,
                                                            ),
                                                        borderColor:
                                                            AppColors.success,
                                                      ),
                                                    ),
                                                ],
                                              );
                                            },
                                          ),
                                  ),
                                ),
                                const HorizontalHairline(),
                                Expanded(
                                  child: _TrackLane(
                                    child: project.music == null
                                        ? const _LaneHint(
                                            'Background music (1.0x)',
                                          )
                                        : _LaneBlock(
                                            label:
                                                '${project.music!.displayName} '
                                                '(+${formatTimecode(project.music!.startOffset)} · 1.0x)',
                                            color: AppColors.well,
                                            borderColor:
                                                AppColors.textSecondary,
                                          ),
                                  ),
                                ),
                              ],
                            ),
                            // Precision Hardware Vermilion Playhead Needle
                            Positioned(
                              left: (playheadX - 4).clamp(0.0, trackW - 8),
                              top: 0,
                              bottom: 0,
                              child: IgnorePointer(
                                child: SizedBox(
                                  width: 8,
                                  child: Column(
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 5,
                                        decoration: const BoxDecoration(
                                          color: AppColors.signal,
                                          borderRadius: BorderRadius.vertical(
                                            bottom: Radius.circular(2),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Container(
                                          width: 1.5,
                                          color: AppColors.signal,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackLabel extends StatelessWidget {
  const _TrackLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Center(
        child: Text(
          label,
          style: AppTypography.mono(
            size: 10,
            weight: FontWeight.w700,
            color: AppColors.sectionLabel,
          ),
        ),
      ),
    );
  }
}

class _TrackLane extends StatelessWidget {
  const _TrackLane({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppColors.canvas,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: child,
    );
  }
}

class _LaneHint extends StatelessWidget {
  const _LaneHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
      ),
    );
  }
}

class _LaneBlock extends StatelessWidget {
  const _LaneBlock({
    required this.label,
    required this.color,
    required this.borderColor,
    this.thumbnailPath,
  });

  final String label;
  final Color color;
  final Color borderColor;
  final String? thumbnailPath;

  @override
  Widget build(BuildContext context) {
    final hasThumb = thumbnailPath != null && File(thumbnailPath!).existsSync();
    return Container(
      margin: const EdgeInsets.only(right: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppSpacing.rXs),
        border: Border.all(color: borderColor.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: [
          if (hasThumb) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: Image.file(
                File(thumbnailPath!),
                width: 24,
                height: 16,
                fit: BoxFit.cover,
                cacheWidth: 64,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
