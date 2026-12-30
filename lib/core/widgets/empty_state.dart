import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Architectural matte empty state without nested card clutter.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(compact ? AppSpacing.g3 : AppSpacing.g5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: compact ? 36 : 44,
              height: compact ? 36 : 44,
              decoration: BoxDecoration(
                color: AppColors.well,
                borderRadius: BorderRadius.circular(AppSpacing.rSm),
                border: Border.all(color: AppColors.wellBorder),
              ),
              child: Icon(
                icon,
                size: compact ? 17 : 20,
                color: AppColors.textSecondary,
              ),
            ),
            SizedBox(height: compact ? AppSpacing.g2 : AppSpacing.g3),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.g1),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary, fontSize: 12),
            ),
            if (action != null) ...[
              SizedBox(height: compact ? AppSpacing.g3 : AppSpacing.g4),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
