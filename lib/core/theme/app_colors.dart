import 'package:material_ui/material_ui.dart';

/// "Carbon Hardware" neutral color-grading palette (zero blue cast).
abstract final class AppColors {
  /// True neutral black-carbon stage / canvas.
  static const Color canvas = Color(0xFF09090B);

  /// Primary matte-carbon panel surface.
  static const Color panel = Color(0xFF121214);

  /// Recessed control wells (slider troughs, inputs, segmented wells).
  static const Color well = Color(0xFF0B0B0D);
  static const Color wellBorder = Color(0xFF222226);

  /// Elevated interactive controls & active surfaces.
  static const Color card = Color(0xFF1C1C20);
  static const Color cardHover = Color(0xFF242429);

  /// Active plate inside flat recessed hardware segmented toggles.
  static const Color activePlate = Color(0xFF232328);
  static const Color activePlateHighlight = Color(0x14FFFFFF);

  /// Crisp hairline structural dividers.
  static const Color border = Color(0xFF252529);

  /// Docked mobile bottom bar surface and top hairline.
  static const Color mobileBar = Color(0xFF101012);
  static const Color mobileBarBorder = Color(0xFF242428);

  /// Primary interactive accent: monochrome Bone White with dark carbon ink.
  static const Color accent = Color(0xFFF3F3F5);
  static const Color accentInk = Color(0xFF09090B);
  static const Color accentPressed = Color(0xFFDCDCE0);

  /// Precision signal accent: Cinema/Hardware Vermilion reserved strictly for
  /// playhead needle, active audio/transcribe indicator, live active-word
  /// marker, and warning highlights.
  static const Color signal = Color(0xFFF05A28);

  /// Status colors.
  static const Color success = Color(0xFF2DD488);
  static const Color destructive = Color(0xFFE5484D);

  /// Typography hierarchy.
  static const Color textPrimary = Color(0xFFF3F3F5);
  static const Color textSecondary = Color(0xFF8E8E96);
  static const Color textMuted = Color(0xFF55555C);
  static const Color sectionLabel = Color(0xFF76767E);

  /// Preset highlight colors for active caption words.
  static const List<int> captionSwatches = <int>[
    0xFFFFD43B, // Cinema yellow
    0xFFF05A28, // Hardware vermilion
    0xFF2DD488, // Studio emerald
    0xFF2EE6D6, // Electric cyan
    0xFFFF4D8D, // Vivid rose
    0xFFF3F3F5, // Bone white
  ];
}
