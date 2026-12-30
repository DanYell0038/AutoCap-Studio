import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/timecode.dart';
import '../../../../core/widgets/hairline.dart';
import '../../../../core/widgets/studio_icon_button.dart';
import '../../../../core/widgets/studio_slider.dart';
import '../../../captions/presentation/caption_style_panel.dart';
import '../../../captions/presentation/caption_text_panel.dart';
import '../../../export/presentation/export_dialog.dart';
import '../../../transcription/presentation/transcription_settings_dialog.dart';
import '../../../watermark/presentation/watermark_panel.dart';
import '../../application/editor_document_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/project_controller.dart';
import '../../data/thumbnail_cache_service.dart';
import '../shared/clips_panel.dart';
import '../shared/music_panel.dart';
import '../shared/video_stage.dart';

enum _MobileTab {
  clips('Clips', Icons.video_library_outlined),
  style('Style', Icons.subtitles_outlined),
  text('Text', Icons.graphic_eq_rounded),
  mark('Mark', Icons.crop_rounded),
  music('Music', Icons.music_note_rounded);

  const _MobileTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Mobile studio layout (< 900px) with fixed video stage and docked matte-carbon
/// bottom navigation bar.
class MobileWorkspace extends ConsumerStatefulWidget {
  const MobileWorkspace({super.key});

  @override
  ConsumerState<MobileWorkspace> createState() => _MobileWorkspaceState();
}

class _MobileWorkspaceState extends ConsumerState<MobileWorkspace> {
  _MobileTab _selectedTab = _MobileTab.clips;

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectControllerProvider);
    final playback = ref.watch(playbackControllerProvider);
    final history = ref.watch(editorHistoryProvider);
    final thumbnails = ref.watch(thumbnailCacheProvider);
    final editor = ref.read(editorHistoryProvider.notifier);
    final playbackCtrl = ref.read(playbackControllerProvider.notifier);

    final totalMs = project.outputDuration.inMilliseconds;
    final sliderMax = totalMs > 0 ? totalMs.toDouble() : 1.0;
    final sliderVal = totalMs > 0
        ? playback.position.inMilliseconds.toDouble().clamp(0.0, sliderMax)
        : 0.0;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stageHeight =
                constraints.maxHeight * AppSpacing.mobileStageFraction;

            return Column(
              children: [
                // 52px Mobile Header
                Container(
                  height: AppSpacing.mobileHeaderHeight,
                  color: AppColors.panel,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.g2,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: AppColors.accent,
                          borderRadius: BorderRadius.circular(AppSpacing.rXs),
                        ),
                        child: const Icon(
                          Icons.subtitles_outlined,
                          size: 14,
                          color: AppColors.accentInk,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.g2),
                      Expanded(
                        child: Text(
                          'AutoCap Studio',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      StudioIconButton(
                        icon: Icons.undo_rounded,
                        tooltip: 'Undo',
                        onPressed: history.canUndo ? editor.undo : null,
                      ),
                      StudioIconButton(
                        icon: Icons.redo_rounded,
                        tooltip: 'Redo',
                        onPressed: history.canRedo ? editor.redo : null,
                      ),
                      StudioIconButton(
                        icon: Icons.tune_rounded,
                        tooltip: 'Transcription settings',
                        onPressed: () =>
                            TranscriptionSettingsDialog.show(context),
                      ),
                      StudioIconButton(
                        icon: Icons.file_upload_outlined,
                        tooltip: 'Export',
                        color: AppColors.textPrimary,
                        onPressed: () => ExportDialog.show(context),
                      ),
                    ],
                  ),
                ),
                const HorizontalHairline(),
                // Fixed ~48% video stage
                SizedBox(
                  height: stageHeight.clamp(120.0, 460.0),
                  child: const VideoStage(),
                ),
                const HorizontalHairline(),
                // Compact scrub bar
                Container(
                  color: AppColors.panel,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.g2,
                    vertical: 2,
                  ),
                  child: Row(
                    children: [
                      StudioIconButton(
                        icon: playback.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        tooltip: playback.isPlaying ? 'Pause' : 'Play',
                        size: 28,
                        active: playback.isPlaying,
                        onPressed: playbackCtrl.togglePlay,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        formatTimecode(playback.position),
                        style: AppTypography.mono(
                          size: 11,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: StudioSlider(
                          value: sliderVal,
                          max: sliderMax,
                          activeColor: AppColors.signal,
                          onChanged: totalMs > 0
                              ? (v) => playbackCtrl.seekTo(
                                  Duration(milliseconds: v.round()),
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        formatTimecode(project.outputDuration),
                        style: AppTypography.mono(
                          size: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                // Mini clip strip (48px)
                Container(
                  height: 48,
                  width: double.infinity,
                  color: AppColors.panel,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.g3,
                    vertical: 6,
                  ),
                  child: project.clips.isEmpty
                      ? Container(
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.g2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.well,
                            borderRadius: BorderRadius.circular(AppSpacing.rXs),
                            border: Border.all(color: AppColors.wellBorder),
                          ),
                          child: const Text(
                            'No clips · tap Clips to import',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                        )
                      : ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: project.clips.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(width: AppSpacing.g2),
                          itemBuilder: (context, index) {
                            final clip = project.clips[index];
                            final thumb = thumbnails[clip.id];
                            final hasThumb =
                                thumb != null && File(thumb).existsSync();
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.g2,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: AppColors.card,
                                borderRadius: BorderRadius.circular(
                                  AppSpacing.rXs,
                                ),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (hasThumb) ...[
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(2),
                                      child: Image.file(
                                        File(thumb),
                                        width: 24,
                                        height: 18,
                                        fit: BoxFit.cover,
                                        cacheWidth: 64,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Text(
                                    clip.displayName,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                const HorizontalHairline(),
                // Scrollable bottom tool sheet
                Expanded(
                  child: ColoredBox(
                    color: AppColors.panel,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: AppSpacing.g4),
                      child: _buildToolBody(),
                    ),
                  ),
                ),
                // Docked matte-carbon bottom navigation bar
                Container(
                  height: AppSpacing.mobileNavHeight,
                  decoration: const BoxDecoration(
                    color: AppColors.mobileBar,
                    border: Border(
                      top: BorderSide(color: AppColors.mobileBarBorder),
                    ),
                  ),
                  child: Row(
                    children: [
                      for (final tab in _MobileTab.values)
                        Expanded(
                          child: _DockedNavItem(
                            label: tab.label,
                            icon: tab.icon,
                            selected: _selectedTab == tab,
                            onTap: () async {
                              await HapticFeedback.selectionClick();
                              if (!mounted) return;
                              setState(() => _selectedTab = tab);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildToolBody() {
    return switch (_selectedTab) {
      _MobileTab.clips => const Padding(
        padding: EdgeInsets.all(AppSpacing.g3),
        child: ClipsPanel(),
      ),
      _MobileTab.style => const CaptionStylePanel(),
      _MobileTab.text => const CaptionTextPanel(),
      _MobileTab.mark => const WatermarkPanel(),
      _MobileTab.music => const Padding(
        padding: EdgeInsets.all(AppSpacing.g3),
        child: MusicPanel(),
      ),
    };
  }
}

class _DockedNavItem extends StatelessWidget {
  const _DockedNavItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.textPrimary : AppColors.textMuted;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 19, color: color),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
