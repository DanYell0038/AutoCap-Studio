import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../project/application/project_controller.dart';
import '../application/model_manager_controller.dart';
import '../application/transcription_controller.dart';
import '../application/transcription_settings_controller.dart';
import '../domain/asr_model_manifest.dart';
import '../domain/transcription_engine_kind.dart';
import 'model_manager_dialog.dart';
import 'transcription_settings_dialog.dart';

bool _transcriptionFlowBusy = false;

/// Shared entry point for starting transcription from any toolbar or panel.
///
/// Guarded by a synchronous busy lock so rapid double-taps cannot spawn
/// duplicate dialogs or parallel FFmpeg/ONNX jobs.
///
/// On first offline transcription click, prompts the user with
/// [ModelManagerDialog] to download the verified English model before running.
Future<void> triggerTranscriptionFlow(
  BuildContext context,
  WidgetRef ref,
) async {
  if (_transcriptionFlowBusy ||
      ref.read(transcriptionControllerProvider).isRunning) {
    return;
  }

  _transcriptionFlowBusy = true;
  try {
    final project = ref.read(projectControllerProvider);
    if (project.clips.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Import at least one video clip first.')),
      );
      return;
    }

    final settings = ref.read(transcriptionSettingsProvider);
    InstalledAsrModelPaths? modelPaths;

    if (settings.engine == TranscriptionEngineKind.offlineSherpa) {
      await ref.read(modelManagerProvider.notifier).refresh();
      modelPaths = ref.read(modelManagerProvider).installedPaths;
      if (modelPaths == null) {
        if (!context.mounted) return;
        modelPaths = await ModelManagerDialog.show(
          context,
          autoCloseOnReady: true,
        );
        if (modelPaths == null) return;
      }
    } else if (!settings.hasGeminiApiKey) {
      if (!context.mounted) return;
      await TranscriptionSettingsDialog.show(context);
      if (!ref.read(transcriptionSettingsProvider).hasGeminiApiKey) {
        return;
      }
    }

    final ok = await ref
        .read(transcriptionControllerProvider.notifier)
        .runTranscription(overrideModelPaths: modelPaths);
    if (!context.mounted) return;

    final job = ref.read(transcriptionControllerProvider);
    if (!ok && job.errorMessage != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(job.errorMessage!)));
    } else if (ok && job.statusMessage.isNotEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(job.statusMessage)));
    }
  } finally {
    _transcriptionFlowBusy = false;
  }
}
