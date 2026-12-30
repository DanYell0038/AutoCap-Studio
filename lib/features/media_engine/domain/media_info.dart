import 'package:flutter/foundation.dart';

import '../../../core/utils/media_security.dart';

/// Metadata returned by probing a media file with FFprobe.
@immutable
class MediaInfo {
  const MediaInfo({
    required this.duration,
    required this.width,
    required this.height,
    required this.fps,
    required this.rotation,
    required this.hasAudio,
  });

  final Duration duration;
  final int width;
  final int height;
  final double fps;
  final int rotation;
  final bool hasAudio;

  /// Validates that this metadata represents a supported, non-corrupted video
  /// file before importing or processing.
  void validateForVideo() {
    if (width <= 0 || height <= 0) {
      throw const FormatException(
        'Unsupported or corrupted video file: no valid video stream found.',
      );
    }
    if (width > MediaSecurity.maxSupportedDimension ||
        height > MediaSecurity.maxSupportedDimension) {
      throw FormatException(
        'Video resolution ${width}x$height exceeds the maximum supported '
        'dimension (${MediaSecurity.maxSupportedDimension}px).',
      );
    }
    if (duration <= Duration.zero) {
      throw const FormatException(
        'Unsupported or corrupted video file: invalid duration.',
      );
    }
  }

  /// Validates that this metadata represents a valid audio track.
  void validateForAudio() {
    if (!hasAudio) {
      throw const FormatException(
        'Selected file does not contain a playable audio stream.',
      );
    }
    if (duration <= Duration.zero) {
      throw const FormatException(
        'Unsupported or corrupted audio file: invalid duration.',
      );
    }
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MediaInfo &&
        other.duration == duration &&
        other.width == width &&
        other.height == height &&
        other.fps == fps &&
        other.rotation == rotation &&
        other.hasAudio == hasAudio;
  }

  @override
  int get hashCode =>
      Object.hash(duration, width, height, fps, rotation, hasAudio);
}
