import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/utils/media_security.dart';
import '../../media_engine/domain/ffmpeg_execution.dart';
import '../../media_engine/domain/media_engine.dart';
import '../../project/domain/video_clip.dart';

/// Thrown when none of the imported clips contain an audio stream to
/// transcribe (e.g., silent screen recordings or B-roll clips).
class NoAudioTrackException implements Exception {
  const NoAudioTrackException([
    this.message = 'This video has no audio track to transcribe.',
  ]);

  final String message;

  @override
  String toString() => message;
}

/// Extracts a 16 kHz mono 16-bit PCM WAV strictly from the trimmed video clips
/// at 1.0x source speed — NEVER mixing in the background music track.
///
/// Uses sample-accurate post-decode `atrim=start=...:end=...,asetpts=PTS-STARTPTS`
/// inside `filter_complex` (never pre-input keyframe-snapped `-ss`), eliminating
/// 0.2s–1.5s keyframe drift on trimmed clips.
abstract final class AudioExtractorService {
  /// Pure-Dart FFmpeg argument builder for sample-accurate 16 kHz mono WAV
  /// extraction from [clips] only (excluding any background music track and
  /// without applying playback speed changes).
  static List<String> buildExtractWavArgs({
    required List<VideoClip> clips,
    required String outputWavPath,
    List<bool>? clipHasAudio,
  }) {
    if (clips.isEmpty) {
      throw ArgumentError.value(
        clips,
        'clips',
        'At least one clip is required',
      );
    }

    final args = <String>[
      '-nostdin',
      '-protocol_whitelist',
      MediaSecurity.protocolWhitelist,
      '-y',
    ];
    final filterParts = <String>[];
    final concatLabels = <String>[];
    var inputIndex = 0;

    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      final hasAudio = clipHasAudio == null || i >= clipHasAudio.length
          ? clip.hasAudio
          : clipHasAudio[i];

      final startSec = _fmtSec(clip.trimStart);
      final endSec = _fmtSec(clip.trimEnd);
      final durSec = _fmtSec(clip.trimmedDuration);

      if (hasAudio) {
        args.addAll(<String>['-i', clip.path]);
        filterParts.add(
          '[$inputIndex:a]atrim=start=$startSec:end=$endSec,'
          'asetpts=PTS-STARTPTS,'
          'aresample=16000,aformat=sample_fmts=s16:channel_layouts=mono[a$i]',
        );
        inputIndex += 1;
      } else {
        // Silent B-roll clip: insert exact matching silence so speech
        // timestamps on subsequent clips stay sample-locked to the timeline.
        filterParts.add(
          'anullsrc=r=16000:cl=mono,atrim=duration=$durSec,'
          'asetpts=PTS-STARTPTS[a$i]',
        );
      }
      concatLabels.add('[a$i]');
    }

    if (clips.length == 1) {
      filterParts.add('${concatLabels.first}acopy[aout]');
    } else {
      filterParts.add(
        '${concatLabels.join()}concat=n=${clips.length}:v=0:a=1[aout]',
      );
    }

    args.addAll(<String>[
      '-filter_complex',
      filterParts.join(';'),
      '-map',
      '[aout]',
      '-vn',
      '-ac',
      '1',
      '-ar',
      '16000',
      '-c:a',
      'pcm_s16le',
      outputWavPath,
    ]);

    return args;
  }

  /// Extracts the 16 kHz mono WAV for [clips] into a temporary file using
  /// [engine]. Caller is responsible for deleting the temp WAV when done.
  static Future<({MediaExecutionHandle handle, String wavPath})> startExtract({
    required MediaEngine engine,
    required List<VideoClip> clips,
    void Function(MediaProgress progress)? onProgress,
    Directory? tempDirOverride,
  }) async {
    final tempDir = tempDirOverride ?? await getTemporaryDirectory();
    final workDir = Directory(p.join(tempDir.path, 'autocap_asr'));
    if (!workDir.existsSync()) {
      await workDir.create(recursive: true);
    }
    final wavPath = p.join(
      workDir.path,
      MediaSecurity.generateSafeTempFileName(prefix: 'asr', extension: 'wav'),
    );

    final validatedClips = <VideoClip>[];
    final hasAudioFlags = <bool>[];
    var totalSourceUs = 0;
    for (final clip in clips) {
      final canonicalPath = MediaSecurity.validateLocalInputFile(clip.path);
      validatedClips.add(clip.copyWith(path: canonicalPath));
      totalSourceUs += clip.trimmedDuration.inMicroseconds;
      try {
        final info = await engine.probe(canonicalPath);
        hasAudioFlags.add(info.hasAudio);
      } catch (_) {
        // Fall back to known clip metadata rather than assuming audio exists.
        hasAudioFlags.add(clip.hasAudio);
      }
    }

    if (!hasAudioFlags.any((has) => has)) {
      throw const NoAudioTrackException();
    }

    final args = buildExtractWavArgs(
      clips: validatedClips,
      outputWavPath: wavPath,
      clipHasAudio: hasAudioFlags,
    );

    final handle = engine.executeFfmpeg(
      args,
      expectedDuration: Duration(microseconds: totalSourceUs),
      onProgress: onProgress,
    );

    return (handle: handle, wavPath: wavPath);
  }

  static String _fmtSec(Duration d) {
    final safeUs = d.isNegative ? 0 : d.inMicroseconds;
    return (safeUs / 1e6).toStringAsFixed(6);
  }
}
