import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/utils/timecode.dart';
import '../../../core/widgets/studio_slider.dart';
import '../../project/application/editor_document_controller.dart';

/// Precision timing offset sync bar (`-5.00s` to `+5.00s`, 10ms resolution)
/// with double-tap reset and tactile `-100ms / -25ms / 0.00s / +25ms / +100ms`
/// nudge controls.
class CaptionSyncBar extends ConsumerWidget {
  const CaptionSyncBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offset = ref.watch(
      editorDocumentProvider.select((d) => d.captions.settings.timingOffset),
    );
    final editor = ref.read(editorHistoryProvider.notifier);
    final offsetSec = offset.inMilliseconds / 1000.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioSlider(
          label: 'Timing offset',
          valueText: formatSignedSeconds(offset),
          value: offsetSec,
          min: -5.0,
          max: 5.0,
          divisions: 1000,
          defaultValue: 0.0,
          activeColor: offset == Duration.zero
              ? AppColors.accent
              : AppColors.signal,
          onChanged: (seconds) => editor.updateCaptionSettings(
            (s) => s.copyWith(
              timingOffset: Duration(milliseconds: (seconds * 1000).round()),
            ),
            coalesceKey: 'caption_timing_offset',
          ),
          onChangeEnd: (_) => editor.endCoalescing(),
        ),
        const SizedBox(height: AppSpacing.g1),
        Row(
          children: [
            _NudgeButton(
              label: '-100ms',
              onTap: () =>
                  editor.nudgeTimingOffset(const Duration(milliseconds: -100)),
            ),
            const SizedBox(width: 4),
            _NudgeButton(
              label: '-25ms',
              onTap: () =>
                  editor.nudgeTimingOffset(const Duration(milliseconds: -25)),
            ),
            const SizedBox(width: 4),
            _NudgeButton(
              label: '0.00s',
              highlighted: offset == Duration.zero,
              onTap: () => editor.updateCaptionSettings(
                (s) => s.copyWith(timingOffset: Duration.zero),
              ),
            ),
            const SizedBox(width: 4),
            _NudgeButton(
              label: '+25ms',
              onTap: () =>
                  editor.nudgeTimingOffset(const Duration(milliseconds: 25)),
            ),
            const SizedBox(width: 4),
            _NudgeButton(
              label: '+100ms',
              onTap: () =>
                  editor.nudgeTimingOffset(const Duration(milliseconds: 100)),
            ),
          ],
        ),
      ],
    );
  }
}

class _NudgeButton extends StatelessWidget {
  const _NudgeButton({
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: highlighted ? AppColors.activePlate : AppColors.well,
        borderRadius: BorderRadius.circular(AppSpacing.rXs),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSpacing.rXs),
          hoverColor: AppColors.cardHover,
          child: Container(
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSpacing.rXs),
              border: Border.all(
                color: highlighted ? AppColors.border : AppColors.wellBorder,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  label,
                  style: AppTypography.mono(
                    size: 10,
                    weight: highlighted ? FontWeight.w600 : FontWeight.w500,
                    color: highlighted
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
