import 'package:autocap_studio/features/captions/domain/caption_models.dart';
import 'package:autocap_studio/features/captions/domain/caption_sanitizer.dart';
import 'package:autocap_studio/features/project/application/editor_document_controller.dart';
import 'package:autocap_studio/features/project/application/project_controller.dart';
import 'package:autocap_studio/features/project/domain/video_clip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

CaptionWord _word(String text, int startMs, int endMs) => CaptionWord(
  text: text,
  start: Duration(milliseconds: startMs),
  end: Duration(milliseconds: endMs),
);

void main() {
  group('CaptionSanitizer', () {
    test(
      'sorts out-of-order words, strips empty tokens, and clamps overlaps',
      () {
        final raw = <CaptionWord>[
          _word('world', 400, 900),
          _word('   ', 200, 300),
          _word('', 0, 100),
          _word('hello', 100, 600), // overlaps 'world' (600 > 400)
          _word('again', 800, 1200), // overlaps 'world' (900 > 800)
        ];

        final clean = CaptionSanitizer.sanitizeWords(raw);
        expect(clean.map((w) => w.text).toList(), <String>[
          'hello',
          'world',
          'again',
        ]);
        expect(clean[0].end, lessThanOrEqualTo(clean[1].start));
        expect(clean[1].end, lessThanOrEqualTo(clean[2].start));
        expect(clean[0].end, const Duration(milliseconds: 400));
        expect(clean[1].end, const Duration(milliseconds: 800));
      },
    );

    test(
      'chunks words into 1, 2, or 3 words max per cue and splits silence',
      () {
        final words = <CaptionWord>[
          _word('one', 0, 200),
          _word('two', 200, 400),
          _word('three', 400, 600),
          _word('four', 600, 800),
          // Silence gap of 1200ms (>= 550ms) must force a new cue.
          _word('five', 2000, 2300),
          _word('six', 2300, 2600),
        ];

        final oneWord = CaptionSanitizer.chunkWords(words, wordsPerCue: 1);
        expect(oneWord.length, 6);
        expect(oneWord.every((c) => c.words.length == 1), isTrue);

        final twoWords = CaptionSanitizer.chunkWords(words);
        expect(twoWords.map((c) => c.text).toList(), <String>[
          'one two',
          'three four',
          'five six',
        ]);

        final threeWords = CaptionSanitizer.chunkWords(words, wordsPerCue: 3);
        expect(threeWords.map((c) => c.text).toList(), <String>[
          'one two three',
          'four',
          'five six',
        ]);

        // Verify strict non-overlap across all generated cues.
        for (final set in [oneWord, twoWords, threeWords]) {
          for (var i = 0; i + 1 < set.length; i++) {
            expect(set[i].end, lessThanOrEqualTo(set[i + 1].start));
          }
        }
      },
    );

    test('activeCueAt returns at most one cue and null during silence', () {
      final cues = CaptionSanitizer.chunkWords(<CaptionWord>[
        _word('fast', 1000, 1400),
        _word('edits', 1400, 1800),
        _word('zero', 3000, 3400),
        _word('bugs', 3400, 3800),
      ]);

      // Silence before first cue
      expect(
        CaptionSanitizer.activeCueAt(cues, const Duration(milliseconds: 500)),
        isNull,
      );
      // Inside first cue, word 0 then word 1
      final c1 = CaptionSanitizer.activeCueAt(
        cues,
        const Duration(milliseconds: 1100),
      );
      expect(c1?.text, 'fast edits');
      expect(
        CaptionSanitizer.activeWordIndexAt(
          c1!,
          const Duration(milliseconds: 1100),
        ),
        0,
      );
      expect(
        CaptionSanitizer.activeWordIndexAt(
          c1,
          const Duration(milliseconds: 1500),
        ),
        1,
      );

      // Exact end boundary is exclusive -> silence
      expect(
        CaptionSanitizer.activeCueAt(cues, const Duration(milliseconds: 1800)),
        isNull,
      );
      // Silence between cues
      expect(
        CaptionSanitizer.activeCueAt(cues, const Duration(milliseconds: 2400)),
        isNull,
      );
      // Inside second cue
      expect(
        CaptionSanitizer.activeCueAt(
          cues,
          const Duration(milliseconds: 3200),
        )?.text,
        'zero bugs',
      );
    });

    test(
      'sanitizeCues enforces cue[i].end <= cue[i+1].start and removes empty',
      () {
        final rawCues = <CaptionCue>[
          CaptionCue(id: 'b', words: [_word('second', 500, 1500)]),
          CaptionCue(id: 'empty', words: [_word('  ', 0, 200)]),
          CaptionCue(id: 'a', words: [_word('first', 100, 900)]),
        ];

        final clean = CaptionSanitizer.sanitizeCues(rawCues);
        expect(clean.length, 2);
        expect(clean[0].text, 'first');
        expect(clean[1].text, 'second');
        expect(clean[0].end, const Duration(milliseconds: 500));
        expect(clean[0].end, lessThanOrEqualTo(clean[1].start));
      },
    );

    test(
      'speed-sync and instant 1/2/3 re-chunking stay aligned with narrator',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final projectCtrl = container.read(projectControllerProvider.notifier);
        final editorCtrl = container.read(editorHistoryProvider.notifier);

        projectCtrl.addClips(<VideoClip>[
          const VideoClip(
            id: 'c1',
            path: 'C:/video.mp4',
            displayName: 'video.mp4',
            sourceDuration: Duration(seconds: 12),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 12),
            width: 1920,
            height: 1080,
          ),
        ]);

        // Transcribed words in 1.0x source-clip timeline space: 0s..3.6s
        editorCtrl.setSourceWords(<CaptionWord>[
          _word('Welcome', 1200, 1800),
          _word('to', 1800, 2400),
          _word('AutoCap', 2400, 3000),
          _word('Studio', 3000, 3600),
        ]);

        // At 1.0x speed, default 2 words/cue
        var cues = container.read(syncedCuesProvider);
        expect(cues.length, 2);
        expect(cues[0].start, const Duration(milliseconds: 1200));
        expect(cues[0].end, const Duration(milliseconds: 2400));

        // Change global video speed to 1.2x AFTER transcription:
        // 1200ms / 1.2 = 1000ms, 2400ms / 1.2 = 2000ms
        projectCtrl.setPlaybackSpeed(1.2);
        cues = container.read(syncedCuesProvider);
        expect(cues[0].start, const Duration(milliseconds: 1000));
        expect(cues[0].end, const Duration(milliseconds: 2000));
        expect(cues[1].start, const Duration(milliseconds: 2000));
        expect(cues[1].end, const Duration(milliseconds: 3000));

        // Instant re-chunking to 1 word per cue, then 3 words per cue
        editorCtrl.updateCaptionSettings((s) => s.copyWith(wordsPerCue: 1));
        expect(container.read(syncedCuesProvider).length, 4);

        editorCtrl.updateCaptionSettings((s) => s.copyWith(wordsPerCue: 3));
        final three = container.read(syncedCuesProvider);
        expect(three.map((c) => c.text).toList(), <String>[
          'Welcome to AutoCap',
          'Studio',
        ]);

        // Apply global timing offset +0.25s
        editorCtrl.updateCaptionSettings(
          (s) => s.copyWith(timingOffset: const Duration(milliseconds: 250)),
        );
        expect(
          container.read(syncedCuesProvider).first.start,
          const Duration(milliseconds: 1250),
        );
      },
    );
  });
}
