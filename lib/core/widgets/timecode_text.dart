import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../utils/timecode.dart';

/// Tabular monospaced timecode label.
class TimecodeText extends StatelessWidget {
  const TimecodeText(
    this.duration, {
    super.key,
    this.size = 12,
    this.weight = FontWeight.w500,
    this.color = AppColors.textSecondary,
    this.forceHours = false,
  });

  final Duration duration;
  final double size;
  final FontWeight weight;
  final Color color;
  final bool forceHours;

  @override
  Widget build(BuildContext context) {
    return Text(
      formatTimecode(duration, forceHours: forceHours),
      style: AppTypography.mono(size: size, weight: weight, color: color),
    );
  }
}
