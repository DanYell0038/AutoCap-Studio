import 'package:autocap_studio/features/project/application/project_controller.dart';
import 'package:autocap_studio/features/project/domain/music_track.dart';
import 'package:autocap_studio/features/project/domain/video_clip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

VideoClip _clip(String id, int seconds) => VideoClip(
  id: id,
  path: 'C:/videos/$id.mp4',
  displayName: '$id.mp4',
  sourceDuration: Duration(seconds: seconds),
  trimStart: Duration.zero,
  trimEnd: Duration(seconds: seconds),
  width: 1920,
  height: 1080,
);

void main() {
  group('ProjectController', () {
    test('clamps and rounds playback speed to 0.05 steps', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ctrl = container.read(projectControllerProvider.notifier);

      ctrl.setPlaybackSpeed(0.1);
      expect(container.read(projectControllerProvider).playbackSpeed, 0.5);

      ctrl.setPlaybackSpeed(5.0);
      expect(container.read(projectControllerProvider).playbackSpeed, 2.0);

      ctrl.setPlaybackSpeed(1.224);
      expect(container.read(projectControllerProvider).playbackSpeed, 1.2);
    });

    test('computes outputDuration accurately at 1.2x speed', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ctrl = container.read(projectControllerProvider.notifier);

      ctrl.addClips([_clip('a', 12)]);
      ctrl.setPlaybackSpeed(1.2);

      expect(
        container.read(projectControllerProvider).sourceDuration,
        const Duration(seconds: 12),
      );
      expect(
        container.read(projectControllerProvider).outputDuration,
        const Duration(seconds: 10),
      );
    });

    test('moves clips and clamps trim duration', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ctrl = container.read(projectControllerProvider.notifier);

      ctrl.addClips([_clip('a', 5), _clip('b', 8), _clip('c', 3)]);
      ctrl.moveClip(0, 2);
      expect(container.read(projectControllerProvider).clips.map((c) => c.id), [
        'b',
        'c',
        'a',
      ]);

      ctrl.trimClip(
        'a',
        const Duration(seconds: 4, milliseconds: 950),
        const Duration(seconds: 5),
      );
      final trimmed = container
          .read(projectControllerProvider)
          .clips
          .firstWhere((c) => c.id == 'a');
      expect(trimmed.trimmedDuration, minClipDuration);
    });

    test('clamps music start offset within track duration', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ctrl = container.read(projectControllerProvider.notifier);

      ctrl.setMusic(
        const MusicTrack(
          path: 'C:/audio/song.mp3',
          displayName: 'song.mp3',
          duration: Duration(seconds: 30),
        ),
      );
      ctrl.setMusicStartOffset(const Duration(seconds: 45));
      expect(
        container.read(projectControllerProvider).music!.startOffset,
        const Duration(seconds: 30),
      );

      ctrl.setMusicStartOffset(const Duration(seconds: -5));
      expect(
        container.read(projectControllerProvider).music!.startOffset,
        Duration.zero,
      );
    });
  });
}
