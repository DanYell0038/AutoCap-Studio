import 'package:autocap_studio/core/utils/timecode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('timecode utils', () {
    test('formatTimecode formats MM:SS.cc and H:MM:SS.cc', () {
      expect(formatTimecode(Duration.zero), '00:00.00');
      expect(
        formatTimecode(
          const Duration(minutes: 1, seconds: 23, milliseconds: 456),
        ),
        '01:23.45',
      );
      expect(
        formatTimecode(
          const Duration(hours: 2, minutes: 5, seconds: 9, milliseconds: 70),
        ),
        '2:05:09.07',
      );
      expect(
        formatTimecode(const Duration(seconds: 12), forceHours: true),
        '0:00:12.00',
      );
      expect(formatTimecode(const Duration(seconds: -5)), '00:00.00');
    });

    test('formatSpeed and formatSignedSeconds', () {
      expect(formatSpeed(1.2), '1.20x');
      expect(formatSignedSeconds(const Duration(milliseconds: 250)), '+0.25s');
      expect(
        formatSignedSeconds(const Duration(milliseconds: -1000)),
        '-1.00s',
      );
      expect(formatSignedSeconds(Duration.zero), '+0.00s');
    });
  });
}
