import 'package:autocap_studio/features/captions/domain/ass_subtitle_generator.dart';
import 'package:autocap_studio/features/captions/domain/caption_models.dart';
import 'package:autocap_studio/features/captions/domain/caption_style_spec.dart';
import 'package:flutter_test/flutter_test.dart';

CaptionCue _cue(String id, List<(String, int, int)> words) {
  return CaptionCue(
    id: id,
    words: words
        .map(
          (w) => CaptionWord(
            text: w.$1,
            start: Duration(milliseconds: w.$2),
            end: Duration(milliseconds: w.$3),
          ),
        )
        .toList(),
  );
}

int _parseAssCentis(String ts) {
  final parts = ts.split(':');
  final h = int.parse(parts[0]);
  final m = int.parse(parts[1]);
  final secParts = parts[2].split('.');
  final s = int.parse(secParts[0]);
  final cs = int.parse(secParts[1]);
  return (((h * 60 + m) * 60 + s) * 100) + cs;
}

void main() {
  group('AssColor', () {
    test('converts ARGB to ASS &HAABBGGRR (BGR order, inverted alpha)', () {
      // Opaque yellow (#FFD43B) -> AA=00, BB=3B, GG=D4, RR=FF
      expect(AssColor.fromArgb(0xFFFFD43B), '&H003BD4FF');
      // Pure red (#FF0000) -> &H000000FF
      expect(AssColor.fromArgb(0xFFFF0000), '&H000000FF');
      // Pure blue (#0000FF) -> &H00FF0000
      expect(AssColor.fromArgb(0xFF0000FF), '&H00FF0000');
      // Fully transparent -> AA=FF
      expect(AssColor.fromArgb(0x00112233), '&HFF332211');
      // Semi-transparent (alpha 0x80 -> transparency 0x7F)
      expect(AssColor.fromArgb(0x80000000), '&H7F000000');
      // Inline BGR
      expect(AssColor.inlineBgr(0xFFFFD43B), '&H3BD4FF&');
    });
  });

  group('AssSubtitleGenerator', () {
    const allowedFonts = <String>{'Inter', 'Poppins', 'Anton'};

    test(
      'uses ONLY bundled fonts across all 6 styles and generates valid headers',
      () {
        final cues = <CaptionCue>[
          _cue('c1', [('Hello', 100, 500), ('world', 500, 900)]),
          _cue('c2', [('AutoCap', 1200, 1800)]),
        ];

        for (final styleId in CaptionStyleId.values) {
          final spec = CaptionStyleSpec.forStyle(styleId);
          expect(allowedFonts.contains(spec.fontFamily), isTrue);

          final ass = AssSubtitleGenerator.generate(
            cues: cues,
            settings: CaptionSettings(styleId: styleId),
            videoWidth: 1080,
            videoHeight: 1920,
          );

          expect(ass, contains('[Script Info]'));
          expect(ass, contains('PlayResX: 1080'));
          expect(ass, contains('PlayResY: 1920'));
          expect(ass, contains('WrapStyle: 2'));
          expect(ass, contains('[V4+ Styles]'));
          expect(ass, contains('Style: Default,${spec.fontFamily},'));
          expect(ass, contains('[Events]'));
          expect(ass, contains('Dialogue: '));
        }
      },
    );

    test('emits style-specific ASS layers and tags accurately', () {
      final cues = <CaptionCue>[
        _cue('c1', [('GO', 0, 400), ('FAST', 400, 900)]),
      ];

      final chroma = AssSubtitleGenerator.generate(
        cues: cues,
        settings: const CaptionSettings(styleId: CaptionStyleId.chromatic),
      );
      expect(chroma, contains('Style: ChromaticCyan,Anton,'));
      expect(chroma, contains('Style: ChromaticMagenta,Anton,'));

      final neon = AssSubtitleGenerator.generate(
        cues: cues,
        settings: const CaptionSettings(styleId: CaptionStyleId.neonGlow),
      );
      expect(neon, contains('Style: Glow,Poppins,'));
      expect(neon, contains(r'\blur6'));

      final editorial = AssSubtitleGenerator.generate(
        cues: cues,
        settings: const CaptionSettings(styleId: CaptionStyleId.editorial),
      );
      expect(editorial, contains(r'\u1'));
    });

    test('guarantees zero timestamp overlap on primary dialogue layer', () {
      // Deliberately overlapping raw cues
      final overlapping = <CaptionCue>[
        _cue('a', [('One', 0, 600), ('Two', 500, 1200)]),
        _cue('b', [('Three', 1000, 1800), ('Four', 1700, 2200)]),
      ];

      final ass = AssSubtitleGenerator.generate(
        cues: overlapping,
        settings: const CaptionSettings(),
      );

      final dialogues = ass
          .split('\n')
          .where((l) => l.startsWith('Dialogue: 0,'))
          .toList();
      expect(dialogues.length, greaterThanOrEqualTo(4));

      var prevEnd = -1;
      for (final line in dialogues) {
        final fields = line.split(',');
        final startCs = _parseAssCentis(fields[1]);
        final endCs = _parseAssCentis(fields[2]);
        expect(endCs, greaterThan(startCs));
        if (prevEnd >= 0) {
          expect(startCs, greaterThanOrEqualTo(prevEnd));
        }
        prevEnd = endCs;
      }
    });

    test(
      'applies single-line shrink-to-fit scaling for long cues on 9:16 frames',
      () {
        final wideCue = <CaptionCue>[
          _cue('long', [
            ('EXTRAORDINARILY', 0, 500),
            ('UNBELIEVABLE', 500, 1000),
          ]),
        ];

        final ass = AssSubtitleGenerator.generate(
          cues: wideCue,
          settings: const CaptionSettings(
            styleId: CaptionStyleId.aesthetic,
            fontSize: 96,
          ),
          videoWidth: 1080,
          videoHeight: 1920,
        );

        expect(ass, contains(r'\fscx'));
        expect(ass, contains(r'\fscy'));
      },
    );

    test('formats H:MM:SS.cc timestamps cleanly', () {
      expect(
        AssSubtitleGenerator.formatAssTimestamp(
          const Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 456),
        ),
        '1:02:03.45',
      );
      expect(
        AssSubtitleGenerator.formatAssTimestamp(const Duration(seconds: -2)),
        '0:00:00.00',
      );
    });
  });
}
