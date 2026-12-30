import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../application/model_manager_controller.dart';
import '../domain/asr_model_manifest.dart';

/// Modal for downloading, resuming, verifying SHA-256, and managing the offline
/// English ASR + Silero VAD model stored in `getApplicationSupportDirectory()`.
class ModelManagerDialog extends ConsumerWidget {
  const ModelManagerDialog({super.key, this.autoCloseOnReady = false});

  final bool autoCloseOnReady;

  static Future<InstalledAsrModelPaths?> show(
    BuildContext context, {
    bool autoCloseOnReady = false,
  }) {
    return showDialog<InstalledAsrModelPaths>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ModelManagerDialog(autoCloseOnReady: autoCloseOnReady),
    );
  }

  static String _formatMb(int bytes) {
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(modelManagerProvider);
    final ctrl = ref.read(modelManagerProvider.notifier);

    final pct = (state.progress * 100).round();
    final hasPartial = !state.isInstalled && state.partialBytesOnDisk > 0;

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.download_for_offline_outlined, color: AppColors.accent),
          SizedBox(width: AppSpacing.g2),
          Expanded(child: Text('Offline Speech Model')),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.g3),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(AppSpacing.rSm),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AsrModelManifest.displayName,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '100% offline & free · word-level timestamps · SHA-256 verified',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.g2),
                  Row(
                    children: [
                      Text(
                        state.isInstalled ? 'On disk:' : 'Download size:',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(width: AppSpacing.g2),
                      Text(
                        state.isInstalled
                            ? _formatMb(state.installedPaths!.diskUsageBytes)
                            : _formatMb(AsrModelManifest.totalDownloadBytes),
                        style: AppTypography.mono(color: AppColors.textPrimary),
                      ),
                      const Spacer(),
                      _StatusPill(status: state.status),
                    ],
                  ),
                ],
              ),
            ),
            if (state.isDownloading || hasPartial) ...[
              const SizedBox(height: AppSpacing.g3),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      state.isDownloading
                          ? state.stageMessage
                          : 'Paused download ready to resume',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.g2),
                  Text(
                    '$pct%',
                    style: AppTypography.mono(
                      weight: FontWeight.w700,
                      color: AppColors.signal,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.g2),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: state.progress.clamp(0.0, 1.0),
                  minHeight: 4,
                  backgroundColor: AppColors.well,
                  color: AppColors.signal,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${_formatMb(state.downloadedBytes)} / '
                '${_formatMb(state.totalBytes)}',
                style: AppTypography.mono(size: 11, color: AppColors.textMuted),
              ),
            ],
            if (state.errorMessage != null) ...[
              const SizedBox(height: AppSpacing.g3),
              Container(
                padding: const EdgeInsets.all(AppSpacing.g2),
                decoration: BoxDecoration(
                  color: AppColors.destructive.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppSpacing.rXs),
                  border: Border.all(
                    color: AppColors.destructive.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  state.errorMessage!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (state.isDownloading)
          OutlinedButton(
            onPressed: ctrl.cancelDownload,
            child: const Text('Pause / Cancel'),
          )
        else ...[
          if (state.isInstalled)
            TextButton(
              onPressed: () async {
                await ctrl.deleteModel();
              },
              child: const Text(
                'Delete model',
                style: TextStyle(color: AppColors.destructive),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(state.installedPaths),
            child: Text(state.isInstalled ? 'Done' : 'Close'),
          ),
          if (!state.isInstalled)
            FilledButton.icon(
              onPressed: () async {
                final paths = await ctrl.downloadModel();
                if (paths != null && autoCloseOnReady && context.mounted) {
                  Navigator.of(context).pop(paths);
                }
              },
              icon: const Icon(Icons.download_rounded, size: 16),
              label: Text(hasPartial ? 'Resume download' : 'Download model'),
            ),
        ],
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final ModelInstallStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      ModelInstallStatus.checking => ('Checking', AppColors.textMuted),
      ModelInstallStatus.notInstalled => ('Not installed', AppColors.textMuted),
      ModelInstallStatus.downloading => ('Downloading', AppColors.signal),
      ModelInstallStatus.installed => ('Verified', AppColors.success),
      ModelInstallStatus.error => ('Error', AppColors.destructive),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
