import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Compact machined square icon button for pro NLE toolbars.
class StudioIconButton extends StatelessWidget {
  const StudioIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
    this.active = false,
    this.signal = false,
    this.size = 30,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final bool active;
  final bool signal;
  final double size;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final resolvedColor = !enabled
        ? AppColors.textMuted
        : signal
        ? AppColors.signal
        : (active ? AppColors.textPrimary : (color ?? AppColors.textSecondary));

    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? AppColors.activePlate : Colors.transparent,
        borderRadius: BorderRadius.circular(AppSpacing.rSm),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AppSpacing.rSm),
          hoverColor: AppColors.card,
          child: Container(
            width: size,
            height: size,
            decoration: active
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(AppSpacing.rSm),
                    border: Border.all(color: AppColors.border),
                  )
                : null,
            child: Icon(icon, size: 16, color: resolvedColor),
          ),
        ),
      ),
    );
  }
}
