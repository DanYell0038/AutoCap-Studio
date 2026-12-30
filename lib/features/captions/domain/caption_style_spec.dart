import 'package:flutter/foundation.dart';

import 'caption_models.dart';

/// Shared visual specification consumed by BOTH the live Flutter preview
/// (`CaptionOverlay`) and burned-in `.ass` export (`AssSubtitleGenerator`)
/// to guarantee preview ↔ export parity using only bundled fonts.
@immutable
class CaptionStyleSpec {
  const CaptionStyleSpec({
    required this.styleId,
    required this.fontFamily,
    required this.fontWeightValue,
    required this.italic,
    required this.letterSpacing,
    required this.baseTextArgb,
    required this.outlineArgb,
    required this.outlineWidth,
    required this.shadowArgb,
    required this.shadowDepth,
    required this.hasBoxBackground,
    required this.boxFillArgb,
    required this.useHighlightAsBoxFill,
    required this.hasPopIn,
    required this.hasGlow,
    required this.hasChromaticSplit,
    required this.hasActiveUnderline,
  });

  final CaptionStyleId styleId;

  /// Must be one of the bundled font families in `assets/fonts/`:
  /// `'Inter'`, `'Poppins'`, or `'Anton'`.
  final String fontFamily;

  /// Numeric font weight (`400..900`) for Flutter rendering.
  final int fontWeightValue;
  final bool italic;
  final double letterSpacing;

  final int baseTextArgb;
  final int outlineArgb;

  /// Outline thickness at 1080p reference height.
  final double outlineWidth;
  final int shadowArgb;

  /// Drop shadow offset at 1080p reference height.
  final double shadowDepth;

  final bool hasBoxBackground;
  final int boxFillArgb;
  final bool useHighlightAsBoxFill;

  final bool hasPopIn;
  final bool hasGlow;
  final bool hasChromaticSplit;
  final bool hasActiveUnderline;

  /// Returns `true` when [argb] is light enough that dark text reads better.
  static bool isLightColor(int argb) {
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;
    final luma = 0.299 * r + 0.587 * g + 0.114 * b;
    return luma > 150;
  }

  /// Resolves the shared visual spec for [styleId].
  static CaptionStyleSpec forStyle(CaptionStyleId styleId) {
    return switch (styleId) {
      CaptionStyleId.viralPop => const CaptionStyleSpec(
        styleId: CaptionStyleId.viralPop,
        fontFamily: 'Poppins',
        fontWeightValue: 900,
        italic: false,
        letterSpacing: 0.4,
        baseTextArgb: 0xFFFFFFFF,
        outlineArgb: 0xFF000000,
        outlineWidth: 5.0,
        shadowArgb: 0xCC000000,
        shadowDepth: 3.5,
        hasBoxBackground: false,
        boxFillArgb: 0x00000000,
        useHighlightAsBoxFill: false,
        hasPopIn: true,
        hasGlow: false,
        hasChromaticSplit: false,
        hasActiveUnderline: false,
      ),
      CaptionStyleId.aesthetic => const CaptionStyleSpec(
        styleId: CaptionStyleId.aesthetic,
        fontFamily: 'Inter',
        fontWeightValue: 600,
        italic: false,
        letterSpacing: 0.2,
        baseTextArgb: 0xFFF4F6FA,
        outlineArgb: 0x80090B10,
        outlineWidth: 1.2,
        shadowArgb: 0xB3000000,
        shadowDepth: 3.0,
        hasBoxBackground: false,
        boxFillArgb: 0x00000000,
        useHighlightAsBoxFill: false,
        hasPopIn: false,
        hasGlow: false,
        hasChromaticSplit: false,
        hasActiveUnderline: false,
      ),
      CaptionStyleId.neonGlow => const CaptionStyleSpec(
        styleId: CaptionStyleId.neonGlow,
        fontFamily: 'Poppins',
        fontWeightValue: 700,
        italic: false,
        letterSpacing: 0.3,
        baseTextArgb: 0xFFF4F6FA,
        outlineArgb: 0xFF0B0E17,
        outlineWidth: 2.0,
        shadowArgb: 0x80000000,
        shadowDepth: 0.0,
        hasBoxBackground: true,
        boxFillArgb: 0xC80C101B,
        useHighlightAsBoxFill: false,
        hasPopIn: false,
        hasGlow: true,
        hasChromaticSplit: false,
        hasActiveUnderline: false,
      ),
      CaptionStyleId.stickerBox => const CaptionStyleSpec(
        styleId: CaptionStyleId.stickerBox,
        fontFamily: 'Poppins',
        fontWeightValue: 800,
        italic: false,
        letterSpacing: 0.5,
        baseTextArgb: 0xFF090B10,
        outlineArgb: 0x00000000,
        outlineWidth: 0.0,
        shadowArgb: 0x80000000,
        shadowDepth: 2.0,
        hasBoxBackground: true,
        boxFillArgb: 0xFFFFD43B,
        useHighlightAsBoxFill: true,
        hasPopIn: true,
        hasGlow: false,
        hasChromaticSplit: false,
        hasActiveUnderline: false,
      ),
      CaptionStyleId.chromatic => const CaptionStyleSpec(
        styleId: CaptionStyleId.chromatic,
        fontFamily: 'Anton',
        fontWeightValue: 400,
        italic: true,
        letterSpacing: 1.2,
        baseTextArgb: 0xFFFFFFFF,
        outlineArgb: 0xFF000000,
        outlineWidth: 3.5,
        shadowArgb: 0x99000000,
        shadowDepth: 2.0,
        hasBoxBackground: false,
        boxFillArgb: 0x00000000,
        useHighlightAsBoxFill: false,
        hasPopIn: true,
        hasGlow: false,
        hasChromaticSplit: true,
        hasActiveUnderline: false,
      ),
      CaptionStyleId.editorial => const CaptionStyleSpec(
        styleId: CaptionStyleId.editorial,
        fontFamily: 'Inter',
        fontWeightValue: 700,
        italic: false,
        letterSpacing: 0.1,
        baseTextArgb: 0xFFF4F6FA,
        outlineArgb: 0xCC090B10,
        outlineWidth: 2.0,
        shadowArgb: 0xAA000000,
        shadowDepth: 2.5,
        hasBoxBackground: false,
        boxFillArgb: 0x00000000,
        useHighlightAsBoxFill: false,
        hasPopIn: false,
        hasGlow: false,
        hasChromaticSplit: false,
        hasActiveUnderline: true,
      ),
    };
  }
}
