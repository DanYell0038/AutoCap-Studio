import 'dart:convert';

import '../../../core/utils/media_security.dart';
import '../domain/media_info.dart';

/// Pure-Dart parser for `ffprobe -v quiet -print_format json -show_format
/// -show_streams` output.
abstract final class FfprobeParser {
  /// Parses FFprobe JSON output into [MediaInfo].
  ///
  /// Retains full duration for both video and audio-only files (MP3/WAV/M4A),
  /// validates against NaN/negative durations and absurd resolutions, and
  /// normalizes width/height when display rotation is ±90° or 270°.
  static MediaInfo parseJson(String jsonOutput) {
    final decoded = jsonDecode(jsonOutput);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('FFprobe output is not a JSON object.');
    }

    final streamsRaw = decoded['streams'];
    final streams = streamsRaw is List
        ? streamsRaw.whereType<Map<String, dynamic>>().toList()
        : const <Map<String, dynamic>>[];

    Map<String, dynamic>? videoStream;
    Map<String, dynamic>? audioStream;
    for (final stream in streams) {
      final codecType = stream['codec_type'];
      if (codecType == 'video' && videoStream == null) {
        // Skip attached cover art (e.g. MP3 album art).
        final disposition = stream['disposition'];
        final isAttachedPic =
            disposition is Map<String, dynamic> &&
            disposition['attached_pic'] == 1;
        if (!isAttachedPic) {
          videoStream = stream;
        }
      } else if (codecType == 'audio' && audioStream == null) {
        audioStream = stream;
      }
    }

    final format = decoded['format'] is Map<String, dynamic>
        ? decoded['format'] as Map<String, dynamic>
        : const <String, dynamic>{};

    final rawDuration =
        format['duration'] ??
        videoStream?['duration'] ??
        audioStream?['duration'];
    final parsedDuration = _parseDouble(rawDuration);
    if (rawDuration != null &&
        (parsedDuration == null ||
            !parsedDuration.isFinite ||
            parsedDuration < 0)) {
      throw const FormatException(
        'Media file has an invalid or corrupted duration.',
      );
    }

    final durationSeconds = parsedDuration ?? 0.0;
    final duration = Duration(
      microseconds: (durationSeconds.clamp(0.0, 86400.0 * 7) * 1000000).round(),
    );

    var width = _parseInt(videoStream?['width']) ?? 0;
    var height = _parseInt(videoStream?['height']) ?? 0;
    if (width < 0 || height < 0) {
      throw FormatException(
        'Invalid negative video dimensions (${width}x$height).',
      );
    }
    if (width > MediaSecurity.maxSupportedDimension ||
        height > MediaSecurity.maxSupportedDimension) {
      throw FormatException(
        'Video resolution ${width}x$height exceeds the maximum supported '
        'dimension (${MediaSecurity.maxSupportedDimension}px).',
      );
    }

    final rotation = _extractRotation(videoStream);

    if (rotation.abs() % 180 == 90 && width > 0 && height > 0) {
      final temp = width;
      width = height;
      height = temp;
    }

    final fps =
        _parseFrameRate(videoStream?['avg_frame_rate']) ??
        _parseFrameRate(videoStream?['r_frame_rate']) ??
        0.0;

    return MediaInfo(
      duration: duration,
      width: width,
      height: height,
      fps: fps,
      rotation: rotation,
      hasAudio: audioStream != null,
    );
  }

  static int _extractRotation(Map<String, dynamic>? stream) {
    if (stream == null) return 0;

    // 1. Check tags.rotate (legacy MP4/MOV metadata; supports int or decimal).
    final tags = stream['tags'];
    if (tags is Map<String, dynamic>) {
      final tagRot = _parseDouble(tags['rotate']);
      if (tagRot != null && tagRot.isFinite && tagRot.round() != 0) {
        return _normalizeRotation(tagRot.round());
      }
    }

    // 2. Check side_data_list Display Matrix rotation (modern FFprobe).
    final sideData = stream['side_data_list'];
    if (sideData is List) {
      for (final entry in sideData.whereType<Map<String, dynamic>>()) {
        final rot = _parseDouble(entry['rotation']);
        if (rot != null && rot.isFinite && rot.round() != 0) {
          return _normalizeRotation(rot.round());
        }
      }
    }

    return 0;
  }

  static int _normalizeRotation(int degrees) {
    final mod = ((degrees % 360) + 360) % 360;
    return mod;
  }

  static double? _parseFrameRate(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    final parts = raw.split('/');
    if (parts.length == 2) {
      final num = double.tryParse(parts[0]);
      final den = double.tryParse(parts[1]);
      if (num != null &&
          den != null &&
          num.isFinite &&
          den.isFinite &&
          den > 0) {
        final value = num / den;
        return (value.isFinite && value > 0) ? value : null;
      }
    }
    final parsed = double.tryParse(raw);
    return (parsed != null && parsed.isFinite && parsed > 0) ? parsed : null;
  }

  static double? _parseDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }

  static int? _parseInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num && raw.isFinite) return raw.round();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }
}
