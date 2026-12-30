import 'package:autocap_studio/features/captions/domain/caption_models.dart';
import 'package:autocap_studio/features/captions/domain/srt_generator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SrtGenerator', () {
    test('generates valid 1-indexed non-overlapping SRT blocks', () {
      final cues = <CaptionCue>[
        const CaptionCue(
          id: 'c1',
          words: [
            CaptionWord(
              text: 'hello',
              start: Duration(milliseconds: 500),
              end: Duration(milliseconds: 1400),
            ),
            CaptionWord(
              text: 'studio',
              start: Duration(milliseconds: 1400),
              end: Duration(milliseconds: 2200),
            ),
          ],
        ),
        const CaptionCue(
          id: 'c2',
          words: [
            CaptionWord(
              text: 'clean',
              start: Duration(milliseconds: 2000), // overlaps c1
              end: Duration(milliseconds: 3050),
            ),
          ],
        ),
      ];

      final srtCaps = SrtGenerator.generate(
        cues: cues,
        settings: const CaptionSettings(),
      );

      expect(
        srtCaps,
        contains('1\n00:00:00,500 --> 00:00:02,000\nHELLO STUDIO'),
      );
      expect(srtCaps, contains('2\n00:00:02,000 --> 00:00:03,050\nCLEAN'));

      final srtNormal = SrtGenerator.generate(
        cues: cues,
        settings: const CaptionSettings(allCaps: false),
      );
      expect(srtNormal, contains('hello studio'));
      expect(srtNormal, contains('clean'));
    });

    test('returns empty string for empty cues', () {
      expect(
        SrtGenerator.generate(
          cues: const [],
          settings: const CaptionSettings(),
        ),
        isEmpty,
      );
    });
  });
}
