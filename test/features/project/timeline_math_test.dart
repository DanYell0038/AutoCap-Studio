import 'package:autocap_studio/features/project/domain/music_track.dart';
import 'package:autocap_studio/features/project/domain/timeline_math.dart';
import 'package:autocap_studio/features/project/domain/video_clip.dart';
import 'package:flutter_test/flutter_test.dart';

VideoClip _trimmedClip(
  String id, {
  required int sourceSec,
  int startSec = 0,
  required int endSec,
}) {
  return VideoClip(
    id: id,
    path: 'C:/clips/$id.mp4',
    displayName: '$id.mp4',
    sourceDuration: Duration(seconds: sourceSec),
    trimStart: Duration(seconds: startSec),
    trimEnd: Duration(seconds: endSec),
    width: 1920,
    height: 1080,
  );
}

void main() {
  group('TimelineMath', () {
    final clips = <VideoClip>[
      // Trimmed duration: 6s (2s..8s)
      _trimmedClip('c1', sourceSec: 10, startSec: 2, endSec: 8),
      // Trimmed duration: 6s (1s..7s)
      _trimmedClip('c2', sourceSec: 10, startSec: 1, endSec: 7),
      // Trimmed duration: 6s (0s..6s)
      _trimmedClip('c3', sourceSec: 6, endSec: 6),
    ];

    test('computes total output duration under 1.2x speed', () {
      // 18s source / 1.2x = 15s output
      final total = TimelineMath.totalOutputDuration(clips, 1.2);
      expect(total, const Duration(seconds: 15));
    });

    test('resolves output time across Clip 1 -> Clip 2 -> Clip 3 with trims and speed', () {
      // At 1.2x, each 6s trimmed clip takes 5s on the output timeline:
      // c1: [0s, 5s), c2: [5s, 10s), c3: [10s, 15s]
      final loc1 = TimelineMath.resolveOutputTime(
        clips: clips,
        playbackSpeed: 1.2,
        outputTime: const Duration(seconds: 2, milliseconds: 500),
      )!;
      expect(loc1.clipIndex, 0);
      // 2.5s * 1.2 = 3.0s into clip + trimStart 2s = 5.0s
      expect(loc1.sourcePosition, const Duration(seconds: 5));

      final loc2 = TimelineMath.resolveOutputTime(
        clips: clips,
        playbackSpeed: 1.2,
        outputTime: const Duration(seconds: 5),
      )!;
      expect(loc2.clipIndex, 1);
      expect(loc2.sourcePosition, const Duration(seconds: 1));

      final loc3 = TimelineMath.resolveOutputTime(
        clips: clips,
        playbackSpeed: 1.2,
        outputTime: const Duration(seconds: 12, milliseconds: 500),
      )!;
      expect(loc3.clipIndex, 2);
      expect(loc3.sourcePosition, const Duration(seconds: 3));

      // Clamping past end lands on last clip trimEnd.
      final pastEnd = TimelineMath.resolveOutputTime(
        clips: clips,
        playbackSpeed: 1.2,
        outputTime: const Duration(seconds: 99),
      )!;
      expect(pastEnd.clipIndex, 2);
      expect(pastEnd.sourcePosition, const Duration(seconds: 6));
    });

    test('round-trips sourceToOutputTime accurately', () {
      final outTime = TimelineMath.sourceToOutputTime(
        clips: clips,
        clipIndex: 1,
        sourcePosition: const Duration(seconds: 4),
        playbackSpeed: 1.2,
      );
      // Prior 6s + (4 - 1 = 3s) = 9s source / 1.2 = 7.5s output
      expect(outTime, const Duration(seconds: 7, milliseconds: 500));
    });

    test('keeps music strictly at 1.0x with full-song startOffset', () {
      const song = MusicTrack(
        path: 'C:/audio/full_song.mp3',
        displayName: 'full_song.mp3',
        duration: Duration(minutes: 3, seconds: 30),
        startOffset: Duration(minutes: 1, seconds: 15),
      );

      // Even if video runs at 1.5x, music position at timeline T=10s is
      // strictly startOffset + 10s = 1:25.
      final pos = TimelineMath.musicPositionForOutputTime(
        music: song,
        outputTime: const Duration(seconds: 10),
      );
      expect(pos, const Duration(minutes: 1, seconds: 25));

      // Past end of song returns null so player pauses cleanly.
      final pastSong = TimelineMath.musicPositionForOutputTime(
        music: song,
        outputTime: const Duration(minutes: 3),
      );
      expect(pastSong, isNull);
    });
  });
}
