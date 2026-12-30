import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/hairline.dart';
import '../../../../core/widgets/panel_section_header.dart';
import '../shared/clips_panel.dart';
import '../shared/music_panel.dart';

/// 260px left desktop pane holding Clips and background Music controls.
class MediaPane extends StatelessWidget {
  const MediaPane({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AppSpacing.leftPaneWidth,
      color: AppColors.panel,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.g3),
        children: const [
          PanelSectionHeader(title: 'Clips'),
          ClipsPanel(),
          SizedBox(height: AppSpacing.g4),
          HorizontalHairline(),
          SizedBox(height: AppSpacing.g4),
          PanelSectionHeader(title: 'Music'),
          MusicPanel(),
        ],
      ),
    );
  }
}
