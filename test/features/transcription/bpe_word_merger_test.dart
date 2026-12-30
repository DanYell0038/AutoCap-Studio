import 'package:autocap_studio/features/transcription/domain/bpe_word_merger.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BpeWordMerger', () {
    test(
      'merges SentencePiece subwords into whole words with accurate offsets',
      () {
        final words = BpeWordMerger.mergeTokens(
          tokens: const <String>['▁Auto', 'Cap', '▁Stu', 'dio', '▁rocks'],
          timestampsSeconds: const <double>[0.10, 0.25, 0.50, 0.65, 1.00],
          segmentStartOffset: const Duration(seconds: 5),
          segmentDuration: const Duration(seconds: 2),
        );

        expect(words.map((w) => w.text).toList(), <String>[
          'AutoCap',
          'Studio',
          'rocks',
        ]);
        expect(words[0].start, const Duration(milliseconds: 5100));
        expect(words[0].end, const Duration(milliseconds: 5500));
        expect(words[1].start, const Duration(milliseconds: 5500));
        expect(words[1].end, const Duration(milliseconds: 6000));
        expect(words[2].start, const Duration(milliseconds: 6000));
        expect(words[2].end, greaterThan(words[2].start));
        expect(words[2].end, lessThanOrEqualTo(const Duration(seconds: 7)));
      },
    );

    test('preserves English contractions and apostrophes cleanly', () {
      final words = BpeWordMerger.mergeTokens(
        tokens: const <String>[
          '▁it',
          "'",
          'll',
          '▁work',
          '▁don',
          "▁'t",
          '▁worry',
          '▁we',
          "▁'re",
          '▁ready',
          '!',
        ],
        timestampsSeconds: const <double>[
          0.0,
          0.1,
          0.15,
          0.3,
          0.6,
          0.7,
          0.9,
          1.2,
          1.3,
          1.5,
          1.7,
        ],
        segmentDuration: const Duration(seconds: 2),
      );

      expect(words.map((w) => w.text).toList(), <String>[
        "it'll",
        'work',
        "don't",
        'worry',
        "we're",
        'ready!',
      ]);
    });

    test('strips special blank/BOS/EOS tokens and handles punctuation', () {
      final words = BpeWordMerger.mergeTokens(
        tokens: const <String>[
          '<s>',
          '<blk>',
          '▁hello',
          '▁,',
          '▁world',
          '</s>',
        ],
        timestampsSeconds: const <double>[0.0, 0.05, 0.2, 0.4, 0.6, 0.9],
        segmentDuration: const Duration(seconds: 1),
      );

      expect(words.map((w) => w.text).toList(), <String>['hello,', 'world']);
    });

    test(
      'clamps runaway trailing word duration into silence to natural ceiling',
      () {
        // Short word "hi" at 0.1s inside a 4.0s VAD segment must NOT stretch 3.9s!
        final words = BpeWordMerger.mergeTokens(
          tokens: const <String>['▁hi'],
          timestampsSeconds: const <double>[0.10],
          segmentDuration: const Duration(seconds: 4),
        );
        expect(words.length, 1);
        final dur = words.first.end - words.first.start;
        expect(dur, lessThanOrEqualTo(const Duration(milliseconds: 350)));
        expect(dur, greaterThanOrEqualTo(const Duration(milliseconds: 80)));
      },
    );
  });
}
