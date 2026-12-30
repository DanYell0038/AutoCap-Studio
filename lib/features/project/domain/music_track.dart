import 'package:flutter/foundation.dart';

/// Optional background music track that always plays at independent 1.0x speed.
@immutable
class MusicTrack {
  const MusicTrack({
    required this.path,
    required this.displayName,
    required this.duration,
    this.volume = 0.8,
    this.startOffset = Duration.zero,
  });

  final String path;
  final String displayName;
  final Duration duration;
  final double volume;
  final Duration startOffset;

  MusicTrack copyWith({
    String? path,
    String? displayName,
    Duration? duration,
    double? volume,
    Duration? startOffset,
  }) {
    return MusicTrack(
      path: path ?? this.path,
      displayName: displayName ?? this.displayName,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      startOffset: startOffset ?? this.startOffset,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MusicTrack &&
        other.path == path &&
        other.displayName == displayName &&
        other.duration == duration &&
        other.volume == volume &&
        other.startOffset == startOffset;
  }

  @override
  int get hashCode =>
      Object.hash(path, displayName, duration, volume, startOffset);
}
