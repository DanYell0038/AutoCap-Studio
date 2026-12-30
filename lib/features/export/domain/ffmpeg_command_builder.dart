import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/utils/media_security.dart';
import '../../../core/utils/normalized_rect.dart';
import '../../project/domain/project.dart';
import '../../watermark/domain/watermark_models.dart';
import '../../watermark/domain/watermark_solver.dart';
import 'export_preset.dart';

/// H.264 encoder target used by [FfmpegCommandBuilder].
enum VideoEncoderKind {
  libx264('libx264', 'Software (libx264)', isHardware: false),
  h264Nvenc('h264_nvenc', 'NVIDIA NVENC', isHardware: true),
  h264Qsv('h264_qsv', 'Intel Quick Sync', isHardware: true),
  h264Amf('h264_amf', 'AMD AMF', isHardware: true),
  h264Mediacodec('h264_mediacodec', 'Android MediaCodec', isHardware: true);

  const VideoEncoderKind(
    this.ffmpegName,
    this.label, {
    required this.isHardware,
  });

  final String ffmpegName;
  final String label;
  final bool isHardware;

  static VideoEncoderKind? fromFfmpegName(String name) {
    for (final kind in VideoEncoderKind.values) {
      if (kind.ffmpegName == name) return kind;
    }
    return null;
  }
}

/// Resolved even-integer output dimensions.
@immutable
class ExportDimensions {
  const ExportDimensions({required this.width, required this.height});

  final int width;
  final int height;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ExportDimensions &&
        other.width == width &&
        other.height == height;
  }

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => '${width}x$height';
}

/// Pure-Dart single-pass FFmpeg `filter_complex` command builder.
///
/// Compiles sample-accurate clip trimming + normalization + concatenation +
/// global video speed + independent `1.0x` background music mixing +
/// non-blurry watermark removal (`Smart Clone`, `Corner Crop`, `Edge Inpaint`
/// with optional grain match, `Privacy Blur`) + `.ass` subtitle burn-in into
/// ONE single encoding pass with universal `yuv420p` and `+faststart`.
abstract final class FfmpegCommandBuilder {
  /// Resolves target output dimensions for [preset], preserving aspect ratio
  /// (capping the shorter side so 9:16 portrait 1080×1920 stays 1080×1920 on
  /// 1080p preset) and strictly forcing even integers `(dim ~/ 2) * 2`.
  static ExportDimensions resolveOutputDimensions({
    required int sourceWidth,
    required int sourceHeight,
    required ExportPreset preset,
  }) {
    final safeW = sourceWidth > 0 ? sourceWidth : 1920;
    final safeH = sourceHeight > 0 ? sourceHeight : 1080;

    double scale = 1.0;
    final cap = preset.maxHeight;
    if (cap != null) {
      final shortSide = math.min(safeW, safeH);
      if (shortSide > cap) {
        scale = cap / shortSide;
      }
    }

    final rawW = (safeW * scale).round();
    final rawH = (safeH * scale).round();
    final evenW = math.max(2, (rawW ~/ 2) * 2);
    final evenH = math.max(2, (rawH ~/ 2) * 2);
    return ExportDimensions(width: evenW, height: evenH);
  }

  /// Escapes a filesystem path for FFmpeg filter option values (such as
  /// `ass=filename='...':fontsdir='...'`), converting backslashes to forward
  /// slashes and escaping Windows drive colons (`C:/...` -> `C\:/...`) and all
  /// filtergraph metacharacters (`'`, `;`, `,`, `[`, `]`).
  static String escapeFilterPath(String rawPath) =>
      MediaSecurity.escapeFfmpegFilterPath(rawPath);

  /// Safely chains FFmpeg `atempo` filters for any positive [speed].
  /// Returns an empty string when `speed == 1.0`.
  static String chainAtempoFilters(double speed) {
    if ((speed - 1.0).abs() < 0.001) return '';
    final filters = <String>[];
    var remaining = speed.clamp(0.25, 4.0);

    while (remaining > 2.0) {
      filters.add('atempo=2.0');
      remaining /= 2.0;
    }
    while (remaining < 0.5) {
      filters.add('atempo=0.5');
      remaining /= 0.5;
    }
    if ((remaining - 1.0).abs() >= 0.001) {
      filters.add('atempo=${remaining.toStringAsFixed(4)}');
    }
    return filters.join(',');
  }

  /// Strictly clamps a watermark [PixelRect] inside `[1, frameW - 2]` and
  /// `[1, frameH - 2]` (with `w >= 2, h >= 2`) so FFmpeg's `delogo` filter
  /// never aborts when a box touches screen edges or corners.
  static PixelRect clampDelogoRect(
    PixelRect rect,
    int frameWidth,
    int frameHeight,
  ) {
    if (frameWidth < 4 || frameHeight < 4) {
      return const PixelRect(x: 1, y: 1, width: 2, height: 2);
    }
    final maxX = frameWidth - 3;
    final maxY = frameHeight - 3;
    final x = rect.x.clamp(1, maxX);
    final y = rect.y.clamp(1, maxY);
    final maxW = frameWidth - 1 - x;
    final maxH = frameHeight - 1 - y;
    final w = rect.width.clamp(2, maxW);
    final h = rect.height.clamp(2, maxH);
    return PixelRect(x: x, y: y, width: w, height: h);
  }

  /// Returns FFmpeg video encoder arguments for [encoder] and target [dims].
  static List<String> encoderArguments(
    VideoEncoderKind encoder,
    ExportDimensions dims,
  ) {
    final pixels = dims.width * dims.height;
    final targetBitrate = pixels >= 3840 * 2160
        ? '24M'
        : (pixels >= 1920 * 1080 ? '12M' : '6M');

    return switch (encoder) {
      VideoEncoderKind.libx264 => const <String>[
        '-c:v',
        'libx264',
        '-crf',
        '18',
        '-preset',
        'fast',
      ],
      VideoEncoderKind.h264Nvenc => const <String>[
        '-c:v',
        'h264_nvenc',
        '-preset',
        'p4',
        '-cq',
        '19',
        '-b:v',
        '0',
      ],
      VideoEncoderKind.h264Qsv => const <String>[
        '-c:v',
        'h264_qsv',
        '-global_quality',
        '20',
      ],
      VideoEncoderKind.h264Amf => const <String>[
        '-c:v',
        'h264_amf',
        '-quality',
        'balanced',
        '-rc',
        'cqp',
        '-qp_i',
        '19',
        '-qp_p',
        '21',
      ],
      VideoEncoderKind.h264Mediacodec => <String>[
        '-c:v',
        'h264_mediacodec',
        '-b:v',
        targetBitrate,
      ],
    };
  }

  /// Compiles the complete single-pass FFmpeg argument list for exporting
  /// [project] + [watermark] + optional burned-in `.ass` subtitles.
  static List<String> buildExportArgs({
    required Project project,
    required WatermarkSettings watermark,
    required String outputPath,
    required VideoEncoderKind encoder,
    List<bool>? clipHasAudio,
    String? assFilePath,
    String? fontsDirPath,
    double targetFps = 30.0,
  }) {
    if (project.clips.isEmpty) {
      throw ArgumentError.value(
        project.clips,
        'project.clips',
        'At least one video clip is required for export.',
      );
    }

    final primary = project.clips.first;
    final dims = resolveOutputDimensions(
      sourceWidth: primary.width,
      sourceHeight: primary.height,
      preset: project.exportPreset,
    );
    final outW = dims.width;
    final outH = dims.height;

    final fpsCap = project.exportPreset.maxFps?.toDouble();
    final safeFps = fpsCap != null
        ? math.min(targetFps > 0 ? targetFps : 30.0, fpsCap)
        : (targetFps > 0 ? targetFps : 30.0);
    final fpsStr = safeFps.toStringAsFixed(safeFps % 1 == 0 ? 0 : 2);

    final args = <String>[
      '-nostdin',
      '-protocol_whitelist',
      MediaSecurity.protocolWhitelist,
      '-y',
    ];
    final filters = <String>[];
    final concatInputs = <String>[];

    // 1. Add inputs and perform sample-accurate post-decode trim/atrim inside
    //    filter_complex (matching AudioExtractorService & TimelineMath to the
    //    exact millisecond with zero keyframe drift).
    for (var i = 0; i < project.clips.length; i++) {
      final clip = project.clips[i];
      final hasAudio = clipHasAudio == null || i >= clipHasAudio.length
          ? true
          : clipHasAudio[i];

      final startSec = _fmtSec(clip.trimStart);
      final endSec = _fmtSec(clip.trimEnd);
      final durSec = _fmtSec(clip.trimmedDuration);

      args.addAll(<String>['-i', clip.path]);

      filters.add(
        '[$i:v]trim=start=$startSec:end=$endSec,setpts=PTS-STARTPTS,'
        'scale=$outW:$outH:force_original_aspect_ratio=decrease,'
        'pad=$outW:$outH:(ow-iw)/2:(oh-ih)/2:black,'
        'setsar=1,fps=$fpsStr,format=yuv420p[v$i]',
      );

      if (hasAudio) {
        filters.add(
          '[$i:a]atrim=start=$startSec:end=$endSec,asetpts=PTS-STARTPTS,'
          'aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo[a$i]',
        );
      } else {
        filters.add(
          'anullsrc=r=48000:cl=stereo,atrim=duration=$durSec,'
          'asetpts=PTS-STARTPTS[a$i]',
        );
      }

      concatInputs.add('[v$i][a$i]');
    }

    // Optional background music input (always independent 1.0x).
    final music = project.music;
    int? musicInputIndex;
    if (music != null) {
      musicInputIndex = project.clips.length;
      args.addAll(<String>['-i', music.path]);
    }

    // 2. Concatenate normalized clips.
    String currentV;
    String currentA;
    if (project.clips.length == 1) {
      currentV = 'v0';
      currentA = 'a0';
    } else {
      filters.add(
        '${concatInputs.join()}concat=n=${project.clips.length}:v=1:a=1[vcat][acat]',
      );
      currentV = 'vcat';
      currentA = 'acat';
    }

    // 3. Apply global playback speed ONLY to concatenated video + video audio.
    final speed = project.playbackSpeed.clamp(0.5, 2.0);
    if ((speed - 1.0).abs() >= 0.001) {
      final invSpeed = (1.0 / speed).toStringAsFixed(6);
      filters.add('[$currentV]setpts=$invSpeed*PTS[vsped]');
      currentV = 'vsped';

      final atempo = chainAtempoFilters(speed);
      if (atempo.isNotEmpty) {
        filters.add('[$currentA]$atempo,asetpts=PTS-STARTPTS[asped]');
        currentA = 'asped';
      }
    }

    // 4. Apply watermark removal mode in-graph.
    currentV = _appendWatermarkFilters(
      filters: filters,
      currentV: currentV,
      watermark: watermark,
      outW: outW,
      outH: outH,
    );

    // 5. Burn in styled .ASS subtitles with bundled fontsdir.
    if (assFilePath != null && assFilePath.trim().isNotEmpty) {
      final escapedAss = escapeFilterPath(assFilePath);
      final fontsPart = (fontsDirPath != null && fontsDirPath.trim().isNotEmpty)
          ? ":fontsdir='${escapeFilterPath(fontsDirPath)}'"
          : '';
      filters.add("[$currentV]ass=filename='$escapedAss'$fontsPart[vsub]");
      currentV = 'vsub';
    }

    // Final video format + strictly even H.264 dimension guarantee.
    filters.add(
      '[$currentV]scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p[vout]',
    );

    // 6. Audio mixing: video audio + independent 1.0x background music.
    final includeVideoAudio =
        !project.videoMuted && project.videoVolume > 0.001;
    final hasMusic = music != null && musicInputIndex != null;
    final outDurSec = _fmtSec(project.outputDuration);

    var mapAudio = true;
    if (includeVideoAudio && hasMusic) {
      final vVol = project.videoVolume.clamp(0.0, 1.0).toStringAsFixed(3);
      final mVol = music.volume.clamp(0.0, 1.0).toStringAsFixed(3);
      final mStart = _fmtSec(music.startOffset);
      filters
        ..add('[$currentA]volume=$vVol[avaudio]')
        ..add(
          '[$musicInputIndex:a]atrim=start=$mStart,asetpts=PTS-STARTPTS,'
          'aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,'
          'volume=$mVol[amusic]',
        )
        ..add(
          '[avaudio][amusic]amix=inputs=2:duration=first:'
          'dropout_transition=0:normalize=0[aout]',
        );
    } else if (!includeVideoAudio && hasMusic) {
      final mVol = music.volume.clamp(0.0, 1.0).toStringAsFixed(3);
      final mStart = _fmtSec(music.startOffset);
      filters.add(
        '[$musicInputIndex:a]atrim=start=$mStart:duration=$outDurSec,'
        'asetpts=PTS-STARTPTS,'
        'aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,'
        'volume=$mVol[aout]',
      );
    } else if (includeVideoAudio && !hasMusic) {
      final vVol = project.videoVolume.clamp(0.0, 1.0).toStringAsFixed(3);
      filters.add('[$currentA]volume=$vVol[aout]');
    } else {
      mapAudio = false;
    }

    args.addAll(<String>[
      '-filter_complex',
      filters.join(';'),
      '-map',
      '[vout]',
    ]);

    if (mapAudio) {
      args.addAll(<String>['-map', '[aout]']);
    } else {
      args.add('-an');
    }

    args.addAll(encoderArguments(encoder, dims));
    args.addAll(<String>['-pix_fmt', 'yuv420p', '-metadata:s:v:0', 'rotate=0']);

    if (mapAudio) {
      args.addAll(<String>['-c:a', 'aac', '-b:a', '192k']);
    }

    args.addAll(<String>['-movflags', '+faststart', outputPath]);
    return args;
  }

  static String _appendWatermarkFilters({
    required List<String> filters,
    required String currentV,
    required WatermarkSettings watermark,
    required int outW,
    required int outH,
  }) {
    switch (watermark.mode) {
      case WatermarkMode.smartClone:
        if (watermark.boxes.isEmpty) return currentV;
        var label = currentV;
        for (var i = 0; i < watermark.boxes.length; i++) {
          final px = WatermarkSolver.clampBoxToFrame(
            watermark.boxes[i].rect.toPixelRect(outW, outH),
            frameWidth: outW,
            frameHeight: outH,
          );
          final solution = WatermarkSolver.resolveCloneSource(
            px,
            frameWidth: outW,
            frameHeight: outH,
            preferred: watermark.cloneDirection,
          );
          final nextLabel = 'vwm$i';
          if (solution == null) {
            // Box too large for a non-overlapping neighbor: gracefully fall
            // back to edge-clamped delogo so FFmpeg never errors.
            final safePx = clampDelogoRect(px, outW, outH);
            filters.add(
              '[$label]delogo=x=${safePx.x}:y=${safePx.y}:'
              'w=${safePx.width}:h=${safePx.height}[$nextLabel]',
            );
          } else {
            final src = WatermarkSolver.clampBoxToFrame(
              solution.sourceRect,
              frameWidth: outW,
              frameHeight: outH,
            );
            final feather = math.max(1, solution.featherPx);
            final baseL = 'vcb$i';
            final patchL = 'vcp$i';
            final featherL = 'vcf$i';
            filters
              ..add('[$label]split=2[$baseL][$patchL]')
              ..add(
                '[$patchL]crop=${src.width}:${src.height}:${src.x}:${src.y},'
                'format=rgba,'
                "geq=r='r(X,Y)':g='g(X,Y)':b='b(X,Y)':"
                "a='255*min(1,min(min(X,W-1-X),min(Y,H-1-Y))/$feather)'"
                '[$featherL]',
              )
              ..add(
                '[$baseL][$featherL]overlay=${px.x}:${px.y}:format=auto[$nextLabel]',
              );
          }
          label = nextLabel;
        }
        return label;

      case WatermarkMode.autoCornerCrop:
        final dirCrop = watermark.directionalCrop;
        if (dirCrop != null) {
          final px = WatermarkSolver.clampBoxToFrame(
            dirCrop.toPixelRect(outW, outH),
            frameWidth: outW,
            frameHeight: outH,
          );
          filters.add(
            '[$currentV]crop=${px.width}:${px.height}:${px.x}:${px.y},'
            'scale=$outW:$outH:flags=lanczos,setsar=1[vwm]',
          );
          return 'vwm';
        }
        if (watermark.edgeZoomPercent > 0.001) {
          final keepRatio = 1.0 - watermark.edgeZoomPercent.clamp(0.0, 0.25);
          final cropW = math.max(2, ((outW * keepRatio) ~/ 2) * 2);
          final cropH = math.max(2, ((outH * keepRatio) ~/ 2) * 2);
          filters.add(
            '[$currentV]crop=$cropW:$cropH:(iw-$cropW)/2:(ih-$cropH)/2,'
            'scale=$outW:$outH:flags=lanczos,setsar=1[vwm]',
          );
          return 'vwm';
        }
        return currentV;

      case WatermarkMode.edgeInpaint:
        if (watermark.boxes.isEmpty) return currentV;
        var label = currentV;
        for (var i = 0; i < watermark.boxes.length; i++) {
          final rawPx = watermark.boxes[i].rect.toPixelRect(outW, outH);
          final safePx = clampDelogoRect(rawPx, outW, outH);
          final delogoL = 'vdl$i';
          filters.add(
            '[$label]delogo=x=${safePx.x}:y=${safePx.y}:'
            'w=${safePx.width}:h=${safePx.height}[$delogoL]',
          );
          if (watermark.grainMatch) {
            final baseL = 'vgb$i';
            final patchL = 'vgp$i';
            final grainL = 'vgf$i';
            final nextL = 'vwm$i';
            filters
              ..add('[$delogoL]split=2[$baseL][$patchL]')
              ..add(
                '[$patchL]crop=${safePx.width}:${safePx.height}:'
                '${safePx.x}:${safePx.y},noise=alls=5:allf=t[$grainL]',
              )
              ..add('[$baseL][$grainL]overlay=${safePx.x}:${safePx.y}[$nextL]');
            label = nextL;
          } else {
            label = delogoL;
          }
        }
        return label;

      case WatermarkMode.privacyBlur:
        if (watermark.boxes.isEmpty) return currentV;
        var label = currentV;
        for (var i = 0; i < watermark.boxes.length; i++) {
          final px = WatermarkSolver.clampBoxToFrame(
            watermark.boxes[i].rect.toPixelRect(outW, outH),
            frameWidth: outW,
            frameHeight: outH,
          );
          final minDim = math.min(px.width, px.height);
          final lumaR = minDim >= 4
              ? math.min(10, math.max(1, (minDim ~/ 4) - 1))
              : 0;
          final chromaR = minDim >= 8 ? math.max(1, lumaR ~/ 2) : 0;
          final baseLabel = 'vbase$i';
          final patchLabel = 'vpatch$i';
          final blurLabel = 'vblur$i';
          final nextLabel = 'vwm$i';
          filters
            ..add('[$label]split=2[$baseLabel][$patchLabel]')
            ..add(
              '[$patchLabel]crop=${px.width}:${px.height}:${px.x}:${px.y},'
              'boxblur=$lumaR:2:$chromaR:2[$blurLabel]',
            )
            ..add(
              '[$baseLabel][$blurLabel]overlay=${px.x}:${px.y}[$nextLabel]',
            );
          label = nextLabel;
        }
        return label;
    }
  }

  static String _fmtSec(Duration d) {
    final safeUs = d.isNegative ? 0 : d.inMicroseconds;
    return (safeUs / 1e6).toStringAsFixed(6);
  }
}
