import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

/// Precision hardware-inspired slider with a sleek `2px` track, machined
/// `10px × 14px` vertical pill thumb in `#F3F3F5`, right-aligned tabular
/// monospace readout, and double-tap to reset to [defaultValue].
class StudioSlider extends StatelessWidget {
  const StudioSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    this.label,
    this.valueText,
    this.leading,
    this.defaultValue,
    this.onChangeEnd,
    this.activeColor = AppColors.accent,
  });

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final String? valueText;
  final Widget? leading;
  final double? defaultValue;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final Color activeColor;

  void _handleReset() {
    if (defaultValue == null || onChanged == null) return;
    final clamped = defaultValue!.clamp(min, max);
    onChanged!(clamped);
    onChangeEnd?.call(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    final safeMax = max > min ? max : min + 1.0;
    final clampedValue = value.clamp(min, safeMax);

    final sliderWidget = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 2,
        activeTrackColor: enabled
            ? activeColor
            : AppColors.textMuted.withValues(alpha: 0.35),
        inactiveTrackColor: AppColors.wellBorder,
        thumbColor: enabled ? AppColors.accent : AppColors.textMuted,
        overlayColor: AppColors.accent.withValues(alpha: 0.12),
        thumbShape: const _MachinedPillThumbShape(),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
        trackShape: const _FlushTrackShape(),
        tickMarkShape: SliderTickMarkShape.noTickMark,
      ),
      child: SizedBox(
        height: 28,
        child: Slider(
          value: clampedValue,
          min: min,
          max: safeMax,
          divisions: divisions,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: (defaultValue != null && enabled) ? _handleReset : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null || valueText != null || leading != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 4)],
                  if (label != null)
                    Expanded(
                      child: Text(
                        label!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: enabled
                                  ? AppColors.textSecondary
                                  : AppColors.textMuted,
                            ),
                      ),
                    )
                  else
                    const Spacer(),
                  if (valueText != null)
                    Text(
                      valueText!,
                      style: AppTypography.mono(
                        size: 11,
                        color: enabled
                            ? AppColors.textPrimary
                            : AppColors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
          sliderWidget,
        ],
      ),
    );
  }
}

class _MachinedPillThumbShape extends SliderComponentShape {
  const _MachinedPillThumbShape();

  static const double _width = 10;
  static const double _height = 14;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size(_width, _height);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final rect = Rect.fromCenter(
      center: center,
      width: _width,
      height: _height,
    );
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(2.5));

    final fillColor = sliderTheme.thumbColor ?? AppColors.accent;
    canvas.drawRRect(rrect, Paint()..color = fillColor);
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = AppColors.canvas
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Subtle machined center notch line.
    canvas.drawLine(
      Offset(center.dx, center.dy - 3),
      Offset(center.dx, center.dy + 3),
      Paint()
        ..color = AppColors.canvas.withValues(alpha: 0.35)
        ..strokeWidth = 1.0,
    );
  }
}

class _FlushTrackShape extends RoundedRectSliderTrackShape {
  const _FlushTrackShape();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight ?? 2.0;
    final trackLeft = offset.dx + 5;
    final trackTop = offset.dy + (parentBox.size.height - trackHeight) / 2;
    final trackWidth = (parentBox.size.width - 10).clamp(0.0, double.infinity);
    return Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight);
  }
}
