import 'package:autocap_studio/core/utils/normalized_rect.dart';
import 'package:autocap_studio/features/export/application/export_controller.dart';
import 'package:autocap_studio/features/export/domain/export_preset.dart';
import 'package:autocap_studio/features/export/domain/ffmpeg_command_builder.dart';
import 'package:autocap_studio/features/media_engine/domain/media_capabilities.dart';
import 'package:autocap_studio/features/project/domain/music_track.dart';
import 'package:autocap_studio/features/project/domain/project.dart';
import 'package:autocap_studio/features/project/domain/video_clip.dart';
import 'package:autocap_studio/features/watermark/domain/watermark_models.dart';
import 'package:flutter_test/flutter_test.dart';

VideoClip _clip(String id, {int w = 1920, int h = 1080, int sec = 10}) {
  return VideoClip(
    id: id,
    path: 'C:\\Users\\demo\\$id.mp4',
    displayName: '$id.mp4',
    sourceDuration: Duration(seconds: sec),
    trimStart: const Duration(seconds: 1),
    trimEnd: Duration(seconds: sec - 1),
    width: w,
    height: h,
  );
}

void main() {
  group('FfmpegCommandBuilder helpers', () {
    test(
      'escapes Windows drive colons and backslashes for FFmpeg filter paths',
      () {
        const winPath = r"C:\Users\demo\AppData\Local\Temp\it's_sub.ass";
        expect(
          FfmpegCommandBuilder.escapeFilterPath(winPath),
          r"C\:/Users/demo/AppData/Local/Temp/it\'s_sub.ass",
        );
      },
    );

    test(
      'forces even dimensions across odd resolutions and 9:16 portrait presets',
      () {
        // Odd source dimensions -> floored to even
        expect(
          FfmpegCommandBuilder.resolveOutputDimensions(
            sourceWidth: 1919,
            sourceHeight: 1079,
            preset: ExportPreset.nativeMax,
          ),
          const ExportDimensions(width: 1918, height: 1078),
        );

        // 4K downscaled to 1080p
        expect(
          FfmpegCommandBuilder.resolveOutputDimensions(
            sourceWidth: 3840,
            sourceHeight: 2160,
            preset: ExportPreset.smoothHd1080p,
          ),
          const ExportDimensions(width: 1920, height: 1080),
        );

        // 9:16 portrait 1080x1920 stays crisp 1080x1920 on 1080p preset
        expect(
          FfmpegCommandBuilder.resolveOutputDimensions(
            sourceWidth: 1080,
            sourceHeight: 1920,
            preset: ExportPreset.smoothHd1080p,
          ),
          const ExportDimensions(width: 1080, height: 1920),
        );

        // 9:16 portrait downscaled to 720p -> 720x1280
        expect(
          FfmpegCommandBuilder.resolveOutputDimensions(
            sourceWidth: 1080,
            sourceHeight: 1920,
            preset: ExportPreset.fast720p,
          ),
          const ExportDimensions(width: 720, height: 1280),
        );
      },
    );

    test('strictly clamps delogo boxes inside [1, W-2] and [1, H-2] to avoid edge crashes', () {
      // Box touching top-left (0, 0)
      final tl = FfmpegCommandBuilder.clampDelogoRect(
        const PixelRect(x: 0, y: 0, width: 100, height: 50),
        1920,
        1080,
      );
      expect(tl.x, 1);
      expect(tl.y, 1);
      expect(tl.right, lessThanOrEqualTo(1919));
      expect(tl.bottom, lessThanOrEqualTo(1079));

      // Box touching bottom-right corner (full frame edge)
      final br = FfmpegCommandBuilder.clampDelogoRect(
        const PixelRect(x: 1800, y: 1000, width: 200, height: 100),
        1920,
        1080,
      );
      expect(br.x, greaterThanOrEqualTo(1));
      expect(br.y, greaterThanOrEqualTo(1));
      expect(br.right, lessThanOrEqualTo(1919));
      expect(br.bottom, lessThanOrEqualTo(1079));
      expect(br.width, greaterThanOrEqualTo(2));
      expect(br.height, greaterThanOrEqualTo(2));
    });

    test('chains atempo safely for standard and extreme speeds', () {
      expect(FfmpegCommandBuilder.chainAtempoFilters(1.0), isEmpty);
      expect(FfmpegCommandBuilder.chainAtempoFilters(1.2), 'atempo=1.2000');
      expect(
        FfmpegCommandBuilder.chainAtempoFilters(2.5),
        'atempo=2.0,atempo=1.2500',
      );
      expect(
        FfmpegCommandBuilder.chainAtempoFilters(0.25),
        'atempo=0.5,atempo=0.5000',
      );
    });
  });

  group('FfmpegCommandBuilder single-pass graph', () {
    test('builds 1.2x multi-clip video + independent 1.0x music + delogo + ASS graph', () {
      final project = Project(
        clips: <VideoClip>[_clip('c1'), _clip('c2', w: 1280, h: 720, sec: 6)],
        music: const MusicTrack(
          path: r'C:\Music\beat.mp3',
          displayName: 'beat.mp3',
          duration: Duration(minutes: 3),
          volume: 0.65,
          startOffset: Duration(seconds: 42),
        ),
        playbackSpeed: 1.2,
        videoVolume: 0.9,
        exportPreset: ExportPreset.smoothHd1080p,
      );

      const watermark = WatermarkSettings(
        mode: WatermarkMode.edgeInpaint,
        grainMatch: false,
        boxes: <WatermarkBox>[
          WatermarkBox(
            id: 'w1',
            rect: NormalizedRect(left: 0.0, top: 0.0, width: 0.2, height: 0.1),
          ),
        ],
      );

      final args = FfmpegCommandBuilder.buildExportArgs(
        project: project,
        watermark: watermark,
        outputPath: r'C:\Users\demo\Videos\AutoCap Studio\out.mp4',
        encoder: VideoEncoderKind.libx264,
        clipHasAudio: const <bool>[true, false], // c2 is silent B-roll
        assFilePath: r'C:\Temp\captions.ass',
        fontsDirPath: r'C:\Temp\autocap_fonts',
      );

      final fcIndex = args.indexOf('-filter_complex');
      expect(fcIndex, greaterThan(0));
      final fc = args[fcIndex + 1];

      // Sample-accurate post-decode trim & atrim (no pre-input keyframe -ss)
      expect(args.contains('-ss'), isFalse);
      expect(
        fc,
        contains('trim=start=1.000000:end=9.000000,setpts=PTS-STARTPTS'),
      );
      expect(
        fc,
        contains('atrim=start=1.000000:end=9.000000,asetpts=PTS-STARTPTS'),
      );

      // Per-clip normalization & silent B-roll injection before concat
      expect(fc, contains('setsar=1'));
      expect(
        fc,
        contains('anullsrc=r=48000:cl=stereo,atrim=duration=4.000000'),
      );
      expect(fc, contains('concat=n=2:v=1:a=1[vcat][acat]'));

      // 1.2x speed ONLY on video + video audio
      expect(fc, contains('setpts=0.833333*PTS[vsped]'));
      expect(fc, contains('atempo=1.2000'));

      // Delogo clamped away from x=0, y=0
      expect(fc, contains('delogo=x=1:y=1:'));

      // ASS burn-in with escaped Windows paths
      expect(
        fc,
        contains(
          r"ass=filename='C\:/Temp/captions.ass':fontsdir='C\:/Temp/autocap_fonts'",
        ),
      );

      // Independent 1.0x background music starting at 42s mixed with amix
      expect(fc, contains('[2:a]atrim=start=42.000000,asetpts=PTS-STARTPTS'));
      expect(fc, contains('volume=0.650[amusic]'));
      expect(fc, contains('[avaudio][amusic]amix=inputs=2:duration=first'));

      // Universal playback flags + libx264 fallback preset
      final joined = args.join(' ');
      expect(joined, contains('-c:v libx264 -crf 18 -preset fast'));
      expect(joined, contains('-pix_fmt yuv420p'));
      expect(joined, contains('-movflags +faststart'));
    });

    test('supports Smart Clone, Auto Corner Crop, Grain-Matched Edge Inpaint, and Privacy Blur', () {
      final project = Project(
        clips: <VideoClip>[_clip('c1')],
        videoMuted: true,
        music: const MusicTrack(
          path: r'C:\Music\track.wav',
          displayName: 'track.wav',
          duration: Duration(minutes: 2),
          startOffset: Duration(seconds: 15),
        ),
      );

      // 1. Smart Clone (default): neighbor crop + feathered rgba geq + overlay
      final cloneArgs = FfmpegCommandBuilder.buildExportArgs(
        project: project,
        watermark: WatermarkSettings(
          boxes: <WatermarkBox>[
            WatermarkBox(
              id: 'b1',
              rect: WatermarkCorner.bottomRight.presetRect(),
            ),
          ],
        ),
        outputPath: r'C:\out_clone.mp4',
        encoder: VideoEncoderKind.libx264,
      );
      final cloneFc = cloneArgs[cloneArgs.indexOf('-filter_complex') + 1];
      expect(cloneFc, contains('format=rgba,geq='));
      expect(cloneFc, contains('overlay='));
      expect(cloneFc, isNot(contains('boxblur=')));

      // 1b. Smart Clone huge box -> graceful fallback to delogo
      final hugeArgs = FfmpegCommandBuilder.buildExportArgs(
        project: project,
        watermark: const WatermarkSettings(
          boxes: <WatermarkBox>[
            WatermarkBox(
              id: 'huge',
              rect: NormalizedRect(
                left: 0.1,
                top: 0.1,
                width: 0.8,
                height: 0.8,
              ),
            ),
          ],
        ),
        outputPath: r'C:\out_huge.mp4',
        encoder: VideoEncoderKind.libx264,
      );
      final hugeFc = hugeArgs[hugeArgs.indexOf('-filter_complex') + 1];
      expect(hugeFc, contains('delogo='));

      // 2. Privacy Blur
      final blurArgs = FfmpegCommandBuilder.buildExportArgs(
        project: project,
        watermark: WatermarkSettings(
          mode: WatermarkMode.privacyBlur,
          boxes: <WatermarkBox>[
            WatermarkBox(
              id: 'b1',
              rect: WatermarkCorner.bottomRight.presetRect(),
            ),
          ],
        ),
        outputPath: r'C:\out_blur.mp4',
        encoder: VideoEncoderKind.h264Nvenc,
      );
      final blurFc = blurArgs[blurArgs.indexOf('-filter_complex') + 1];
      expect(blurFc, contains('boxblur='));
      expect(blurFc, contains('overlay='));
      expect(blurFc, isNot(contains('amix=')));
      expect(blurFc, contains('atrim=start=15.000000:duration='));
      expect(blurArgs.join(' '), contains('-c:v h264_nvenc'));

      // 3. Auto Corner Crop (uniform edge zoom + directional corner crop)
      final zoomArgs = FfmpegCommandBuilder.buildExportArgs(
        project: project,
        watermark: const WatermarkSettings(
          mode: WatermarkMode.autoCornerCrop,
          edgeZoomPercent: 0.10,
        ),
        outputPath: r'C:\out_zoom.mp4',
        encoder: VideoEncoderKind.h264Mediacodec,
      );
      final zoomFc = zoomArgs[zoomArgs.indexOf('-filter_complex') + 1];
      expect(zoomFc, contains('crop=1728:972:(iw-1728)/2:(ih-972)/2'));
      expect(zoomFc, contains('scale=1920:1080:flags=lanczos'));
      expect(zoomArgs.join(' '), contains('-c:v h264_mediacodec'));

      final dirCropArgs = FfmpegCommandBuilder.buildExportArgs(
        project: project,
        watermark: const WatermarkSettings(
          mode: WatermarkMode.autoCornerCrop,
          directionalCrop: NormalizedRect(
            left: 0.0,
            top: 0.0,
            width: 0.88,
            height: 0.88,
          ),
        ),
        outputPath: r'C:\out_dir_crop.mp4',
        encoder: VideoEncoderKind.libx264,
      );
      final dirCropFc = dirCropArgs[dirCropArgs.indexOf('-filter_complex') + 1];
      expect(
        dirCropFc,
        contains('crop=1690:950:0:0,scale=1920:1080:flags=lanczos'),
      );

      // 4. Grain-Matched Edge Inpaint
      final grainArgs = FfmpegCommandBuilder.buildExportArgs(
        project: project,
        watermark: WatermarkSettings(
          mode: WatermarkMode.edgeInpaint,
          boxes: <WatermarkBox>[
            WatermarkBox(id: 'g1', rect: WatermarkCorner.topRight.presetRect()),
          ],
        ),
        outputPath: r'C:\out_grain.mp4',
        encoder: VideoEncoderKind.libx264,
      );
      final grainFc = grainArgs[grainArgs.indexOf('-filter_complex') + 1];
      expect(grainFc, contains('delogo='));
      expect(grainFc, contains('noise=alls=5:allf=t'));
    });

    test(
      'resolves hardware encoder candidates ending with libx264 fallback',
      () {
        const winCaps = MediaCapabilities(
          backendName: 'FFI',
          ffmpegVersion: '9.0',
          isGpl: true,
          bundleType: 'video',
          hasLibx264: true,
          hasLibass: true,
          hasDelogo: true,
          hasBoxblur: true,
          availableHardwareEncoders: <String>['h264_nvenc', 'h264_qsv'],
          usingFallbackExe: false,
        );

        expect(
          ExportController.resolveEncoderCandidates(
            capabilities: winCaps,
            isAndroid: false,
            isWindows: true,
          ),
          <VideoEncoderKind>[
            VideoEncoderKind.h264Nvenc,
            VideoEncoderKind.h264Qsv,
            VideoEncoderKind.libx264,
          ],
        );

        const androidCaps = MediaCapabilities(
          backendName: 'FFI',
          ffmpegVersion: '9.0',
          isGpl: true,
          bundleType: 'video',
          hasLibx264: true,
          hasLibass: true,
          hasDelogo: true,
          hasBoxblur: true,
          availableHardwareEncoders: <String>['h264_mediacodec'],
          usingFallbackExe: false,
        );

        expect(
          ExportController.resolveEncoderCandidates(
            capabilities: androidCaps,
            isAndroid: true,
            isWindows: false,
          ),
          <VideoEncoderKind>[
            VideoEncoderKind.h264Mediacodec,
            VideoEncoderKind.libx264,
          ],
        );
      },
    );
  });
}
