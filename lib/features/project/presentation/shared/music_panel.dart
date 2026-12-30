import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/timecode.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/studio_icon_button.dart';
import '../../../../core/widgets/studio_slider.dart';
import '../../application/project_controller.dart';
import '../../data/media_import_service.dart';

/// Shared background music panel (independent 1.0x playback speed, full-song
/// start-offset scrubbing, Carbon Hardware styling).
class MusicPanel extends ConsumerWidget {
  const MusicPanel({super.key, this.onAddMusicTap});

  final VoidCallback? onAddMusicTap;

  Future<void> _handleAddMusic(BuildContext context, WidgetRef ref) async {
    if (onAddMusicTap != null) {
      onAddMusicTap!();
      return;
    }
    final result = await ref
        .read(mediaImportServiceProvider)
        .pickAndImportMusic();
    if (!context.mounted) return;
    if (result.errors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Music import failed: ${result.errors.first}')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final music = ref.watch(projectControllerProvider).music;
    final controller = ref.read(projectControllerProvider.notifier);

    final fullSongMs = (music?.duration.inMilliseconds ?? 1000)
        .toDouble()
        .clamp(1.0, double.infinity);
    final currentOffsetMs = (music?.startOffset.inMilliseconds ?? 0)
        .toDouble()
        .clamp(0.0, fullSongMs);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (music == null)
          EmptyState(
            icon: Icons.music_note_rounded,
            title: 'No background music',
            subtitle: 'MP3, WAV, or M4A mixed independently.',
            compact: true,
            action: OutlinedButton.icon(
              onPressed: () => _handleAddMusic(context, ref),
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text('Add background music'),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(AppSpacing.g2),
            decoration: BoxDecoration(
              color: AppColors.well,
              borderRadius: BorderRadius.circular(AppSpacing.rSm),
              border: Border.all(color: AppColors.wellBorder),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.music_note_rounded,
                  size: 15,
                  color: AppColors.textPrimary,
                ),
                const SizedBox(width: AppSpacing.g2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        music.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyLarge
                            ?.copyWith(fontSize: 12),
                      ),
                      Text(
                        'Full length: ${formatTimecode(music.duration)}',
                        style: AppTypography.mono(
                          size: 10,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                StudioIconButton(
                  icon: Icons.swap_horiz_rounded,
                  tooltip: 'Replace music',
                  size: 26,
                  onPressed: () => _handleAddMusic(context, ref),
                ),
                StudioIconButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Remove music',
                  size: 26,
                  onPressed: controller.clearMusic,
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.g3),
        StudioSlider(
          label: 'Music volume',
          valueText: '${((music?.volume ?? 0.8) * 100).round()}%',
          value: music?.volume ?? 0.8,
          defaultValue: 0.8,
          onChanged: music != null ? controller.setMusicVolume : null,
        ),
        const SizedBox(height: AppSpacing.g2),
        StudioSlider(
          label: 'Start offset',
          valueText: music != null
              ? '${formatTimecode(music.startOffset)} / ${formatTimecode(music.duration)}'
              : formatTimecode(Duration.zero),
          value: currentOffsetMs,
          max: fullSongMs,
          defaultValue: 0.0,
          onChanged: music != null
              ? (value) => controller.setMusicStartOffset(
                  Duration(milliseconds: value.round()),
                )
              : null,
        ),
        const SizedBox(height: AppSpacing.g1),
        Row(
          children: [
            const Icon(
              Icons.lock_outline_rounded,
              size: 12,
              color: AppColors.textMuted,
            ),
            const SizedBox(width: AppSpacing.g1),
            Expanded(
              child: Text(
                'Music always plays at 1.0x',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
