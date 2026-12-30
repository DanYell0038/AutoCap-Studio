import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/hairline.dart';
import '../shared/video_stage.dart';
import 'inspector_panel.dart';
import 'media_pane.dart';
import 'timeline_panel.dart';
import 'top_action_bar.dart';

/// 3-pane pro workstation layout for Windows / wide viewports (>= 900px).
class DesktopWorkspace extends StatelessWidget {
  const DesktopWorkspace({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Column(
        children: [
          TopActionBar(),
          HorizontalHairline(),
          Expanded(
            child: Row(
              children: [
                MediaPane(),
                VerticalHairline(),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: VideoStage()),
                      HorizontalHairline(),
                      TimelinePanel(),
                    ],
                  ),
                ),
                VerticalHairline(),
                InspectorPanel(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
