import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/timecode.dart';
import '../../../core/widgets/panel_section_header.dart';
import '../../project/application/editor_document_controller.dart';
import '../../project/application/project_controller.dart';
import '../application/export_controller.dart';
import '../domain/export_preset.dart';
import '../domain/ffmpeg_command_builder.dart';

/// Studio Obsidian Export modal with quality preset selector, live progress &
/// elapsed time, working Cancel, error log viewer, and Export Complete card.
class ExportDialog extends ConsumerWidget {
  const ExportDialog({super.key});

  static bool _isShowing = false;

  static Future<void> show(BuildContext context) async {
    if (_isShowing) return;
    _isShowing = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const ExportDialog(),
      );
    } finally {
      _isShowing = false;
    }
  }

  static String _formatSize(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(projectControllerProvider);
    final exportState = ref.watch(exportControllerProvider);
    final cuesCount = ref.watch(syncedCuesProvider).length;
    final projectCtrl = ref.read(projectControllerProvider.notifier);
    final exportCtrl = ref.read(exportControllerProvider.notifier);

    final primary = project.clips.isNotEmpty ? project.clips.first : null;
    final dims = FfmpegCommandBuilder.resolveOutputDimensions(
      sourceWidth: primary?.width ?? 1920,
      sourceHeight: primary?.height ?? 1080,
      preset: project.exportPreset,
    );

    return PopScope(
      canPop: !exportState.isRunning,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && exportState.isRunning) {
          exportCtrl.cancelExport();
        }
      },
      child: AlertDialog(
      title: Row(
        children: [
          Icon(
            exportState.status == ExportStatus.completed
                ? Icons.check_circle_rounded
                : Icons.file_upload_outlined,
            color: exportState.status == ExportStatus.completed
                ? AppColors.success
                : AppColors.accent,
          ),
          const SizedBox(width: AppSpacing.g2),
          Text(
            exportState.status == ExportStatus.completed
                ? 'Export Complete'
                : 'Export Video',
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: switch (exportState.status) {
          ExportStatus.idle => _buildIdleBody(
            context,
            projectPreset: project.exportPreset,
            onPresetSelected: projectCtrl.setExportPreset,
            dims: dims,
            duration: project.outputDuration,
            clipCount: project.clips.length,
            cuesCount: cuesCount,
            hasMusic: project.music != null,
          ),
          ExportStatus.running => _buildRunningBody(context, exportState),
          ExportStatus.completed => _buildCompletedBody(
            context,
            exportState.completedInfo!,
          ),
          ExportStatus.error => _buildErrorBody(context, exportState),
        },
      ),
      actions: switch (exportState.status) {
        ExportStatus.idle => [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: project.clips.isEmpty ? null : exportCtrl.startExport,
            icon: const Icon(Icons.movie_filter_outlined, size: 16),
            label: const Text('Start Export'),
          ),
        ],
        ExportStatus.running => [
          OutlinedButton(
            onPressed: exportCtrl.cancelExport,
            child: const Text('Cancel Export'),
          ),
        ],
        ExportStatus.completed => [
          OutlinedButton.icon(
            onPressed: () =>
                exportCtrl.openExportLocation(exportState.completedInfo!),
            icon: const Icon(Icons.folder_open_outlined, size: 15),
            label: Text(Platform.isAndroid ? 'Open Gallery' : 'Open Folder'),
          ),
          OutlinedButton.icon(
            onPressed: () =>
                exportCtrl.shareExportedVideo(exportState.completedInfo!),
            icon: const Icon(Icons.share_outlined, size: 15),
            label: const Text('Share'),
          ),
          FilledButton(
            onPressed: () {
              exportCtrl.reset();
              Navigator.of(context).pop();
            },
            child: const Text('Done'),
          ),
        ],
        ExportStatus.error => [
          TextButton(
            onPressed: () {
              exportCtrl.reset();
              Navigator.of(context).pop();
            },
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: exportCtrl.startExport,
            child: const Text('Retry'),
          ),
        ],
      },
      ),
    );
  }

  Widget _buildIdleBody(
    BuildContext context, {
    required ExportPreset projectPreset,
    required ValueChanged<ExportPreset> onPresetSelected,
    required ExportDimensions dims,
    required Duration duration,
    required int clipCount,
    required int cuesCount,
    required bool hasMusic,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PanelSectionHeader(title: 'Quality Preset'),
        for (final preset in ExportPreset.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: projectPreset == preset
                  ? AppColors.activePlate
                  : AppColors.well,
              borderRadius: BorderRadius.circular(AppSpacing.rSm),
              child: InkWell(
                onTap: () => onPresetSelected(preset),
                borderRadius: BorderRadius.circular(AppSpacing.rSm),
                hoverColor: AppColors.cardHover,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.g3,
                    vertical: AppSpacing.g2,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppSpacing.rSm),
                    border: Border.all(
                      color: projectPreset == preset
                          ? AppColors.accent
                          : AppColors.wellBorder,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        projectPreset == preset
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 16,
                        color: projectPreset == preset
                            ? AppColors.accent
                            : AppColors.textMuted,
                      ),
                      const SizedBox(width: AppSpacing.g2),
                      Expanded(
                        child: Text(
                          preset.label,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      if (preset.maxFps != null)
                        Text(
                          '${preset.maxFps}fps',
                          style: AppTypography.mono(
                            size: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.g2),
        Container(
          padding: const EdgeInsets.all(AppSpacing.g3),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(AppSpacing.rSm),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              _SummaryRow(
                'Output resolution',
                '${dims.width} × ${dims.height}',
              ),
              _SummaryRow('Duration', formatTimecode(duration)),
              _SummaryRow('Clips', '$clipCount'),
              _SummaryRow('Caption cues', '$cuesCount'),
              _SummaryRow(
                'Background music',
                hasMusic ? 'Mixed at 1.0x' : 'None',
              ),
              const _SummaryRow('Encoding', 'Single-pass H.264 · yuv420p'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRunningBody(BuildContext context, ExportJobState exportState) {
    final pct = (exportState.progress * 100).round();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                exportState.stageMessage,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            Text(
              '$pct%',
              style: AppTypography.mono(
                size: 13,
                weight: FontWeight.w700,
                color: AppColors.signal,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.g3),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: exportState.progress.clamp(0.0, 1.0),
            minHeight: 4,
            backgroundColor: AppColors.well,
            color: AppColors.signal,
          ),
        ),
        const SizedBox(height: AppSpacing.g3),
        Row(
          children: [
            Text(
              'Elapsed: ${formatTimecode(exportState.elapsed)}',
              style: AppTypography.mono(size: 11, color: AppColors.textMuted),
            ),
            const Spacer(),
            if (exportState.activeEncoder != null)
              Text(
                exportState.activeEncoder!.label,
                style: AppTypography.mono(size: 11, color: AppColors.textMuted),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildCompletedBody(BuildContext context, ExportCompletedInfo info) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.g3),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppSpacing.rSm),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.6)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SummaryRow('File size', _formatSize(info.fileSizeBytes)),
          _SummaryRow(
            'Resolution',
            '${info.dimensions.width} × ${info.dimensions.height}',
          ),
          _SummaryRow('Encoder', info.encoderUsed.label),
          _SummaryRow('Export time', formatTimecode(info.elapsed)),
          const SizedBox(height: AppSpacing.g2),
          Text(
            info.displayLocation,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.mono(size: 11, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBody(BuildContext context, ExportJobState exportState) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.g3),
          decoration: BoxDecoration(
            color: AppColors.destructive.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(AppSpacing.rSm),
            border: Border.all(
              color: AppColors.destructive.withValues(alpha: 0.6),
            ),
          ),
          child: Text(
            exportState.errorMessage ?? 'An unknown export error occurred.',
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
          ),
        ),
        if (exportState.errorLogPath != null) ...[
          const SizedBox(height: AppSpacing.g2),
          Text(
            'Log: ${exportState.errorLogPath}',
            style: AppTypography.mono(size: 10, color: AppColors.textMuted),
          ),
        ],
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Text(
            value,
            style: AppTypography.mono(size: 11, color: AppColors.textPrimary),
          ),
        ],
      ),
    );
  }
}
