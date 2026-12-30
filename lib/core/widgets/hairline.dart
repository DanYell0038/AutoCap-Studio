import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// 1px horizontal hairline divider using the Studio Obsidian border color.
class HorizontalHairline extends StatelessWidget {
  const HorizontalHairline({super.key, this.color = AppColors.border});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(height: 1, color: color);
  }
}

/// 1px vertical hairline divider using the Studio Obsidian border color.
class VerticalHairline extends StatelessWidget {
  const VerticalHairline({super.key, this.color = AppColors.border});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, color: color);
  }
}
