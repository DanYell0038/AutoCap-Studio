import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../export/domain/export_preset.dart';
import '../domain/music_track.dart';
import '../domain/project.dart';
import '../domain/video_clip.dart';

/// Minimum allowed trimmed clip length.
const Duration minClipDuration = Duration(milliseconds: 100);

/// Manages project timeline state (clips, speed, volume, music, preset).
class ProjectController extends Notifier<Project> {
  @override
  Project build() {
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;
    return Project(
      exportPreset: ExportPreset.platformDefault(isWindows: isWindows),
    );
  }

  void setProjectName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    state = state.copyWith(name: trimmed);
  }

  void addClips(List<VideoClip> newClips) {
    if (newClips.isEmpty) return;
    state = state.copyWith(
      clips: List<VideoClip>.unmodifiable(<VideoClip>[
        ...state.clips,
        ...newClips,
      ]),
    );
  }

  void removeClip(String id) {
    final updated = state.clips.where((c) => c.id != id).toList();
    if (updated.length == state.clips.length) return;
    state = state.copyWith(clips: List<VideoClip>.unmodifiable(updated));
  }

  /// Moves the clip at [fromIndex] to final target index [toIndex].
  void moveClip(int fromIndex, int toIndex) {
    final length = state.clips.length;
    if (fromIndex < 0 ||
        fromIndex >= length ||
        toIndex < 0 ||
        toIndex >= length ||
        fromIndex == toIndex) {
      return;
    }
    final updated = List<VideoClip>.of(state.clips);
    final moved = updated.removeAt(fromIndex);
    updated.insert(toIndex, moved);
    state = state.copyWith(clips: List<VideoClip>.unmodifiable(updated));
  }

  void trimClip(String id, Duration start, Duration end) {
    final index = state.clips.indexWhere((c) => c.id == id);
    if (index == -1) return;

    final clip = state.clips[index];
    final maxUs = clip.sourceDuration.inMicroseconds;
    final minUs = minClipDuration.inMicroseconds.clamp(0, maxUs);

    final clampedStartUs = start.inMicroseconds.clamp(0, maxUs - minUs);
    final clampedEndUs = end.inMicroseconds.clamp(
      clampedStartUs + minUs,
      maxUs,
    );

    final updated = List<VideoClip>.of(state.clips);
    updated[index] = clip.copyWith(
      trimStart: Duration(microseconds: clampedStartUs),
      trimEnd: Duration(microseconds: clampedEndUs),
    );
    state = state.copyWith(clips: List<VideoClip>.unmodifiable(updated));
  }

  /// Sets global video playback speed clamped to `0.5..2.0`, rounded to `0.05`.
  void setPlaybackSpeed(double speed) {
    final clamped = speed.clamp(0.5, 2.0);
    final rounded = (clamped * 20).round() / 20.0;
    state = state.copyWith(playbackSpeed: rounded);
  }

  void setVideoVolume(double volume) {
    state = state.copyWith(videoVolume: volume.clamp(0.0, 1.0));
  }

  void toggleVideoMute() {
    state = state.copyWith(videoMuted: !state.videoMuted);
  }

  void setMusic(MusicTrack track) {
    state = state.copyWith(
      music: track.copyWith(
        volume: track.volume.clamp(0.0, 1.0),
        startOffset: _clampMusicOffset(track.startOffset, track.duration),
      ),
    );
  }

  void clearMusic() {
    state = state.copyWith(clearMusic: true);
  }

  void setMusicVolume(double volume) {
    final music = state.music;
    if (music == null) return;
    state = state.copyWith(
      music: music.copyWith(volume: volume.clamp(0.0, 1.0)),
    );
  }

  void setMusicStartOffset(Duration offset) {
    final music = state.music;
    if (music == null) return;
    state = state.copyWith(
      music: music.copyWith(
        startOffset: _clampMusicOffset(offset, music.duration),
      ),
    );
  }

  void setExportPreset(ExportPreset preset) {
    state = state.copyWith(exportPreset: preset);
  }

  Duration _clampMusicOffset(Duration offset, Duration trackDuration) {
    final clampedUs = offset.inMicroseconds.clamp(
      0,
      trackDuration.inMicroseconds,
    );
    return Duration(microseconds: clampedUs);
  }
}

final projectControllerProvider = NotifierProvider<ProjectController, Project>(
  ProjectController.new,
);
