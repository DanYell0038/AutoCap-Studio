import 'package:flutter/foundation.dart';

import 'music_track.dart';
import 'video_clip.dart';

/// Resolved active clip and source position for a given output timeline time.
@immutable
class TimelineClipLocation {
  const TimelineClipLocation({
    required this.clipIndex,
    required this.clip,
    required this.sourcePosition,
    required this.clipOutputStart,
    required this.clipOutputEnd,
  });

  final int clipIndex;
  final VideoClip clip;

  /// Position inside [clip]'s source media (between `trimStart` and `trimEnd`).
  final Duration sourcePosition;

  /// Output timeline start of this clip (after global speed).
  final Duration clipOutputStart;

  /// Output timeline end of this clip (after global speed).
  final Duration clipOutputEnd;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TimelineClipLocation &&
        other.clipIndex == clipIndex &&
        other.clip == clip &&
        other.sourcePosition == sourcePosition &&
        other.clipOutputStart == clipOutputStart &&
        other.clipOutputEnd == clipOutputEnd;
  }

  @override
  int get hashCode => Object.hash(
    clipIndex,
    clip,
    sourcePosition,
    clipOutputStart,
    clipOutputEnd,
  );
}

/// Pure-Dart timeline math mapping between output timeline time, per-clip
/// trimmed source time (under global video speed), and independent 1.0x music
/// time.
abstract final class TimelineMath {
  /// Returns the output duration of [clip] at [playbackSpeed].
  static Duration clipOutputDuration(VideoClip clip, double playbackSpeed) {
    final speed = playbackSpeed <= 0 ? 1.0 : playbackSpeed;
    return Duration(
      microseconds: (clip.trimmedDuration.inMicroseconds / speed).round(),
    );
  }

  /// Returns total output duration of [clips] at [playbackSpeed].
  static Duration totalOutputDuration(
    List<VideoClip> clips,
    double playbackSpeed,
  ) {
    final speed = playbackSpeed <= 0 ? 1.0 : playbackSpeed;
    var sourceUs = 0;
    for (final clip in clips) {
      sourceUs += clip.trimmedDuration.inMicroseconds;
    }
    return Duration(microseconds: (sourceUs / speed).round());
  }

  /// Resolves which clip and source timestamp correspond to [outputTime].
  ///
  /// Returns `null` if [clips] is empty. Clamps [outputTime] to
  /// `[0, totalOutputDuration]`.
  static TimelineClipLocation? resolveOutputTime({
    required List<VideoClip> clips,
    required double playbackSpeed,
    required Duration outputTime,
  }) {
    if (clips.isEmpty) return null;

    final speed = playbackSpeed <= 0 ? 1.0 : playbackSpeed;
    final totalOut = totalOutputDuration(clips, speed);
    final clampedOutUs = outputTime.inMicroseconds.clamp(
      0,
      totalOut.inMicroseconds,
    );

    var cursorSourceUs = 0;
    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      final clipSourceUs = clip.trimmedDuration.inMicroseconds;
      final clipOutStartUs = (cursorSourceUs / speed).round();
      final nextSourceUs = cursorSourceUs + clipSourceUs;
      final clipOutEndUs = (nextSourceUs / speed).round();

      final isLast = i == clips.length - 1;
      if (clampedOutUs < clipOutEndUs || isLast) {
        final offsetInClipOutUs = (clampedOutUs - clipOutStartUs).clamp(
          0,
          clipOutEndUs - clipOutStartUs,
        );
        final offsetInSourceUs = (offsetInClipOutUs * speed).round().clamp(
          0,
          clipSourceUs,
        );
        final sourcePosUs = clip.trimStart.inMicroseconds + offsetInSourceUs;

        return TimelineClipLocation(
          clipIndex: i,
          clip: clip,
          sourcePosition: Duration(microseconds: sourcePosUs),
          clipOutputStart: Duration(microseconds: clipOutStartUs),
          clipOutputEnd: Duration(microseconds: clipOutEndUs),
        );
      }

      cursorSourceUs = nextSourceUs;
    }

    return null;
  }

  /// Converts a [sourcePosition] inside `clips[clipIndex]` back to the global
  /// output timeline timestamp (accounting for preceding clips, trims, and
  /// [playbackSpeed]).
  static Duration sourceToOutputTime({
    required List<VideoClip> clips,
    required int clipIndex,
    required Duration sourcePosition,
    required double playbackSpeed,
  }) {
    if (clips.isEmpty || clipIndex < 0 || clipIndex >= clips.length) {
      return Duration.zero;
    }

    final speed = playbackSpeed <= 0 ? 1.0 : playbackSpeed;
    var priorSourceUs = 0;
    for (var i = 0; i < clipIndex; i++) {
      priorSourceUs += clips[i].trimmedDuration.inMicroseconds;
    }

    final clip = clips[clipIndex];
    final clampedSourceUs = sourcePosition.inMicroseconds.clamp(
      clip.trimStart.inMicroseconds,
      clip.trimEnd.inMicroseconds,
    );
    final inClipSourceUs = clampedSourceUs - clip.trimStart.inMicroseconds;
    final totalSourceUs = priorSourceUs + inClipSourceUs;
    return Duration(microseconds: (totalSourceUs / speed).round());
  }

  /// Computes the target playback position inside [music] for a given output
  /// timeline position [outputTime].
  ///
  /// Background music ALWAYS plays at `1.0x` independent of video speed:
  /// `musicPos = music.startOffset + outputTime`.
  /// Returns `null` if [musicPos] is at or past `music.duration`.
  static Duration? musicPositionForOutputTime({
    required MusicTrack music,
    required Duration outputTime,
  }) {
    final safeOut = outputTime.isNegative ? Duration.zero : outputTime;
    final pos = music.startOffset + safeOut;
    if (pos >= music.duration) {
      return null;
    }
    return pos;
  }
}
