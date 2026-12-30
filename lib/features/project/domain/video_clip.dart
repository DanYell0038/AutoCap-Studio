import 'package:flutter/foundation.dart';

/// Immutable video clip entry in the project timeline.
@immutable
class VideoClip {
  const VideoClip({
    required this.id,
    required this.path,
    required this.displayName,
    required this.sourceDuration,
    required this.trimStart,
    required this.trimEnd,
    required this.width,
    required this.height,
    this.rotation = 0,
    this.hasAudio = true,
  });

  final String id;
  final String path;
  final String displayName;
  final Duration sourceDuration;
  final Duration trimStart;
  final Duration trimEnd;
  final int width;
  final int height;
  final int rotation;
  final bool hasAudio;

  Duration get trimmedDuration {
    final diff = trimEnd - trimStart;
    return diff.isNegative ? Duration.zero : diff;
  }

  VideoClip copyWith({
    String? id,
    String? path,
    String? displayName,
    Duration? sourceDuration,
    Duration? trimStart,
    Duration? trimEnd,
    int? width,
    int? height,
    int? rotation,
    bool? hasAudio,
  }) {
    return VideoClip(
      id: id ?? this.id,
      path: path ?? this.path,
      displayName: displayName ?? this.displayName,
      sourceDuration: sourceDuration ?? this.sourceDuration,
      trimStart: trimStart ?? this.trimStart,
      trimEnd: trimEnd ?? this.trimEnd,
      width: width ?? this.width,
      height: height ?? this.height,
      rotation: rotation ?? this.rotation,
      hasAudio: hasAudio ?? this.hasAudio,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VideoClip &&
        other.id == id &&
        other.path == path &&
        other.displayName == displayName &&
        other.sourceDuration == sourceDuration &&
        other.trimStart == trimStart &&
        other.trimEnd == trimEnd &&
        other.width == width &&
        other.height == height &&
        other.rotation == rotation &&
        other.hasAudio == hasAudio;
  }

  @override
  int get hashCode => Object.hash(
    id,
    path,
    displayName,
    sourceDuration,
    trimStart,
    trimEnd,
    width,
    height,
    rotation,
    hasAudio,
  );
}
