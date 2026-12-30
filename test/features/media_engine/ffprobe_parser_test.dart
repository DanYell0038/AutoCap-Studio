import 'package:autocap_studio/features/media_engine/data/ffprobe_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FfprobeParser', () {
    test('parses landscape video with audio stream and fractional fps', () {
      const json = '''
      {
        "streams": [
          {
            "codec_type": "video",
            "width": 1920,
            "height": 1080,
            "avg_frame_rate": "30000/1001"
          },
          {
            "codec_type": "audio",
            "codec_name": "aac"
          }
        ],
        "format": {
          "duration": "12.500000"
        }
      }
      ''';

      final info = FfprobeParser.parseJson(json);
      expect(info.duration, const Duration(seconds: 12, milliseconds: 500));
      expect(info.width, 1920);
      expect(info.height, 1080);
      expect(info.fps, closeTo(29.97, 0.01));
      expect(info.rotation, 0);
      expect(info.hasAudio, isTrue);
    });

    test('swaps width/height for rotated portrait phone video (side_data)', () {
      const json = '''
      {
        "streams": [
          {
            "codec_type": "video",
            "width": 1920,
            "height": 1080,
            "r_frame_rate": "60/1",
            "side_data_list": [
              { "side_data_type": "Display Matrix", "rotation": -90 }
            ]
          }
        ],
        "format": { "duration": "8.0" }
      }
      ''';

      final info = FfprobeParser.parseJson(json);
      expect(info.width, 1080);
      expect(info.height, 1920);
      expect(info.rotation, 270);
      expect(info.fps, 60.0);
      expect(info.hasAudio, isFalse);
    });

    test('retains full song duration for MP3 with attached album art', () {
      const json = '''
      {
        "streams": [
          {
            "codec_type": "audio",
            "codec_name": "mp3",
            "duration": "214.320000"
          },
          {
            "codec_type": "video",
            "codec_name": "mjpeg",
            "width": 600,
            "height": 600,
            "disposition": { "attached_pic": 1 }
          }
        ],
        "format": {
          "duration": "214.320000"
        }
      }
      ''';

      final info = FfprobeParser.parseJson(json);
      expect(
        info.duration,
        const Duration(minutes: 3, seconds: 34, milliseconds: 320),
      );
      expect(info.width, 0);
      expect(info.height, 0);
      expect(info.hasAudio, isTrue);
    });

    test('throws FormatException for non-object JSON', () {
      expect(() => FfprobeParser.parseJson('[]'), throwsFormatException);
    });
  });
}
