import 'package:autocap_studio/features/project/domain/video_clip.dart';
import 'package:autocap_studio/features/transcription/data/audio_extractor_service.dart';
import 'package:autocap_studio/features/transcription/data/gemini_byok_transcriber.dart';
import 'package:autocap_studio/features/transcription/domain/asr_model_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AudioExtractorService', () {
    test('builds 16kHz mono PCM WAV args from trimmed video clips only', () {
      final clips = <VideoClip>[
        const VideoClip(
          id: 'c1',
          path: 'C:/videos/intro.mp4',
          displayName: 'intro.mp4',
          sourceDuration: Duration(seconds: 10),
          trimStart: Duration(seconds: 2),
          trimEnd: Duration(seconds: 7),
          width: 1920,
          height: 1080,
        ),
        const VideoClip(
          id: 'c2',
          path: 'C:/videos/broll_silent.mp4',
          displayName: 'broll_silent.mp4',
          sourceDuration: Duration(seconds: 4),
          trimStart: Duration.zero,
          trimEnd: Duration(seconds: 3),
          width: 1920,
          height: 1080,
        ),
        const VideoClip(
          id: 'c3',
          path: 'C:/videos/outro.mp4',
          displayName: 'outro.mp4',
          sourceDuration: Duration(seconds: 8),
          trimStart: Duration(seconds: 1),
          trimEnd: Duration(seconds: 5),
          width: 1920,
          height: 1080,
        ),
      ];

      final args = AudioExtractorService.buildExtractWavArgs(
        clips: clips,
        outputWavPath: 'C:/temp/speech.wav',
        clipHasAudio: const <bool>[true, false, true],
      );

      final joined = args.join(' ');
      // Sample-accurate post-decode atrim (never pre-input keyframe-snapped -ss)
      expect(args.contains('-ss'), isFalse);
      expect(
        joined,
        contains('atrim=start=2.000000:end=7.000000,asetpts=PTS-STARTPTS'),
      );
      expect(
        joined,
        contains('atrim=start=1.000000:end=5.000000,asetpts=PTS-STARTPTS'),
      );
      expect(joined, contains('-ac 1'));
      expect(joined, contains('-ar 16000'));
      expect(joined, contains('-c:a pcm_s16le'));
      expect(
        joined,
        contains('anullsrc=r=16000:cl=mono,atrim=duration=3.000000'),
      );
      expect(joined, contains('concat=n=3:v=0:a=1[aout]'));
      // Must NEVER include speed scaling (atempo) or music inputs.
      expect(joined, isNot(contains('atempo')));
      expect(args.last, 'C:/temp/speech.wav');
    });
  });

  group('GeminiByokTranscriber', () {
    test(
      'parses structured JSON word timestamps including fenced responses',
      () {
        const fenced = '''
      ```json
      {
        "words": [
          {"text": "Hello", "startSeconds": 0.5, "endSeconds": 0.9},
          {"text": "world", "startSeconds": 0.95, "endSeconds": 1.4}
        ]
      }
      ```
      ''';

        final words = GeminiByokTranscriber.parseGeminiWordJson(fenced);
        expect(words.length, 2);
        expect(words[0].text, 'Hello');
        expect(words[0].start, const Duration(milliseconds: 500));
        expect(words[0].end, const Duration(milliseconds: 900));
        expect(words[1].text, 'world');
        expect(words[1].start, const Duration(milliseconds: 950));
        expect(words[1].end, const Duration(milliseconds: 1400));
      },
    );

    test('throws FormatException when words array is missing', () {
      expect(
        () => GeminiByokTranscriber.parseGeminiWordJson('{"text": "oops"}'),
        throwsFormatException,
      );
    });
  });

  group('AsrModelManifest', () {
    test(
      'declares verified k2-fsa release URLs and valid 64-char SHA-256 digests',
      () {
        final hex64 = RegExp(r'^[0-9a-f]{64}$');
        for (final artifact in AsrModelManifest.allArtifacts) {
          expect(
            artifact.url,
            startsWith(
              'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/',
            ),
          );
          expect(artifact.expectedBytes, greaterThan(100000));
          expect(hex64.hasMatch(artifact.sha256Hex), isTrue);
        }
      },
    );
  });
}
