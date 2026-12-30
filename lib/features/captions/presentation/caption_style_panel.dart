import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/hairline.dart';
import '../../../core/widgets/panel_section_header.dart';
import '../../../core/widgets/studio_segmented_control.dart';
import '../../../core/widgets/studio_slider.dart';
import '../../project/application/editor_document_controller.dart';
import '../data/subtitle_export_service.dart';
import '../domain/caption_models.dart';
import '../domain/caption_style_spec.dart';
import 'caption_sync_bar.dart';
import 'custom_color_picker_dialog.dart';

/// Caption styling inspector (miniature-accurate 6 style tiles, recessed
/// hardware toggles, swatches + custom color picker, precision sliders,
/// timing sync bar, and .SRT / .ASS export).
class CaptionStylePanel extends ConsumerWidget {
  const CaptionStylePanel({super.key});

  Future<void> _exportSubtitle(
    BuildContext context,
    WidgetRef ref, {
    required bool isAss,
  }) async {
    final exporter = ref.read(subtitleExportServiceProvider);
    final uri = isAss ? await exporter.exportAss() : await exporter.exportSrt();
    if (!context.mounted || uri == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Exported ${isAss ? '.ASS' : '.SRT'} subtitle file.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(editorDocumentProvider).captions.settings;
    final hasCues = ref.watch(syncedCuesProvider).isNotEmpty;
    final editor = ref.read(editorHistoryProvider.notifier);

    final isCustomColor = !AppColors.captionSwatches.contains(
      settings.highlightArgb,
    );

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.g3),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        const PanelSectionHeader(title: 'Style Preset'),
        LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = (constraints.maxWidth - AppSpacing.g2) / 2;
            return Wrap(
              spacing: AppSpacing.g2,
              runSpacing: AppSpacing.g2,
              children: [
                for (final style in CaptionStyleId.values)
                  SizedBox(
                    width: itemWidth,
                    child: _StylePresetTile(
                      styleId: style,
                      highlightArgb: settings.highlightArgb,
                      selected: settings.styleId == style,
                      onTap: () => editor.updateCaptionSettings(
                        (s) => s.copyWith(styleId: style),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.g4),
        const HorizontalHairline(),
        const SizedBox(height: AppSpacing.g3),
        const PanelSectionHeader(title: 'Words Per Line'),
        StudioSegmentedControl<int>(
          segments: const [
            StudioSegment<int>(value: 1, label: '1 word'),
            StudioSegment<int>(value: 2, label: '2 words'),
            StudioSegment<int>(value: 3, label: '3 words'),
          ],
          selected: settings.wordsPerCue,
          onChanged: (value) => editor.updateCaptionSettings(
            (s) => s.copyWith(wordsPerCue: value),
          ),
        ),
        const SizedBox(height: AppSpacing.g4),
        PanelSectionHeader(
          title: 'Highlight Color',
          trailing: Text(
            '#${(settings.highlightArgb & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
            style: AppTypography.mono(size: 10, color: AppColors.textMuted),
          ),
        ),
        Wrap(
          spacing: AppSpacing.g2,
          runSpacing: AppSpacing.g2,
          children: [
            for (final argb in AppColors.captionSwatches)
              _ColorSwatchButton(
                color: Color(argb),
                selected: settings.highlightArgb == argb,
                onTap: () => editor.updateCaptionSettings(
                  (s) => s.copyWith(highlightArgb: argb),
                ),
              ),
            Tooltip(
              message: 'Custom color',
              child: InkWell(
                onTap: () async {
                  final picked = await CustomColorPickerDialog.show(
                    context,
                    settings.highlightArgb,
                  );
                  if (picked != null) {
                    editor.updateCaptionSettings(
                      (s) => s.copyWith(highlightArgb: picked),
                    );
                  }
                },
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isCustomColor
                        ? Color(settings.highlightArgb)
                        : AppColors.well,
                    border: Border.all(
                      color: isCustomColor
                          ? AppColors.textPrimary
                          : AppColors.wellBorder,
                      width: isCustomColor ? 2 : 1,
                    ),
                  ),
                  child: Icon(
                    Icons.colorize_rounded,
                    size: 13,
                    color: isCustomColor
                        ? (Color(settings.highlightArgb).computeLuminance() >
                                  0.5
                              ? AppColors.canvas
                              : AppColors.textPrimary)
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.g4),
        const HorizontalHairline(),
        const SizedBox(height: AppSpacing.g3),
        const PanelSectionHeader(title: 'Typography & Placement'),
        StudioSlider(
          label: 'Font size',
          valueText: '${settings.fontSize.round()} px',
          value: settings.fontSize,
          min: 24,
          max: 120,
          defaultValue: 56,
          onChanged: (value) => editor.updateCaptionSettings(
            (s) => s.copyWith(fontSize: value),
            coalesceKey: 'caption_font_size',
          ),
          onChangeEnd: (_) => editor.endCoalescing(),
        ),
        const SizedBox(height: AppSpacing.g2),
        StudioSlider(
          label: 'Vertical position',
          valueText: '${(settings.verticalPosition * 100).round()}%',
          value: settings.verticalPosition,
          min: 0.05,
          max: 0.95,
          defaultValue: 0.78,
          onChanged: (value) => editor.updateCaptionSettings(
            (s) => s.copyWith(verticalPosition: value),
            coalesceKey: 'caption_y_pos',
          ),
          onChangeEnd: (_) => editor.endCoalescing(),
        ),
        const SizedBox(height: AppSpacing.g1),
        Row(
          children: [
            Expanded(
              child: Text(
                'All-Caps',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            Switch(
              value: settings.allCaps,
              onChanged: (value) => editor.updateCaptionSettings(
                (s) => s.copyWith(allCaps: value),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.g3),
        const HorizontalHairline(),
        const SizedBox(height: AppSpacing.g3),
        const PanelSectionHeader(title: 'Timing Offset'),
        const CaptionSyncBar(),
        const SizedBox(height: AppSpacing.g4),
        const HorizontalHairline(),
        const SizedBox(height: AppSpacing.g3),
        const PanelSectionHeader(title: 'Export Subtitles'),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: hasCues
                    ? () => _exportSubtitle(context, ref, isAss: false)
                    : null,
                icon: const Icon(Icons.subtitles_outlined, size: 14),
                label: const Text('Save .SRT'),
              ),
            ),
            const SizedBox(width: AppSpacing.g2),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: hasCues
                    ? () => _exportSubtitle(context, ref, isAss: true)
                    : null,
                icon: const Icon(Icons.layers_outlined, size: 14),
                label: const Text('Save .ASS'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Dark matte preset tile showing an authentic miniature typographic specimen
/// of the actual font/treatment with a crisp `1.5px` white border when selected.
class _StylePresetTile extends StatelessWidget {
  const _StylePresetTile({
    required this.styleId,
    required this.highlightArgb,
    required this.selected,
    required this.onTap,
  });

  final CaptionStyleId styleId;
  final int highlightArgb;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final spec = CaptionStyleSpec.forStyle(styleId);
    final highlight = Color(highlightArgb);

    return Material(
      color: selected ? AppColors.card : AppColors.well,
      borderRadius: BorderRadius.circular(AppSpacing.rMd),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.rMd),
        hoverColor: AppColors.cardHover,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.g2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSpacing.rMd),
            border: Border.all(
              color: selected ? AppColors.accent : AppColors.wellBorder,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Miniature authentic typographic specimen
              Container(
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.canvas,
                  borderRadius: BorderRadius.circular(AppSpacing.rXs),
                  border: Border.all(color: AppColors.wellBorder),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: _buildSpecimen(spec, highlight),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                styleId.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontSize: 11,
                  color: selected
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSpecimen(CaptionStyleSpec spec, Color highlight) {
    final baseStyle = TextStyle(
      fontFamily: spec.fontFamily,
      fontSize: 12,
      fontWeight: spec.fontWeightValue >= 800
          ? FontWeight.w900
          : (spec.fontWeightValue >= 700 ? FontWeight.w700 : FontWeight.w600),
      fontStyle: spec.italic ? FontStyle.italic : FontStyle.normal,
      letterSpacing: spec.letterSpacing * 0.5,
      color: AppColors.textPrimary,
    );

    return switch (spec.styleId) {
      CaptionStyleId.viralPop => Stack(
        children: [
          Text(
            'POP CAP',
            style: baseStyle.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 3
                ..strokeJoin = StrokeJoin.round
                ..color = Colors.black,
            ),
          ),
          RichText(
            text: TextSpan(
              style: baseStyle,
              children: [
                const TextSpan(text: 'POP '),
                TextSpan(
                  text: 'CAP',
                  style: TextStyle(color: highlight),
                ),
              ],
            ),
          ),
        ],
      ),
      CaptionStyleId.aesthetic => RichText(
        text: TextSpan(
          style: baseStyle.copyWith(fontWeight: FontWeight.w500),
          children: [
            const TextSpan(text: 'Clean '),
            TextSpan(
              text: 'type',
              style: TextStyle(color: highlight),
            ),
          ],
        ),
      ),
      CaptionStyleId.neonGlow => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFF141418),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: highlight.withValues(alpha: 0.7)),
        ),
        child: RichText(
          text: TextSpan(
            style: baseStyle.copyWith(fontSize: 11),
            children: [
              const TextSpan(text: 'NEON '),
              TextSpan(
                text: 'GLOW',
                style: TextStyle(color: highlight),
              ),
            ],
          ),
        ),
      ),
      CaptionStyleId.stickerBox => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: highlight,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          'BADGE',
          style: baseStyle.copyWith(
            fontSize: 11,
            color: CaptionStyleSpec.isLightColor(highlightArgb)
                ? AppColors.canvas
                : AppColors.textPrimary,
          ),
        ),
      ),
      CaptionStyleId.chromatic => Stack(
        children: [
          Transform.translate(
            offset: const Offset(-1.5, -0.5),
            child: Text(
              'ACTION',
              style: baseStyle.copyWith(color: const Color(0xAA00F0FF)),
            ),
          ),
          Transform.translate(
            offset: const Offset(1.5, 0.5),
            child: Text(
              'ACTION',
              style: baseStyle.copyWith(color: const Color(0xAAFF2A85)),
            ),
          ),
          Text('ACTION', style: baseStyle),
        ],
      ),
      CaptionStyleId.editorial => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('EDIT ', style: baseStyle.copyWith(fontSize: 11)),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'LINE',
                style: baseStyle.copyWith(fontSize: 11, color: highlight),
              ),
              Container(width: 26, height: 2, color: highlight),
            ],
          ),
        ],
      ),
    };
  }
}

class _ColorSwatchButton extends StatelessWidget {
  const _ColorSwatchButton({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(
            color: selected ? AppColors.textPrimary : AppColors.wellBorder,
            width: selected ? 2.0 : 1,
          ),
        ),
        child: selected
            ? Icon(
                Icons.check_rounded,
                size: 13,
                color: color.computeLuminance() > 0.5
                    ? AppColors.canvas
                    : AppColors.textPrimary,
              )
            : null,
      ),
    );
  }
}
