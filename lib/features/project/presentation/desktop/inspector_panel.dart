import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../captions/presentation/caption_style_panel.dart';
import '../../../captions/presentation/caption_text_panel.dart';
import '../../../watermark/presentation/watermark_panel.dart';

/// 320px right desktop inspector with Style, Text, and Mark tabs.
class InspectorPanel extends StatelessWidget {
  const InspectorPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AppSpacing.inspectorWidth,
      color: AppColors.panel,
      child: const DefaultTabController(
        length: 3,
        child: Column(
          children: [
            TabBar(
              tabs: [
                Tab(text: 'Style'),
                Tab(text: 'Text'),
                Tab(text: 'Mark'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  SingleChildScrollView(child: CaptionStylePanel()),
                  SingleChildScrollView(child: CaptionTextPanel()),
                  SingleChildScrollView(child: WatermarkPanel()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
