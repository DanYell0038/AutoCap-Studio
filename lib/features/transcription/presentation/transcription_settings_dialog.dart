import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/panel_section_header.dart';
import '../../../core/widgets/studio_segmented_control.dart';
import '../application/model_manager_controller.dart';
import '../application/transcription_settings_controller.dart';
import '../data/gemini_byok_transcriber.dart';
import '../domain/transcription_engine_kind.dart';
import 'model_manager_dialog.dart';

/// Settings modal for choosing Offline (`sherpa_onnx`) vs optional Cloud
/// (Gemini BYOK), managing the offline model, and storing a Gemini API key
/// securely via `flutter_secure_storage`.
class TranscriptionSettingsDialog extends ConsumerStatefulWidget {
  const TranscriptionSettingsDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const TranscriptionSettingsDialog(),
    );
  }

  @override
  ConsumerState<TranscriptionSettingsDialog> createState() =>
      _TranscriptionSettingsDialogState();
}

class _TranscriptionSettingsDialogState
    extends ConsumerState<TranscriptionSettingsDialog> {
  late final TextEditingController _apiKeyController;
  late final TextEditingController _modelIdController;
  bool _obscureKey = true;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(transcriptionSettingsProvider);
    _apiKeyController = TextEditingController();
    _modelIdController = TextEditingController(text: initial.geminiModelId);
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _modelIdController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(transcriptionSettingsProvider);
    final settingsCtrl = ref.read(transcriptionSettingsProvider.notifier);
    final modelState = ref.watch(modelManagerProvider);

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.tune_rounded, color: AppColors.accent),
          SizedBox(width: AppSpacing.g2),
          Text('Transcription Settings'),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PanelSectionHeader(title: 'Speech Engine'),
              StudioSegmentedControl<TranscriptionEngineKind>(
                segments: const [
                  StudioSegment<TranscriptionEngineKind>(
                    value: TranscriptionEngineKind.offlineSherpa,
                    icon: Icons.graphic_eq_rounded,
                    label: 'Offline (Free)',
                  ),
                  StudioSegment<TranscriptionEngineKind>(
                    value: TranscriptionEngineKind.cloudGemini,
                    icon: Icons.cloud_outlined,
                    label: 'Gemini BYOK',
                  ),
                ],
                selected: settings.engine,
                onChanged: settingsCtrl.setEngine,
              ),
              const SizedBox(height: AppSpacing.g4),
              const PanelSectionHeader(title: 'Offline Model Storage'),
              Container(
                padding: const EdgeInsets.all(AppSpacing.g3),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(AppSpacing.rSm),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      modelState.isInstalled
                          ? Icons.check_circle_outline_rounded
                          : Icons.download_for_offline_outlined,
                      color: modelState.isInstalled
                          ? AppColors.success
                          : AppColors.textSecondary,
                      size: 20,
                    ),
                    const SizedBox(width: AppSpacing.g2),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            modelState.isInstalled
                                ? 'English Parakeet 110M Ready'
                                : 'Model not downloaded',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            modelState.isInstalled
                                ? '${(modelState.installedPaths!.diskUsageBytes / (1024 * 1024)).toStringAsFixed(1)} MB on disk'
                                : '~100.1 MB one-time download',
                            style: AppTypography.mono(
                              size: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => ModelManagerDialog.show(context),
                      child: const Text('Manage'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.g4),
              const PanelSectionHeader(
                title: 'Optional Cloud Mode (Gemini BYOK)',
              ),
              Text(
                'Useful for loud or music-heavy clips. Your key is stored '
                'locally in encrypted platform secure storage and never sent '
                'anywhere except Google Gemini API.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.g2),
              TextField(
                controller: _apiKeyController,
                obscureText: _obscureKey,
                decoration: InputDecoration(
                  labelText: settings.hasGeminiApiKey
                      ? 'Gemini API Key (saved · paste to replace)'
                      : 'Gemini API Key',
                  hintText: 'AIza…',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureKey
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 17,
                    ),
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.g2),
              Row(
                children: [
                  FilledButton(
                    onPressed: () async {
                      final key = _apiKeyController.text.trim();
                      if (key.isEmpty) return;
                      await settingsCtrl.saveGeminiApiKey(key);
                      _apiKeyController.clear();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Gemini API key saved securely.'),
                        ),
                      );
                    },
                    child: const Text('Save key'),
                  ),
                  const SizedBox(width: AppSpacing.g2),
                  if (settings.hasGeminiApiKey)
                    OutlinedButton(
                      onPressed: () async {
                        await settingsCtrl.clearGeminiApiKey();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Gemini API key cleared.'),
                          ),
                        );
                      },
                      child: const Text('Clear key'),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.g3),
              TextField(
                controller: _modelIdController,
                decoration: const InputDecoration(
                  labelText: 'Gemini Model ID',
                  hintText: GeminiByokTranscriber.defaultModelId,
                ),
                onSubmitted: settingsCtrl.setGeminiModelId,
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () async {
            await settingsCtrl.setGeminiModelId(_modelIdController.text);
            if (context.mounted) {
              Navigator.of(context).pop();
            }
          },
          child: const Text('Done'),
        ),
      ],
    );
  }
}
