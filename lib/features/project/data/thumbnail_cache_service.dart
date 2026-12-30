import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../media_engine/application/media_engine_provider.dart';
import '../../media_engine/domain/media_engine.dart';
import '../domain/video_clip.dart';

/// Asynchronously generates and caches JPEG thumbnails per clip off the UI
/// thread so scrolling and drag-reordering clips remain 60fps.
class ThumbnailCacheController extends Notifier<Map<String, String>> {
  final Map<String, Future<void>> _inFlight = <String, Future<void>>{};

  @override
  Map<String, String> build() => const <String, String>{};

  /// Ensures a cached thumbnail exists for [clip] without duplicating work.
  void ensureThumbnail(VideoClip clip) {
    final existing = state[clip.id];
    if (existing != null && File(existing).existsSync()) {
      return;
    }
    if (_inFlight.containsKey(clip.id)) {
      return;
    }

    final engine = ref.read(mediaEngineProvider);
    if (engine == null) {
      return;
    }

    final job = _generate(engine, clip);
    _inFlight[clip.id] = job;
    job.whenComplete(() => _inFlight.remove(clip.id));
  }

  Future<void> _generate(MediaEngine engine, VideoClip clip) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final thumbDir = Directory(p.join(tempDir.path, 'autocap_thumbs'));
      if (!thumbDir.existsSync()) {
        await thumbDir.create(recursive: true);
      }

      final outPath = p.join(thumbDir.path, '${clip.id}.jpg');
      final probePos = clip.trimStart + const Duration(milliseconds: 250);
      final safePos = probePos < clip.sourceDuration
          ? probePos
          : clip.trimStart;

      final result = await engine.extractThumbnail(
        clip.path,
        outputPath: outPath,
        position: safePos,
        maxWidth: 240,
      );
      if (result != null && File(result).existsSync()) {
        state = Map<String, String>.unmodifiable(<String, String>{
          ...state,
          clip.id: result,
        });
      }
    } catch (_) {
      // Non-fatal: clip renders with a clean icon fallback if thumbnail fails.
    }
  }

  void evict(String clipId) {
    if (!state.containsKey(clipId)) return;
    final next = Map<String, String>.of(state)..remove(clipId);
    state = Map<String, String>.unmodifiable(next);
  }
}

final thumbnailCacheProvider =
    NotifierProvider<ThumbnailCacheController, Map<String, String>>(
      ThumbnailCacheController.new,
    );
