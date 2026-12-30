import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/studio_slider.dart';

/// Studio Obsidian HSV + hex color picker modal for custom caption highlights.
class CustomColorPickerDialog extends StatefulWidget {
  const CustomColorPickerDialog({super.key, required this.initialArgb});

  final int initialArgb;

  static Future<int?> show(BuildContext context, int initialArgb) {
    return showDialog<int>(
      context: context,
      builder: (_) => CustomColorPickerDialog(initialArgb: initialArgb),
    );
  }

  @override
  State<CustomColorPickerDialog> createState() =>
      _CustomColorPickerDialogState();
}

class _CustomColorPickerDialogState extends State<CustomColorPickerDialog> {
  late HSVColor _hsv;
  late TextEditingController _hexController;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(Color(widget.initialArgb));
    _hexController = TextEditingController(text: _formatHex(_hsv.toColor()));
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  static String _formatHex(Color c) {
    final argb = c.toARGB32() & 0x00FFFFFF;
    return '#${argb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  void _updateHsv(HSVColor next) {
    setState(() {
      _hsv = next;
      _hexController.text = _formatHex(next.toColor());
    });
  }

  void _applyHex(String raw) {
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length != 6) return;
    final parsed = int.tryParse(cleaned, radix: 16);
    if (parsed == null) return;
    setState(() {
      _hsv = HSVColor.fromColor(Color(0xFF000000 | parsed));
    });
  }

  @override
  Widget build(BuildContext context) {
    final preview = _hsv.toColor();

    return AlertDialog(
      title: const Text('Custom Highlight Color'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 44,
              decoration: BoxDecoration(
                color: preview,
                borderRadius: BorderRadius.circular(AppSpacing.rSm),
                border: Border.all(color: AppColors.border),
              ),
              alignment: Alignment.center,
              child: Text(
                _formatHex(preview),
                style: AppTypography.mono(
                  weight: FontWeight.w700,
                  color: preview.computeLuminance() > 0.5
                      ? AppColors.canvas
                      : AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.g3),
            _LabeledHsvSlider(
              label: 'Hue',
              value: _hsv.hue,
              max: 360,
              valueLabel: '${_hsv.hue.round()}°',
              onChanged: (v) => _updateHsv(_hsv.withHue(v)),
            ),
            _LabeledHsvSlider(
              label: 'Saturation',
              value: _hsv.saturation,
              max: 1.0,
              valueLabel: '${(_hsv.saturation * 100).round()}%',
              onChanged: (v) => _updateHsv(_hsv.withSaturation(v)),
            ),
            _LabeledHsvSlider(
              label: 'Brightness',
              value: _hsv.value,
              max: 1.0,
              valueLabel: '${(_hsv.value * 100).round()}%',
              onChanged: (v) => _updateHsv(_hsv.withValue(v)),
            ),
            const SizedBox(height: AppSpacing.g2),
            TextField(
              controller: _hexController,
              decoration: const InputDecoration(
                labelText: 'Hex (#RRGGBB)',
                hintText: '#FFD43B',
              ),
              onChanged: _applyHex,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(preview.toARGB32()),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _LabeledHsvSlider extends StatelessWidget {
  const _LabeledHsvSlider({
    required this.label,
    required this.value,
    required this.max,
    required this.valueLabel,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double max;
  final String valueLabel;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.g2),
      child: StudioSlider(
        label: label,
        valueText: valueLabel,
        value: value.clamp(0.0, max),
        max: max,
        onChanged: onChanged,
      ),
    );
  }
}
