/// Architectural radii, spacing, and responsive layout constants.
abstract final class AppSpacing {
  /// 4px: timeline clips, badges, micro tags.
  static const double rXs = 4;

  /// 6px: buttons, inputs, sliders, segmented controls.
  static const double rSm = 6;

  /// 8px: dialogs, sheets, style preset tiles.
  static const double rMd = 8;

  /// 8px: outer container cap (no bubbly pills).
  static const double rLg = 8;

  static const double g1 = 4;
  static const double g2 = 8;
  static const double g3 = 12;
  static const double g4 = 16;
  static const double g5 = 24;

  static const double desktopBreakpoint = 900;
  static const double topBarHeight = 48;
  static const double leftPaneWidth = 260;
  static const double inspectorWidth = 320;
  static const double timelineHeight = 160;

  static const double mobileHeaderHeight = 52;
  static const double mobileStageFraction = 0.48;
  static const double mobileNavHeight = 58;
  static const double mobileBottomPadding = 80;
}
