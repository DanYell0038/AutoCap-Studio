import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/timecode.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/hairline.dart';
import '../../../../core/widgets/studio_icon_button.dart';
import '../../../../core/widgets/studio_slider.dart';
import '../../application/project_controller.dart';
import '../../data/media_import_service.dart';
import '../../data/thumbnail_cache_service.dart';
import '../../domain/video_clip.dart';

/// Shared Clips list, drag-reorder, trim dialog, playback speed, and video
/// volume controls with zero nested card clutter.
class ClipsPanel extends ConsumerWidget {
  const ClipsPanel({super.key, this.onImportTap});

  final VoidCallback? onImportTap;

  Future<void> _handleImport(BuildContext context, WidgetRef ref) async {
    if (onImportTap != null) {
      onImportTap!();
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

  Future<void> _openTrimDialog(
    BuildContext context,
    WidgetRef ref,
    VideoClip clip,
  ) async {
    final result = await showDialog<(Duration, Duration)>(
      context: context,
      builder: (_) => _ClipTrimDialog(clip: clip),
    );
    if (result != null) {
      ref
          .read(projectControllerProvider.notifier)
          .trimClip(clip.id, result.$1, result.$2);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(projectControllerProvider);
    final thumbnails = ref.watch(thumbnailCacheProvider);
    final controller = ref.read(projectControllerProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (project.clips.isEmpty)
          EmptyState(
            icon: Icons.video_library_outlined,
            title: 'No clips imported',
            subtitle: 'Add one or more videos to build your sequence.',
            compact: true,
            action: OutlinedButton.icon(
              onPressed: () => _handleImport(context, ref),
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text('Import clips'),
            ),
          )
        else ...[
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: project.clips.length,
            onReorderItem: controller.moveClip,
            itemBuilder: (context, index) {
              final clip = project.clips[index];
              final thumbPath = thumbnails[clip.id];
              return Container(
                key: ValueKey<String>(clip.id),
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.g2,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.well,
                  borderRadius: BorderRadius.circular(AppSpacing.rSm),
                  border: Border.all(color: AppColors.wellBorder),
                ),
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: index,
                      child: const Icon(
                        Icons.drag_indicator_rounded,
                        size: 16,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.g1),
                    _ClipThumbnailBox(path: thumbPath),
                    const SizedBox(width: AppSpacing.g2),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            clip.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyLarge
                                ?.copyWith(fontSize: 12),
                          ),
                          Text(
                            '${formatTimecode(clip.trimmedDuration)} · '
                            '${clip.width}×${clip.height}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.mono(
                              size: 10,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    StudioIconButton(
                      icon: Icons.content_cut_rounded,
                      tooltip: 'Trim clip',
                      size: 26,
                      onPressed: () => _openTrimDialog(context, ref, clip),
                    ),
                    StudioIconButton(
                      icon: Icons.close_rounded,
                      tooltip: 'Remove clip',
                      size: 26,
                      onPressed: () {
                        controller.removeClip(clip.id);
                        ref
                            .read(thumbnailCacheProvider.notifier)
                            .evict(clip.id);
                      },
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 2),
          OutlinedButton.icon(
            onPressed: () => _handleImport(context, ref),
            icon: const Icon(Icons.add_rounded, size: 15),
            label: const Text('Add more clips'),
          ),
        ],
        const SizedBox(height: AppSpacing.g3),
        const HorizontalHairline(),
        const SizedBox(height: AppSpacing.g3),
        StudioSlider(
          label: 'Video speed',
          valueText: formatSpeed(project.playbackSpeed),
          value: project.playbackSpeed,
          min: 0.5,
          max: 2.0,
          divisions: 30,
          defaultValue: 1.0,
          onChanged: controller.setPlaybackSpeed,
        ),
        const SizedBox(height: AppSpacing.g2),
        StudioSlider(
          leading: StudioIconButton(
            icon: project.videoMuted
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            tooltip: project.videoMuted ? 'Unmute video' : 'Mute video',
            size: 24,
            signal: project.videoMuted,
            onPressed: controller.toggleVideoMute,
          ),
          label: 'Video audio',
          valueText: project.videoMuted
              ? 'MUTED'
              : '${(project.videoVolume * 100).round()}%',
          value: project.videoVolume,
          defaultValue: 1.0,
          onChanged: project.videoMuted ? null : controller.setVideoVolume,
        ),
      ],
    );
  }
}

class _ClipThumbnailBox extends StatelessWidget {
  const _ClipThumbnailBox({required this.path});

  final String? path;

  @override
  Widget build(BuildContext context) {
    final hasFile = path != null && File(path!).existsSync();
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSpacing.rXs),
      child: Container(
        width: 36,
        height: 24,
        color: AppColors.canvas,
        child: hasFile
            ? Image.file(
                File(path!),
                fit: BoxFit.cover,
                cacheWidth: 96,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.movie_outlined,
                  size: 14,
                  color: AppColors.textMuted,
                ),
              )
            : const Icon(
                Icons.movie_outlined,
                size: 14,
                color: AppColors.textMuted,
              ),
      ),
    );
  }
}

class _ClipTrimDialog extends StatefulWidget {
  const _ClipTrimDialog({required this.clip});

  final VideoClip clip;

  @override
  State<_ClipTrimDialog> createState() => _ClipTrimDialogState();
}

class _ClipTrimDialogState extends State<_ClipTrimDialog> {
  late double _startMs;
  late double _endMs;

  double get _maxMs =>
      widget.clip.sourceDuration.inMilliseconds.toDouble().clamp(100.0, 1e12);

  @override
  void initState() {
    super.initState();
    _startMs = widget.clip.trimStart.inMilliseconds.toDouble().clamp(0, _maxMs);
    _endMs = widget.clip.trimEnd.inMilliseconds.toDouble().clamp(
      _startMs,
      _maxMs,
    );
  }

  @override
  Widget build(BuildContext context) {
    final startDur = Duration(milliseconds: _startMs.round());
    final endDur = Duration(milliseconds: _endMs.round());
    final trimmed = endDur - startDur;

    return AlertDialog(
      title: Text(
        'Trim · ${widget.clip.displayName}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'In: ${formatTimecode(startDur)}',
                  style: AppTypography.mono(color: AppColors.textPrimary),
                ),
                Text(
                  'Dur: ${formatTimecode(trimmed)}',
                  style: AppTypography.mono(color: AppColors.signal),
                ),
                Text(
                  'Out: ${formatTimecode(endDur)}',
                  style: AppTypography.mono(color: AppColors.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.g2),
            RangeSlider(
              values: RangeValues(_startMs, _endMs),
              max: _maxMs,
              onChanged: (values) {
                const minGap = 100.0;
                if (values.end - values.start < minGap) return;
                setState(() {
                  _startMs = values.start;
                  _endMs = values.end;
                });
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((startDur, endDur)),
          child: const Text('Apply trim'),
        ),
      ],
    );
  }
}
