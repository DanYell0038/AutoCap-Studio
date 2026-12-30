import 'dart:ui';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../../export/domain/export_preset.dart';
import 'music_track.dart';
import 'video_clip.dart';

/// Top-level immutable project timeline state.
@immutable
class Project {
  const Project({
    this.name = 'Untitled Project',
    this.clips = const [],
    this.music,
    this.playbackSpeed = 1.0,
    this.videoVolume = 1.0,
    this.videoMuted = false,
    this.exportPreset = ExportPreset.nativeMax,
  });

  final String name;
  final List<VideoClip> clips;
  final MusicTrack? music;
  final double playbackSpeed;
  final double videoVolume;
  final bool videoMuted;
  final ExportPreset exportPreset;

  /// Combined trimmed duration of all clips at 1.0x speed.
  Duration get sourceDuration {
    var totalUs = 0;
    for (final clip in clips) {
      totalUs += clip.trimmedDuration.inMicroseconds;
    }
    return Duration(microseconds: totalUs);
  }

  /// Total output duration after applying global [playbackSpeed].
  Duration get outputDuration {
    final safeSpeed = playbackSpeed <= 0 ? 1.0 : playbackSpeed;
    return Duration(
      microseconds: (sourceDuration.inMicroseconds / safeSpeed).round(),
    );
  }

  /// Dimensions of the first clip, or null if no clips are imported yet.
  Size? get primaryVideoSize {
    if (clips.isEmpty) {
      return null;
    }
    final first = clips.first;
    if (first.width <= 0 || first.height <= 0) {
      return null;
    }
    return Size(first.width.toDouble(), first.height.toDouble());
  }

  Project copyWith({
    String? name,
    List<VideoClip>? clips,
    MusicTrack? music,
    bool clearMusic = false,
    double? playbackSpeed,
    double? videoVolume,
    bool? videoMuted,
    ExportPreset? exportPreset,
  }) {
    return Project(
      name: name ?? this.name,
      clips: clips ?? this.clips,
      music: clearMusic ? null : (music ?? this.music),
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      videoVolume: videoVolume ?? this.videoVolume,
      videoMuted: videoMuted ?? this.videoMuted,
      exportPreset: exportPreset ?? this.exportPreset,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Project &&
        other.name == name &&
        const ListEquality<VideoClip>().equals(other.clips, clips) &&
        other.music == music &&
        other.playbackSpeed == playbackSpeed &&
        other.videoVolume == videoVolume &&
        other.videoMuted == videoMuted &&
        other.exportPreset == exportPreset;
  }

  @override
  int get hashCode => Object.hash(
    name,
    const ListEquality<VideoClip>().hash(clips),
    music,
    playbackSpeed,
    videoVolume,
    videoMuted,
    exportPreset,
  );
}
