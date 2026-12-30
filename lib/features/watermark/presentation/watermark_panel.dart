import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/hairline.dart';
import '../../../core/widgets/panel_section_header.dart';
import '../../../core/widgets/studio_icon_button.dart';
import '../../../core/widgets/studio_segmented_control.dart';
import '../../../core/widgets/studio_slider.dart';
import '../../project/application/editor_document_controller.dart';
import '../../project/application/project_controller.dart';
import '../application/watermark_selection_provider.dart';
import '../domain/watermark_models.dart';

/// Multi-box watermark removal inspector supporting Smart Clone (default),
/// Auto Corner Crop / Edge Zoom, Grain-Matched Edge Inpaint, and Privacy Blur,
/// plus a Preview / Wireframe toggle.
class WatermarkPanel extends ConsumerWidget {
  const WatermarkPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wm = ref.watch(editorDocumentProvider).watermark;
    final selectedId = ref.watch(selectedWatermarkBoxIdProvider);
    final videoSize =
        ref.watch(projectControllerProvider).primaryVideoSize ??
        const Size(1920, 1080);
    final editor = ref.read(editorHistoryProvider.notifier);
    final selector = ref.read(selectedWatermarkBoxIdProvider.notifier);

    final hasValidSelection =
        selectedId != null && wm.boxes.any((b) => b.id == selectedId);

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.g3),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        const PanelSectionHeader(title: 'Canvas Overlay'),
        StudioSegmentedControl<bool>(
          segments: const [
            StudioSegment<bool>(
              value: true,
              label: 'Wireframe',
              icon: Icons.crop_free_rounded,
            ),
            StudioSegment<bool>(
              value: false,
              label: 'Clean Preview',
              icon: Icons.visibility_outlined,
            ),
          ],
          selected: wm.showWireframes,
          onChanged: editor.setShowWireframes,
        ),
        const SizedBox(height: AppSpacing.g3),
        const HorizontalHairline(),
        const SizedBox(height: AppSpacing.g3),
        const PanelSectionHeader(title: 'Removal Engine'),
        LayoutBuilder(
          builder: (context, constraints) {
            final itemW = (constraints.maxWidth - AppSpacing.g2) / 2;
            return Wrap(
              spacing: AppSpacing.g2,
              runSpacing: AppSpacing.g2,
              children: [
                for (final mode in WatermarkMode.values)
                  SizedBox(
                    width: itemW,
                    child: _ModePlate(
                      mode: mode,
                      selected: wm.mode == mode,
                      onTap: () => editor.setWatermarkMode(mode),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.g3),
        // Mode-specific precision controls
        if (wm.mode == WatermarkMode.smartClone) ...[
          const PanelSectionHeader(title: 'Sample Direction'),
          StudioSegmentedControl<CloneSampleDirection>(
            segments: [
              for (final dir in CloneSampleDirection.values)
                StudioSegment<CloneSampleDirection>(
                  value: dir,
                  label: dir.label,
                ),
            ],
            selected: wm.cloneDirection,
            onChanged: editor.setCloneDirection,
          ),
          const SizedBox(height: AppSpacing.g2),
          Text(
            'Clones clean adjacent texture with a feathered alpha edge — zero '
            'blurry smear.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ] else if (wm.mode == WatermarkMode.autoCornerCrop) ...[
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: wm.boxes.isEmpty
                      ? null
                      : () {
                          final applied = editor.applyAutoCornerCrop();
                          if (applied) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Applied directional corner crop to clear marks.',
                                ),
                              ),
                            );
                          }
                        },
                  icon: const Icon(Icons.crop_rounded, size: 15),
                  label: const Text('Auto-Crop to Clear Marks'),
                ),
              ),
              if (wm.directionalCrop != null) ...[
                const SizedBox(width: AppSpacing.g2),
                StudioIconButton(
                  icon: Icons.restart_alt_rounded,
                  tooltip: 'Reset directional crop',
                  onPressed: editor.clearDirectionalCrop,
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.g3),
          StudioSlider(
            label: wm.directionalCrop != null
                ? 'Uniform Edge Zoom (overrides auto-crop)'
                : 'Uniform Edge Zoom',
            valueText: wm.directionalCrop != null
                ? 'AUTO ${((1.0 - wm.directionalCrop!.width) * 100).round()}%'
                : '${(wm.edgeZoomPercent * 100).round()}%',
            value: wm.directionalCrop != null
                ? (1.0 - wm.directionalCrop!.width).clamp(0.0, 0.25)
                : wm.edgeZoomPercent,
            max: 0.25,
            divisions: 25,
            defaultValue: 0.08,
            onChanged: (value) =>
                editor.setEdgeZoomPercent(value, coalesceKey: 'wm_edge_zoom'),
            onChangeEnd: (_) => editor.endCoalescing(),
          ),
          Text(
            '100% crisp original pixels. Auto-Crop anchors away from corners '
            'to lose half as much picture as centered zoom.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ] else if (wm.mode == WatermarkMode.edgeInpaint) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  'Localized grain match',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              Switch(value: wm.grainMatch, onChanged: editor.setGrainMatch),
            ],
          ),
          Text(
            'Interpolates surrounding edge pixels (delogo) with optional '
            'subtle film grain so patches blend naturally.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ] else ...[
          Text(
            'Applies a localized box blur over the masked region for privacy '
            'redaction.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: AppSpacing.g3),
        const HorizontalHairline(),
        const SizedBox(height: AppSpacing.g3),
        PanelSectionHeader(
          title: hasValidSelection
              ? 'Snap Selected Box'
              : 'Corner Presets (Add Box)',
          trailing: TextButton.icon(
            onPressed: () {
              editor.addWatermarkBox(WatermarkCorner.bottomRight);
              final boxes = ref.read(editorDocumentProvider).watermark.boxes;
              if (boxes.isNotEmpty) {
                selector.select(boxes.last.id);
              }
            },
            icon: const Icon(Icons.add_rounded, size: 15),
            label: const Text('Add box'),
          ),
        ),
        Wrap(
          spacing: AppSpacing.g2,
          runSpacing: AppSpacing.g2,
          children: [
            for (final corner in WatermarkCorner.values)
              OutlinedButton(
                onPressed: () {
                  if (hasValidSelection) {
                    editor.applyCornerPreset(selectedId, corner);
                  } else {
                    editor.addWatermarkBox(corner);
                    final boxes = ref
                        .read(editorDocumentProvider)
                        .watermark
                        .boxes;
                    if (boxes.isNotEmpty) {
                      selector.select(boxes.last.id);
                    }
                  }
                },
                child: Text(corner.label),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.g3),
        const HorizontalHairline(),
        const SizedBox(height: AppSpacing.g3),
        const PanelSectionHeader(title: 'Active Boxes'),
        if (wm.boxes.isEmpty)
          const EmptyState(
            icon: Icons.layers_outlined,
            title: 'No watermark boxes',
            subtitle: 'Tap a corner preset above to place a box.',
            compact: true,
          )
        else
          Column(
            children: [
              for (var i = 0; i < wm.boxes.length; i++)
                _WatermarkBoxTile(
                  index: i,
                  box: wm.boxes[i],
                  selected: wm.boxes[i].id == selectedId,
                  videoSize: videoSize,
                  onTap: () => selector.select(
                    wm.boxes[i].id == selectedId ? null : wm.boxes[i].id,
                  ),
                  onDelete: () {
                    if (selectedId == wm.boxes[i].id) {
                      selector.select(null);
                    }
                    editor.removeWatermarkBox(wm.boxes[i].id);
                  },
                ),
            ],
          ),
      ],
    );
  }
}

class _ModePlate extends StatelessWidget {
  const _ModePlate({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final WatermarkMode mode;
  final bool selected;
  final VoidCallback onTap;

  IconData _icon() {
    return switch (mode) {
      WatermarkMode.smartClone => Icons.content_copy_rounded,
      WatermarkMode.autoCornerCrop => Icons.crop_rounded,
      WatermarkMode.edgeInpaint => Icons.layers_outlined,
      WatermarkMode.privacyBlur => Icons.blur_on_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.activePlate : AppColors.well,
      borderRadius: BorderRadius.circular(AppSpacing.rSm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.rSm),
        hoverColor: AppColors.cardHover,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSpacing.rSm),
            border: Border.all(
              color: selected ? AppColors.accent : AppColors.wellBorder,
              width: selected ? 1.25 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(
                _icon(),
                size: 14,
                color: selected
                    ? AppColors.textPrimary
                    : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  mode.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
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

class _WatermarkBoxTile extends StatelessWidget {
  const _WatermarkBoxTile({
    required this.index,
    required this.box,
    required this.selected,
    required this.videoSize,
    required this.onTap,
    required this.onDelete,
  });

  final int index;
  final WatermarkBox box;
  final bool selected;
  final Size videoSize;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final px = box.rect.toPixelRect(
      videoSize.width.round(),
      videoSize.height.round(),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected ? AppColors.card : AppColors.well,
        borderRadius: BorderRadius.circular(AppSpacing.rSm),
        child: InkWell(
          onTap: onTap,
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
                color: selected ? AppColors.accent : AppColors.wellBorder,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.crop_free_rounded,
                  size: 15,
                  color: selected
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.g2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Box ${index + 1}',
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontSize: 12),
                      ),
                      Text(
                        '${px.x},${px.y} · ${px.width}×${px.height}px',
                        style: AppTypography.mono(
                          size: 10,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                StudioIconButton(
                  icon: Icons.delete_outline_rounded,
                  tooltip: 'Remove box',
                  color: AppColors.destructive,
                  size: 26,
                  onPressed: onDelete,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
