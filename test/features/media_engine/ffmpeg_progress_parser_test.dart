import 'package:autocap_studio/features/media_engine/data/ffmpeg_progress_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FfmpegProgressParser', () {
    test('parses standard FFmpeg progress line with speed and fraction', () {
      const line =
          'frame=  150 fps= 60 q=23.0 size=    1024kB time=00:00:05.00 bitrate=1677.7kbits/s speed=2.05x';
      final progress = FfmpegProgressParser.parseLine(
        line,
        expectedDuration: const Duration(seconds: 20),
      );

      expect(progress, isNotNull);
      expect(progress!.processedTime, const Duration(seconds: 5));
      expect(progress.fraction, closeTo(0.25, 1e-6));
      expect(progress.speed, closeTo(2.05, 1e-6));
    });

    test(
      'parses microsecond-precision timestamps and clamps fraction to 1.0',
      () {
        const line =
            'size=2048kB time=01:02:03.456789 bitrate=100kbits/s speed=1.0x';
        final progress = FfmpegProgressParser.parseLine(
          line,
          expectedDuration: const Duration(hours: 1),
        );

        expect(progress, isNotNull);
        expect(
          progress!.processedTime,
          const Duration(
            hours: 1,
            minutes: 2,
            seconds: 3,
            microseconds: 456789,
          ),
        );
        expect(progress.fraction, 1.0);
      },
    );

    test('returns null for non-progress log lines or negative time', () {
      expect(
        FfmpegProgressParser.parseLine('Input #0, mov,mp4,m4a,3gp,3g2,mj2'),
        isNull,
      );
      expect(
        FfmpegProgressParser.parseLine('time=-00:00:01.00 speed=0.0x'),
        isNull,
      );
    });

    test('returns 0.0 fraction when expectedDuration is omitted', () {
      final progress = FfmpegProgressParser.parseLine('time=00:00:10.50');
      expect(progress, isNotNull);
      expect(
        progress!.processedTime,
        const Duration(seconds: 10, milliseconds: 500),
      );
      expect(progress.fraction, 0.0);
    });
  });
}
