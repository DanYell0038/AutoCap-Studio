import 'ffmpeg_execution.dart';
import 'media_capabilities.dart';
import 'media_info.dart';

/// Platform abstraction for FFmpeg / FFprobe media processing.
abstract class MediaEngine {
  String get backendName;

  /// Probes installed filters and encoders for this backend.
  Future<MediaCapabilities> detectCapabilities();

  /// Executes an FFmpeg command asynchronously off the UI thread.
  MediaExecutionHandle executeFfmpeg(
    List<String> arguments, {
    Duration? expectedDuration,
    void Function(MediaProgress progress)? onProgress,
    void Function(String logLine)? onLog,
  });

  /// Probes media metadata (duration, dimensions, rotation, fps, audio) via
  /// FFprobe JSON output.
  Future<MediaInfo> probe(String path);

  /// Extracts a single JPEG thumbnail frame at [position] scaled to [maxWidth].
  Future<String?> extractThumbnail(
    String videoPath, {
    required String outputPath,
    Duration position = const Duration(milliseconds: 500),
    int maxWidth = 320,
  });
}
