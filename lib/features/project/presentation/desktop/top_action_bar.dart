import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/timecode.dart';
import '../../../../core/widgets/studio_icon_button.dart';
import '../../../export/presentation/export_dialog.dart';
import '../../../transcription/application/transcription_controller.dart';
import '../../../transcription/presentation/transcription_settings_dialog.dart';
import '../../../transcription/presentation/transcription_trigger.dart';
import '../../application/editor_document_controller.dart';
import '../../application/playback_controller.dart';
import '../../application/project_controller.dart';

/// 48px desktop top action bar styled in Carbon Hardware.
class TopActionBar extends ConsumerWidget {
  const TopActionBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(projectControllerProvider);
    final playback = ref.watch(playbackControllerProvider);
    final history = ref.watch(editorHistoryProvider);
    final asrJob = ref.watch(transcriptionControllerProvider);
    final editor = ref.read(editorHistoryProvider.notifier);

    return Container(
      height: AppSpacing.topBarHeight,
      color: AppColors.panel,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.g3),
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
              size: 15,
              color: AppColors.accentInk,
            ),
          ),
          const SizedBox(width: AppSpacing.g2),
          Text(
            'AutoCap Studio',
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontSize: 13),
          ),
          const SizedBox(width: AppSpacing.g2),
          const Text('/', style: TextStyle(color: AppColors.textMuted)),
          const SizedBox(width: AppSpacing.g2),
          Flexible(
            child: Text(
              project.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: AppSpacing.g3),
          StudioIconButton(
            icon: Icons.undo_rounded,
            tooltip: 'Undo (Ctrl+Z)',
            onPressed: history.canUndo ? editor.undo : null,
          ),
          const SizedBox(width: 2),
          StudioIconButton(
            icon: Icons.redo_rounded,
            tooltip: 'Redo (Ctrl+Y)',
            onPressed: history.canRedo ? editor.redo : null,
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.g3,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: AppColors.well,
              borderRadius: BorderRadius.circular(AppSpacing.rXs),
              border: Border.all(color: AppColors.wellBorder),
            ),
            child: Text(
              '${formatTimecode(playback.position)} / '
              '${formatTimecode(project.outputDuration)}',
              style: AppTypography.mono(color: AppColors.textPrimary),
            ),
          ),
          const Spacer(),
          StudioIconButton(
            icon: Icons.tune_rounded,
            tooltip: 'Transcription & Model Settings',
            onPressed: () => TranscriptionSettingsDialog.show(context),
          ),
          const SizedBox(width: AppSpacing.g2),
          OutlinedButton.icon(
            onPressed: asrJob.isRunning
                ? ref.read(transcriptionControllerProvider.notifier).cancel
                : () => triggerTranscriptionFlow(context, ref),
            icon: asrJob.isRunning
                ? const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.signal,
                    ),
                  )
                : const Icon(Icons.graphic_eq_rounded, size: 14),
            label: Text(
              asrJob.isRunning
                  ? 'Cancel ${(asrJob.progress * 100).round()}%'
                  : 'Transcribe',
            ),
          ),
          const SizedBox(width: AppSpacing.g2),
          FilledButton.icon(
            onPressed: () => ExportDialog.show(context),
            icon: const Icon(Icons.file_upload_outlined, size: 14),
            label: const Text('Export'),
          ),
        ],
      ),
    );
  }
}
