import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/utils/id_generator.dart';
import '../../../core/utils/media_security.dart';
import '../../media_engine/application/media_engine_provider.dart';
import '../../media_engine/domain/media_engine.dart';
import '../application/project_controller.dart';
import '../domain/music_track.dart';
import '../domain/video_clip.dart';
import 'thumbnail_cache_service.dart';

/// Result returned when importing clips or music.
class MediaImportResult {
  const MediaImportResult({
    this.importedCount = 0,
    this.errors = const <String>[],
  });

  final int importedCount;
  final List<String> errors;
}

/// Imports video clips and full-length background music tracks using
/// `FilePicker` + `MediaEngine.probe`, with busy-state locking and strict
/// local-file & metadata validation.
class MediaImportService {
  MediaImportService(this._ref);

  final Ref _ref;
  bool _isImportingClips = false;
  bool _isImportingMusic = false;

  static const List<String> videoExtensions = <String>[
    'mp4',
    'mov',
    'mkv',
    'webm',
    'avi',
    'm4v',
  ];

  static const List<String> audioExtensions = <String>[
    'mp3',
    'wav',
    'm4a',
    'aac',
    'ogg',
    'flac',
  ];

  /// Picks one or more video files, validates & probes each via FFprobe,
  /// appends them to the project, and kicks off async thumbnail generation.
  Future<MediaImportResult> pickAndImportClips() async {
    if (_isImportingClips) {
      return const MediaImportResult();
    }
    _isImportingClips = true;
    try {
      final engine = _ref.read(mediaEngineProvider);
      if (engine == null) {
        return const MediaImportResult(
          errors: <String>['Media engine is not initialized yet.'],
        );
      }

      final files = await FilePicker.pickFiles(
        dialogTitle: 'Import video clips',
        type: FileType.custom,
        allowedExtensions: videoExtensions,
      );
      if (files.isEmpty) {
        return const MediaImportResult();
      }

      final clips = <VideoClip>[];
      final errors = <String>[];
      for (final file in files) {
        final path = file.path;
        if (path == null || path.isEmpty) continue;
        try {
          final clip = await _probeVideoClip(engine, path);
          clips.add(clip);
        } catch (e) {
          errors.add(
            '${p.basename(path)}: ${MediaSecurity.formatUserError(e)}',
          );
        }
      }

      if (clips.isNotEmpty) {
        _ref.read(projectControllerProvider.notifier).addClips(clips);
        final thumbCache = _ref.read(thumbnailCacheProvider.notifier);
        for (final clip in clips) {
          thumbCache.ensureThumbnail(clip);
        }
      }

      return MediaImportResult(importedCount: clips.length, errors: errors);
    } finally {
      _isImportingClips = false;
    }
  }

  /// Picks a single audio file and probes its FULL duration (never truncated)
  /// so the user can slide `startOffset` anywhere across the entire song.
  Future<MediaImportResult> pickAndImportMusic() async {
    if (_isImportingMusic) {
      return const MediaImportResult();
    }
    _isImportingMusic = true;
    try {
      final engine = _ref.read(mediaEngineProvider);
      if (engine == null) {
        return const MediaImportResult(
          errors: <String>['Media engine is not initialized yet.'],
        );
      }

      final file = await FilePicker.pickFile(
        dialogTitle: 'Add background music',
        type: FileType.custom,
        allowedExtensions: audioExtensions,
      );
      final path = file?.path;
      if (path == null || path.isEmpty) {
        return const MediaImportResult();
      }

      try {
        final canonicalPath = MediaSecurity.validateLocalInputFile(path);
        final info = await engine.probe(canonicalPath);
        info.validateForAudio();
        final track = MusicTrack(
          path: canonicalPath,
          displayName: p.basename(canonicalPath),
          duration: info.duration,
        );
        _ref.read(projectControllerProvider.notifier).setMusic(track);
        return const MediaImportResult(importedCount: 1);
      } catch (e) {
        return MediaImportResult(
          errors: <String>[
            '${p.basename(path)}: ${MediaSecurity.formatUserError(e)}',
          ],
        );
      }
    } finally {
      _isImportingMusic = false;
    }
  }

  Future<VideoClip> _probeVideoClip(MediaEngine engine, String path) async {
    final canonicalPath = MediaSecurity.validateLocalInputFile(path);
    final info = await engine.probe(canonicalPath);
    info.validateForVideo();
    final duration = info.duration > minClipDuration
        ? info.duration
        : minClipDuration;
    return VideoClip(
      id: newId('clip'),
      path: canonicalPath,
      displayName: p.basename(canonicalPath),
      sourceDuration: duration,
      trimStart: Duration.zero,
      trimEnd: duration,
      width: info.width,
      height: info.height,
      rotation: info.rotation,
      hasAudio: info.hasAudio,
    );
  }
}

final mediaImportServiceProvider = Provider<MediaImportService>(
  MediaImportService.new,
);
