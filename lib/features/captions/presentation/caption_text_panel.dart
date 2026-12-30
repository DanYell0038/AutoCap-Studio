import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/timecode.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/hairline.dart';
import '../../../core/widgets/panel_section_header.dart';
import '../../../core/widgets/studio_icon_button.dart';
import '../../project/application/editor_document_controller.dart';
import '../../project/application/playback_controller.dart';
import '../../transcription/application/transcription_controller.dart';
import '../../transcription/presentation/transcription_settings_dialog.dart';
import '../../transcription/presentation/transcription_trigger.dart';
import '../data/subtitle_export_service.dart';
import '../domain/caption_models.dart';
import 'caption_sync_bar.dart';

/// Playback-synced inline word & timestamp caption editor with precision
/// Timing Offset Sync Bar and one-tap "Sync to Playhead" on every cue row.
class CaptionTextPanel extends ConsumerWidget {
  const CaptionTextPanel({super.key, this.onTranscribeTap});

  final VoidCallback? onTranscribeTap;

  Future<void> _openEditDialog(
    BuildContext context,
    WidgetRef ref,
    CaptionCue cue,
  ) async {
    final updatedWords = await showDialog<List<CaptionWord>>(
      context: context,
      builder: (_) => _CueEditDialog(cue: cue),
    );
    if (updatedWords != null) {
      ref
          .read(editorHistoryProvider.notifier)
          .updateCueWords(cue, updatedWords);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cues = ref.watch(syncedCuesProvider);
    final activeState = ref.watch(activeCaptionStateProvider);
    final job = ref.watch(transcriptionControllerProvider);
    final playbackCtrl = ref.read(playbackControllerProvider.notifier);
    final editor = ref.read(editorHistoryProvider.notifier);

    Future<void> runTranscribe() async {
      if (onTranscribeTap != null) {
        onTranscribeTap!();
      } else {
        await triggerTranscriptionFlow(context, ref);
      }
    }

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.g3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (job.isRunning) ...[
            Container(
              padding: const EdgeInsets.all(AppSpacing.g3),
              margin: const EdgeInsets.only(bottom: AppSpacing.g3),
              decoration: BoxDecoration(
                color: AppColors.well,
                borderRadius: BorderRadius.circular(AppSpacing.rSm),
                border: Border.all(color: AppColors.signal),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.signal,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.g2),
                      Expanded(
                        child: Text(
                          job.statusMessage,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      Text(
                        '${(job.progress * 100).round()}%',
                        style: AppTypography.mono(
                          size: 11,
                          color: AppColors.signal,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.g2),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: job.progress.clamp(0.0, 1.0),
                      minHeight: 3,
                      backgroundColor: AppColors.border,
                      color: AppColors.signal,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.g2),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: ref
                          .read(transcriptionControllerProvider.notifier)
                          .cancel,
                      child: const Text('Cancel'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (cues.isEmpty)
            EmptyState(
              icon: Icons.subtitles_outlined,
              title: 'No captions yet',
              subtitle: 'Transcribe to generate captions',
              action: Wrap(
                spacing: AppSpacing.g2,
                runSpacing: AppSpacing.g2,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: job.isRunning ? null : runTranscribe,
                    icon: const Icon(Icons.graphic_eq_rounded, size: 15),
                    label: const Text('Transcribe'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => TranscriptionSettingsDialog.show(context),
                    icon: const Icon(Icons.tune_rounded, size: 14),
                    label: const Text('Engine'),
                  ),
                ],
              ),
            )
          else ...[
            const PanelSectionHeader(title: 'Timing Offset'),
            const CaptionSyncBar(),
            const SizedBox(height: AppSpacing.g3),
            const HorizontalHairline(),
            const SizedBox(height: AppSpacing.g3),
            PanelSectionHeader(
              title: 'Cues (${cues.length})',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () async {
                      final uri = await ref
                          .read(subtitleExportServiceProvider)
                          .exportSrt();
                      if (uri != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Exported .SRT file.')),
                        );
                      }
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 26),
                    ),
                    child: const Text('.SRT'),
                  ),
                  TextButton(
                    onPressed: () async {
                      final uri = await ref
                          .read(subtitleExportServiceProvider)
                          .exportAss();
                      if (uri != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Exported .ASS file.')),
                        );
                      }
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 26),
                    ),
                    child: const Text('.ASS'),
                  ),
                  StudioIconButton(
                    icon: Icons.graphic_eq_rounded,
                    tooltip: 'Re-transcribe',
                    size: 26,
                    onPressed: job.isRunning ? null : runTranscribe,
                  ),
                  StudioIconButton(
                    icon: Icons.tune_rounded,
                    tooltip: 'Transcription settings',
                    size: 26,
                    onPressed: () => TranscriptionSettingsDialog.show(context),
                  ),
                ],
              ),
            ),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: cues.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final cue = cues[index];
                final isActive = activeState?.cue.id == cue.id;
                final activeWordIdx = isActive
                    ? activeState!.activeWordIndex
                    : -1;

                return Material(
                  color: isActive ? AppColors.card : AppColors.well,
                  borderRadius: BorderRadius.circular(AppSpacing.rSm),
                  child: InkWell(
                    onTap: () => playbackCtrl.seekTo(cue.start),
                    borderRadius: BorderRadius.circular(AppSpacing.rSm),
                    hoverColor: AppColors.cardHover,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.g2,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppSpacing.rSm),
                        border: Border.all(
                          color: isActive
                              ? AppColors.accent
                              : AppColors.wellBorder,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${formatTimecode(cue.start)} → '
                                  '${formatTimecode(cue.end)}',
                                  style: AppTypography.mono(
                                    size: 10,
                                    color: isActive
                                        ? AppColors.signal
                                        : AppColors.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Wrap(
                                  spacing: 5,
                                  children: [
                                    for (var i = 0; i < cue.words.length; i++)
                                      Text(
                                        cue.words[i].text,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyLarge
                                            ?.copyWith(
                                              fontSize: 13,
                                              fontWeight: i == activeWordIdx
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: i == activeWordIdx
                                                  ? AppColors.signal
                                                  : AppColors.textPrimary,
                                            ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          StudioIconButton(
                            icon: Icons.my_location_rounded,
                            tooltip: 'Sync to Playhead',
                            size: 26,
                            onPressed: () {
                              final playhead = ref
                                  .read(playbackControllerProvider)
                                  .position;
                              final newOffset = editor.syncCueToPlayhead(
                                cue,
                                playhead,
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Synced offset to '
                                    '${formatSignedSeconds(newOffset)}',
                                  ),
                                ),
                              );
                            },
                          ),
                          StudioIconButton(
                            icon: Icons.edit_outlined,
                            tooltip: 'Edit words & timestamps',
                            size: 26,
                            onPressed: () => _openEditDialog(context, ref, cue),
                          ),
                          StudioIconButton(
                            icon: Icons.delete_outline_rounded,
                            tooltip: 'Delete cue',
                            size: 26,
                            color: AppColors.destructive,
                            onPressed: () => editor.deleteCue(cue),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _CueEditDialog extends StatefulWidget {
  const _CueEditDialog({required this.cue});

  final CaptionCue cue;

  @override
  State<_CueEditDialog> createState() => _CueEditDialogState();
}

class _CueEditDialogState extends State<_CueEditDialog> {
  late final List<_WordEditRow> _rows;

  @override
  void initState() {
    super.initState();
    _rows = widget.cue.words
        .map(
          (w) => _WordEditRow(
            text: TextEditingController(text: w.text),
            startSec: TextEditingController(
              text: (w.start.inMilliseconds / 1000.0).toStringAsFixed(2),
            ),
            endSec: TextEditingController(
              text: (w.end.inMilliseconds / 1000.0).toStringAsFixed(2),
            ),
          ),
        )
        .toList();
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  void _save() {
    final result = <CaptionWord>[];
    for (final row in _rows) {
      final text = row.text.text.trim();
      if (text.isEmpty) continue;
      final parsedS = double.tryParse(row.startSec.text.trim());
      final s = (parsedS != null && parsedS.isFinite) ? parsedS : 0.0;
      final parsedE = double.tryParse(row.endSec.text.trim());
      final e = (parsedE != null && parsedE.isFinite) ? parsedE : (s + 0.25);
      final start = Duration(
        milliseconds: (s.clamp(0.0, 86400.0) * 1000).round(),
      );
      final end = Duration(
        milliseconds: (e.clamp(0.0, 86400.0) * 1000).round(),
      );
      result.add(CaptionWord(text: text, start: start, end: end));
    }
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Caption Cue'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < _rows.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.g2),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _rows[i].text,
                          decoration: InputDecoration(
                            labelText: 'Word ${i + 1}',
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.g2),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _rows[i].startSec,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Start (s)',
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.g2),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _rows[i].endSec,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'End (s)',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save changes')),
      ],
    );
  }
}

class _WordEditRow {
  const _WordEditRow({
    required this.text,
    required this.startSec,
    required this.endSec,
  });

  final TextEditingController text;
  final TextEditingController startSec;
  final TextEditingController endSec;

  void dispose() {
    text.dispose();
    startSec.dispose();
    endSec.dispose();
  }
}
