import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../domain/caption_models.dart';
import '../domain/caption_style_spec.dart';

/// Live Flutter caption renderer matching all 6 `.ass` styles with single-line
/// shrink-to-fit width scaling and smooth pop-in / active-word animations.
class CaptionOverlay extends StatelessWidget {
  const CaptionOverlay({
    super.key,
    required this.cueKey,
    required this.words,
    required this.activeWordIndex,
    required this.settings,
    required this.videoRectHeight,
  });

  /// Stable identifier for the current cue (triggers pop-in when cue changes).
  final String cueKey;
  final List<String> words;
  final int activeWordIndex;
  final CaptionSettings settings;
  final double videoRectHeight;

  static FontWeight _fontWeight(int weight) {
    return switch (weight) {
      <= 400 => FontWeight.w400,
      500 => FontWeight.w500,
      600 => FontWeight.w600,
      700 => FontWeight.w700,
      800 => FontWeight.w800,
      _ => FontWeight.w900,
    };
  }

  @override
  Widget build(BuildContext context) {
    if (words.isEmpty) return const SizedBox.shrink();

    final spec = CaptionStyleSpec.forStyle(settings.styleId);
    final scale = (videoRectHeight / 1080.0).clamp(0.18, 2.0);
    final fontSize = (settings.fontSize * scale).clamp(11.0, 96.0);
    final highlightColor = Color(settings.highlightArgb);
    final displayWords = words
        .map((w) => settings.allCaps ? w.toUpperCase() : w)
        .toList(growable: false);

    final baseStyle = TextStyle(
      fontFamily: spec.fontFamily,
      fontWeight: _fontWeight(spec.fontWeightValue),
      fontStyle: spec.italic ? FontStyle.italic : FontStyle.normal,
      fontSize: fontSize,
      letterSpacing: spec.letterSpacing * scale,
      height: 1.12,
      color: Color(spec.baseTextArgb),
    );

    final Widget rendered = switch (spec.styleId) {
      CaptionStyleId.viralPop => _buildOutlinedWords(
        displayWords: displayWords,
        activeWordIndex: activeWordIndex,
        baseStyle: baseStyle,
        highlightColor: highlightColor,
        outlineColor: Color(spec.outlineArgb),
        outlineWidth: (spec.outlineWidth * scale * 2.0).clamp(1.5, 14.0),
        shadowColor: Color(spec.shadowArgb),
        shadowOffset: Offset(0, (spec.shadowDepth * scale).clamp(1.0, 8.0)),
      ),
      CaptionStyleId.aesthetic => _buildAestheticWords(
        displayWords: displayWords,
        activeWordIndex: activeWordIndex,
        baseStyle: baseStyle,
        highlightColor: highlightColor,
        shadowColor: Color(spec.shadowArgb),
        shadowOffset: Offset(0, (spec.shadowDepth * scale).clamp(1.0, 6.0)),
      ),
      CaptionStyleId.neonGlow => _buildNeonGlowPill(
        displayWords: displayWords,
        activeWordIndex: activeWordIndex,
        baseStyle: baseStyle,
        highlightColor: highlightColor,
        boxFill: Color(spec.boxFillArgb),
        scale: scale,
      ),
      CaptionStyleId.stickerBox => _buildStickerBox(
        displayWords: displayWords,
        activeWordIndex: activeWordIndex,
        baseStyle: baseStyle,
        highlightColor: highlightColor,
        scale: scale,
      ),
      CaptionStyleId.chromatic => _buildChromaticSplit(
        displayWords: displayWords,
        activeWordIndex: activeWordIndex,
        baseStyle: baseStyle,
        highlightColor: highlightColor,
        outlineColor: Color(spec.outlineArgb),
        outlineWidth: (spec.outlineWidth * scale * 1.8).clamp(1.2, 10.0),
        scale: scale,
      ),
      CaptionStyleId.editorial => _buildEditorialUnderline(
        displayWords: displayWords,
        activeWordIndex: activeWordIndex,
        baseStyle: baseStyle,
        highlightColor: highlightColor,
        scale: scale,
      ),
    };

    final singleLine = FittedBox(fit: BoxFit.scaleDown, child: rendered);

    if (!spec.hasPopIn) {
      return singleLine;
    }

    return TweenAnimationBuilder<double>(
      key: ValueKey<String>('${spec.styleId.name}_$cueKey'),
      tween: Tween<double>(begin: 0.86, end: 1.0),
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutBack,
      builder: (context, value, child) =>
          Transform.scale(scale: value, child: child),
      child: singleLine,
    );
  }

  Widget _buildOutlinedWords({
    required List<String> displayWords,
    required int activeWordIndex,
    required TextStyle baseStyle,
    required Color highlightColor,
    required Color outlineColor,
    required double outlineWidth,
    required Color shadowColor,
    required Offset shadowOffset,
  }) {
    final fullText = displayWords.join(' ');
    return Stack(
      alignment: Alignment.center,
      children: [
        // Crisp outline + drop shadow pass
        Text(
          fullText,
          maxLines: 1,
          softWrap: false,
          style: baseStyle.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = outlineWidth
              ..strokeJoin = StrokeJoin.round
              ..color = outlineColor,
            shadows: [
              Shadow(color: shadowColor, offset: shadowOffset, blurRadius: 4),
            ],
          ),
        ),
        // Foreground fill pass with active word highlight
        RichText(
          maxLines: 1,
          softWrap: false,
          text: TextSpan(
            style: baseStyle,
            children: [
              for (var i = 0; i < displayWords.length; i++) ...[
                if (i > 0) const TextSpan(text: ' '),
                TextSpan(
                  text: displayWords[i],
                  style: TextStyle(
                    color: i == activeWordIndex
                        ? highlightColor
                        : baseStyle.color,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAestheticWords({
    required List<String> displayWords,
    required int activeWordIndex,
    required TextStyle baseStyle,
    required Color highlightColor,
    required Color shadowColor,
    required Offset shadowOffset,
  }) {
    return RichText(
      maxLines: 1,
      softWrap: false,
      text: TextSpan(
        style: baseStyle.copyWith(
          shadows: [
            Shadow(color: shadowColor, offset: shadowOffset, blurRadius: 8),
          ],
        ),
        children: [
          for (var i = 0; i < displayWords.length; i++) ...[
            if (i > 0) const TextSpan(text: ' '),
            TextSpan(
              text: displayWords[i],
              style: TextStyle(
                color: i == activeWordIndex ? highlightColor : baseStyle.color,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNeonGlowPill({
    required List<String> displayWords,
    required int activeWordIndex,
    required TextStyle baseStyle,
    required Color highlightColor,
    required Color boxFill,
    required double scale,
  }) {
    final radius = (14.0 * scale).clamp(6.0, 22.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: (20.0 * scale).clamp(8.0, 28.0),
            vertical: (8.0 * scale).clamp(4.0, 14.0),
          ),
          decoration: BoxDecoration(
            color: boxFill,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: highlightColor.withValues(alpha: 0.65),
              width: (1.5 * scale).clamp(1.0, 2.5),
            ),
            boxShadow: [
              BoxShadow(
                color: highlightColor.withValues(alpha: 0.35),
                blurRadius: (18.0 * scale).clamp(6.0, 24.0),
              ),
            ],
          ),
          child: RichText(
            maxLines: 1,
            softWrap: false,
            text: TextSpan(
              style: baseStyle,
              children: [
                for (var i = 0; i < displayWords.length; i++) ...[
                  if (i > 0) const TextSpan(text: ' '),
                  TextSpan(
                    text: displayWords[i],
                    style: i == activeWordIndex
                        ? TextStyle(
                            color: highlightColor,
                            shadows: [
                              Shadow(
                                color: highlightColor.withValues(alpha: 0.9),
                                blurRadius: (14.0 * scale).clamp(4.0, 18.0),
                              ),
                            ],
                          )
                        : null,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStickerBox({
    required List<String> displayWords,
    required int activeWordIndex,
    required TextStyle baseStyle,
    required Color highlightColor,
    required double scale,
  }) {
    final isLight = CaptionStyleSpec.isLightColor(settings.highlightArgb);
    final inkColor = isLight ? AppColors.canvas : const Color(0xFFFFFFFF);
    final mutedInk = inkColor.withValues(alpha: 0.72);
    final radius = (12.0 * scale).clamp(5.0, 18.0);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: (20.0 * scale).clamp(8.0, 28.0),
        vertical: (8.0 * scale).clamp(4.0, 14.0),
      ),
      decoration: BoxDecoration(
        color: highlightColor,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(
            color: Color(0x88000000),
            offset: Offset(0, 4),
            blurRadius: 10,
          ),
        ],
      ),
      child: RichText(
        maxLines: 1,
        softWrap: false,
        text: TextSpan(
          style: baseStyle.copyWith(color: inkColor),
          children: [
            for (var i = 0; i < displayWords.length; i++) ...[
              if (i > 0) const TextSpan(text: ' '),
              TextSpan(
                text: displayWords[i],
                style: TextStyle(
                  color: i == activeWordIndex ? inkColor : mutedInk,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildChromaticSplit({
    required List<String> displayWords,
    required int activeWordIndex,
    required TextStyle baseStyle,
    required Color highlightColor,
    required Color outlineColor,
    required double outlineWidth,
    required double scale,
  }) {
    final fullText = displayWords.join(' ');
    final dx = (3.2 * scale).clamp(1.2, 5.0);
    final dy = (1.2 * scale).clamp(0.5, 2.5);

    return Stack(
      alignment: Alignment.center,
      children: [
        // Cyan RGB split layer
        Transform.translate(
          offset: Offset(-dx, -dy),
          child: Text(
            fullText,
            maxLines: 1,
            softWrap: false,
            style: baseStyle.copyWith(color: const Color(0xB800F0FF)),
          ),
        ),
        // Magenta RGB split layer
        Transform.translate(
          offset: Offset(dx, dy),
          child: Text(
            fullText,
            maxLines: 1,
            softWrap: false,
            style: baseStyle.copyWith(color: const Color(0xB8FF2A85)),
          ),
        ),
        // Core crisp text + dark outline + active highlight
        _buildOutlinedWords(
          displayWords: displayWords,
          activeWordIndex: activeWordIndex,
          baseStyle: baseStyle,
          highlightColor: highlightColor,
          outlineColor: outlineColor,
          outlineWidth: outlineWidth,
          shadowColor: const Color(0x88000000),
          shadowOffset: const Offset(0, 1.5),
        ),
      ],
    );
  }

  Widget _buildEditorialUnderline({
    required List<String> displayWords,
    required int activeWordIndex,
    required TextStyle baseStyle,
    required Color highlightColor,
    required double scale,
  }) {
    final barHeight = (4.0 * scale).clamp(2.0, 6.0);
    final wordGap = (10.0 * scale).clamp(4.0, 16.0);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < displayWords.length; i++) ...[
          if (i > 0) SizedBox(width: wordGap),
          IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  displayWords[i],
                  maxLines: 1,
                  softWrap: false,
                  style: baseStyle.copyWith(
                    color: i == activeWordIndex
                        ? highlightColor
                        : baseStyle.color,
                    shadows: const [
                      Shadow(
                        color: Color(0xB8000000),
                        offset: Offset(0, 2),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  curve: Curves.easeOut,
                  height: barHeight,
                  decoration: BoxDecoration(
                    color: i == activeWordIndex
                        ? highlightColor
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(barHeight),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
