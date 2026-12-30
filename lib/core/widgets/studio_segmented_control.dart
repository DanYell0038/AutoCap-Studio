import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Item descriptor for [StudioSegmentedControl].
class StudioSegment<T> {
  const StudioSegment({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// Flat recessed hardware segmented toggle (`#0B0B0D` well + `#232328` active
/// plate with subtle `1px` top highlight `Color(0x14FFFFFF)`).
class StudioSegmentedControl<T> extends StatelessWidget {
  const StudioSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<StudioSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.well,
        borderRadius: BorderRadius.circular(AppSpacing.rSm),
        border: Border.all(color: AppColors.wellBorder),
      ),
      child: Row(
        children: [
          for (final seg in segments)
            Expanded(
              child: _SegmentPlate<T>(
                segment: seg,
                active: seg.value == selected,
                onTap: () => onChanged(seg.value),
              ),
            ),
        ],
      ),
    );
  }
}

class _SegmentPlate<T> extends StatelessWidget {
  const _SegmentPlate({
    required this.segment,
    required this.active,
    required this.onTap,
  });

  final StudioSegment<T> segment;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.rXs),
          child: Container(
            height: 28,
            decoration: active
                ? BoxDecoration(
                    color: AppColors.activePlate,
                    borderRadius: BorderRadius.circular(AppSpacing.rXs),
                    border: Border.all(color: AppColors.border),
                  )
                : null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (active)
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 1,
                    child: ColoredBox(color: AppColors.activePlateHighlight),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (segment.icon != null) ...[
                        Icon(
                          segment.icon,
                          size: 13,
                          color: active
                              ? AppColors.textPrimary
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          segment.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: active
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: active
                                ? AppColors.textPrimary
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
