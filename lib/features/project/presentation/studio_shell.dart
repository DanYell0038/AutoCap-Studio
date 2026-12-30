import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import 'desktop/desktop_workspace.dart';
import 'mobile/mobile_workspace.dart';
import 'studio_shortcuts.dart';

/// Adaptive root shell selecting Desktop (>= 900px) or Mobile (< 900px).
class StudioShell extends StatelessWidget {
  const StudioShell({super.key});

  @override
  Widget build(BuildContext context) {
    return StudioShortcuts(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= AppSpacing.desktopBreakpoint) {
            return const DesktopWorkspace(key: Key('desktop-workspace'));
          }
          return const MobileWorkspace(key: Key('mobile-workspace'));
        },
      ),
    );
  }
}
