import 'dart:io';

import 'package:autocap_studio/core/utils/media_security.dart';
import 'package:autocap_studio/core/utils/normalized_rect.dart';
import 'package:autocap_studio/core/utils/temp_storage_service.dart';
import 'package:autocap_studio/features/captions/domain/ass_subtitle_generator.dart';
import 'package:autocap_studio/features/captions/domain/caption_models.dart';
import 'package:autocap_studio/features/captions/domain/subtitle_parser.dart';
import 'package:autocap_studio/features/export/domain/ffmpeg_command_builder.dart';
import 'package:autocap_studio/features/media_engine/data/external_ffmpeg_exe_engine.dart';
import 'package:autocap_studio/features/media_engine/data/ffprobe_parser.dart';
import 'package:autocap_studio/features/media_engine/domain/ffmpeg_execution.dart';
import 'package:autocap_studio/features/media_engine/domain/media_capabilities.dart';
import 'package:autocap_studio/features/media_engine/domain/media_engine.dart';
import 'package:autocap_studio/features/media_engine/domain/media_info.dart';
import 'package:autocap_studio/features/project/domain/project.dart';
import 'package:autocap_studio/features/project/domain/video_clip.dart';
import 'package:autocap_studio/features/transcription/data/audio_extractor_service.dart';
import 'package:autocap_studio/features/watermark/domain/watermark_models.dart';
import 'package:autocap_studio/features/watermark/domain/watermark_solver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class _FakeSilentMediaEngine implements MediaEngine {
  @override
  String get backendName => 'FakeSilentEngine';

  @override
  Future<MediaCapabilities> detectCapabilities() async =>
      const MediaCapabilities(
        backendName: 'FakeSilentEngine',
        ffmpegVersion: 'test',
        isGpl: true,
        bundleType: 'test',
        hasLibx264: true,
        hasLibass: true,
        hasDelogo: true,
        hasBoxblur: true,
        availableHardwareEncoders: <String>[],
        usingFallbackExe: false,
      );

  @override
  MediaExecutionHandle executeFfmpeg(
    List<String> arguments, {
    Duration? expectedDuration,
    void Function(MediaProgress progress)? onProgress,
    void Function(String logLine)? onLog,
  }) {
    return MediaExecutionHandle(
      done: Future<MediaExecutionResult>.value(
        const MediaExecutionResult(
          success: true,
          cancelled: false,
          exitCode: 0,
          stderr: '',
        ),
      ),
      onCancel: () async {},
    );
  }

  @override
  Future<String?> extractThumbnail(
    String videoPath, {
    required String outputPath,
    Duration position = const Duration(milliseconds: 500),
    int maxWidth = 320,
  }) async => null;

  @override
  Future<MediaInfo> probe(String path) async => const MediaInfo(
    duration: Duration(seconds: 5),
    width: 1080,
    height: 1920,
    fps: 30.0,
    rotation: 90,
    hasAudio: false,
  );
}

void main() {
  group('FFmpeg filter path escaping & injection prevention', () {
    test('escapes Windows drives, spaces, quotes, semicolons, commas, and brackets', () {
      const hostile =
          r"C:\Users\O'Connor\Temp\Mom's Clip (2026);movie=evil.mp4[v],sub.ass";
      final escaped = MediaSecurity.escapeFfmpegFilterPath(hostile);

      expect(escaped, contains(r'C\:/'));
      expect(escaped, contains(r"\'"));
      expect(escaped, contains(r'\;'));
      expect(escaped, contains(r'\,'));
      expect(escaped, contains(r'\['));
      expect(escaped, contains(r'\]'));
      expect(escaped, isNot(contains('\\C')));
      expect(
        FfmpegCommandBuilder.escapeFilterPath(hostile),
        equals(escaped),
      );
    });

    test('rejects null bytes and newlines in filter paths', () {
      expect(
        () => MediaSecurity.escapeFfmpegFilterPath('C:/temp/bad\x00.ass'),
        throwsFormatException,
      );
      expect(
        () => MediaSecurity.escapeFfmpegFilterPath('C:/temp/bad\n.ass'),
        throwsFormatException,
      );
      expect(
        () => MediaSecurity.escapeFfmpegFilterPath('C:/temp/bad\r.ass'),
        throwsFormatException,
      );
    });

    test('locks down FFmpeg & FFprobe protocol whitelist and -nostdin', () {
      final secured = MediaSecurity.ensureFfmpegSecurityArgs(<String>[
        '-y',
        '-i',
        'clip.mp4',
      ]);
      expect(secured, contains('-nostdin'));
      final wlIdx = secured.indexOf('-protocol_whitelist');
      expect(wlIdx, greaterThanOrEqualTo(0));
      expect(secured[wlIdx + 1], 'file,pipe');

      // Idempotent (does not duplicate flags)
      final securedTwice = MediaSecurity.ensureFfmpegSecurityArgs(secured);
      expect(
        securedTwice.where((a) => a == '-protocol_whitelist').length,
        1,
      );
      expect(securedTwice.where((a) => a == '-nostdin').length, 1);

      final probeArgs = MediaSecurity.ensureFfprobeSecurityArgs(<String>[
        '-v',
        'quiet',
      ]);
      expect(probeArgs[0], '-protocol_whitelist');
      expect(probeArgs[1], 'file,pipe');
    });

    test('generates strictly alphanumeric temp filenames', () {
      final assName = MediaSecurity.generateSafeTempFileName(
        prefix: 'cap',
        extension: 'ass',
      );
      expect(RegExp(r'^cap_[0-9a-f]{16}\.ass$').hasMatch(assName), isTrue);
    });
  });

  group('Input file & filename validation (flag injection + Unicode/Emoji)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('autocap_sec_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('rejects flag-prefixed, empty, null-byte, and control-char paths', () {
      expect(
        () => MediaSecurity.validateFilePathSyntax(''),
        throwsFormatException,
      );
      expect(
        () => MediaSecurity.validateFilePathSyntax('   '),
        throwsFormatException,
      );
      expect(
        () => MediaSecurity.validateFilePathSyntax('-i'),
        throwsFormatException,
      );
      expect(
        () => MediaSecurity.validateFilePathSyntax('--version'),
        throwsFormatException,
      );
      expect(
        () => MediaSecurity.validateFilePathSyntax(' -filter_complex'),
        throwsFormatException,
      );
      expect(
        () => MediaSecurity.validateFilePathSyntax('clip\x00.mp4'),
        throwsFormatException,
      );
      expect(
        () => MediaSecurity.validateFilePathSyntax('clip\n.mp4'),
        throwsFormatException,
      );
    });

    test('rejects missing, empty (0-byte), and directory inputs', () {
      final missing = p.join(tempDir.path, 'does_not_exist.mp4');
      expect(
        () => MediaSecurity.validateLocalInputFile(missing),
        throwsA(isA<FileSystemException>()),
      );

      final emptyFile = File(p.join(tempDir.path, 'empty.mp4'))
        ..writeAsBytesSync(const <int>[]);
      expect(
        () => MediaSecurity.validateLocalInputFile(emptyFile.path),
        throwsFormatException,
      );

      expect(
        () => MediaSecurity.validateLocalInputFile(tempDir.path),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('accepts Unicode, emoji, spaces, parentheses, and apostrophes in filenames', () {
      final unicodeFile = File(
        p.join(tempDir.path, "Mom's Clip (2026) 🔥.mp4"),
      )..writeAsBytesSync(<int>[0, 0, 0, 24, 102, 116, 121, 112]);

      final canonical = MediaSecurity.validateLocalInputFile(unicodeFile.path);
      expect(File(canonical).existsSync(), isTrue);
      expect(canonical.startsWith('-'), isFalse);
      expect(p.basename(canonical), "Mom's Clip (2026) 🔥.mp4");
    });

    test('discovers Windows ffmpeg.exe strictly inside app executable dir', () async {
      final fakeAppDir = Directory(p.join(tempDir.path, 'app'))..createSync();
      final fakeExe = File(p.join(fakeAppDir.path, 'autocap_studio.exe'))
        ..writeAsBytesSync(const <int>[1, 2, 3]);

      // Without ffmpeg.exe + ffprobe.exe inside app dir -> returns null (never PATH/CWD).
      final missingEngine = await ExternalFfmpegExeEngine.discoverOnWindows(
        executablePathOverride: fakeExe.path,
      );
      expect(missingEngine, isNull);

      // With ONLY ffmpeg.exe (missing ffprobe.exe) -> still returns null (never bare 'ffprobe.exe').
      final ffmpegDir = Directory(p.join(fakeAppDir.path, 'ffmpeg'))
        ..createSync();
      final ffmpegBin = File(p.join(ffmpegDir.path, 'ffmpeg.exe'))
        ..writeAsBytesSync(const <int>[1, 2, 3]);
      final partialEngine = await ExternalFfmpegExeEngine.discoverOnWindows(
        executablePathOverride: fakeExe.path,
      );
      expect(partialEngine, isNull);

      // With both ffmpeg.exe and ffprobe.exe inside app dir -> succeeds with canonical paths.
      final ffprobeBin = File(p.join(ffmpegDir.path, 'ffprobe.exe'))
        ..writeAsBytesSync(const <int>[1, 2, 3]);
      final found = await ExternalFfmpegExeEngine.discoverOnWindows(
        executablePathOverride: fakeExe.path,
      );
      expect(found, isNotNull);
      expect(p.canonicalize(found!.ffmpegPath), p.canonicalize(ffmpegBin.resolveSymbolicLinksSync()));
      expect(
        p.canonicalize(found.ffprobePath),
        p.canonicalize(ffprobeBin.resolveSymbolicLinksSync()),
      );
    });
  });

  group('ASS tag sanitization & SubtitleParser limits', () {
    test('strips override braces, null bytes, control chars, and \\N/\\h sequences', () {
      const payload =
          'Hello {\x00\\blur999\\bord999\\pos(0,0)}world\\Nline2\\hline3\r\n\x07!';
      final clean = AssSubtitleGenerator.sanitizeAssText(payload);

      expect(clean, isNot(contains('{')));
      expect(clean, isNot(contains('}')));
      expect(clean, isNot(contains(r'\N')));
      expect(clean, isNot(contains(r'\h')));
      expect(clean, isNot(contains('\x00')));
      expect(clean, isNot(contains('\x07')));
      expect(clean, isNot(contains('\r')));
      expect(clean, isNot(contains('\n')));
      expect(clean, isNot(contains('\\')));
    });

    test('prevents libass override injection in generated ASS Dialogue lines', () {
      final cues = <CaptionCue>[
        const CaptionCue(
          id: 'evil',
          words: <CaptionWord>[
            CaptionWord(
              text: r'{\blur100\bord200}Boom\N\h',
              start: Duration(milliseconds: 100),
              end: Duration(milliseconds: 900),
            ),
          ],
        ),
      ];

      final ass = AssSubtitleGenerator.generate(
        cues: cues,
        settings: const CaptionSettings(allCaps: false),
      );

      expect(ass, isNot(contains(r'\blur100')));
      expect(ass, isNot(contains(r'\bord200')));
      expect(ass, isNot(contains(r'\N')));
      expect(ass, isNot(contains(r'\h')));
    });

    test('SubtitleParser enforces 10 MB file size limit before loading', () async {
      final tempDir = Directory.systemTemp.createTempSync('autocap_sub_cap_');
      try {
        final oversized = File(p.join(tempDir.path, 'huge.srt'));
        final raf = oversized.openSync(mode: FileMode.write);
        try {
          raf.setPositionSync(SubtitleParser.maxFileSizeBytes + 1024);
          raf.writeByteSync(0x20);
        } finally {
          raf.closeSync();
        }

        await expectLater(
          () => SubtitleParser.parseFile(oversized),
          throwsA(isA<SubtitleImportException>()),
        );
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('SubtitleParser gracefully skips malformed cues and sanitizes SRT/ASS payloads', () {
      const srt = '''
1
00:00:05,000 --> 00:00:02,000
Inverted timestamp should be skipped

2
bad --> timestamp
Garbage line

3
00:00:01,000 --> 00:00:02,500
{\\blur100\\be99}Safe <b>caption</b>\\Ntext\x00

4
99:00:00,000 --> 99:00:05,000
Out of bounds (>24h) should be skipped
''';

      final srtCues = SubtitleParser.parseSrt(srt);
      expect(srtCues.length, 1);
      expect(srtCues.first.text, 'Safe caption text');
      expect(srtCues.first.start, const Duration(seconds: 1));
      expect(srtCues.first.end, const Duration(milliseconds: 2500));

      const ass = '''
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:03.00,0:00:01.00,Default,,0,0,0,,Inverted
Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\\an5\\blur50}Hello\\N{\\c&H0000FF&}World\\h!
''';

      final assCues = SubtitleParser.parseAss(ass);
      expect(assCues.length, 1);
      expect(assCues.first.text, 'Hello World !');
    });

    test('SubtitleParser enforces maximum cue count limit', () {
      final buf = StringBuffer();
      for (var i = 0; i < SubtitleParser.maxCueCount + 50; i++) {
        final startSec = i * 2;
        final endSec = startSec + 1;
        final sh = (startSec ~/ 3600).toString().padLeft(2, '0');
        final sm = ((startSec ~/ 60) % 60).toString().padLeft(2, '0');
        final ss = (startSec % 60).toString().padLeft(2, '0');
        final eh = (endSec ~/ 3600).toString().padLeft(2, '0');
        final em = ((endSec ~/ 60) % 60).toString().padLeft(2, '0');
        final es = (endSec % 60).toString().padLeft(2, '0');
        buf
          ..writeln('${i + 1}')
          ..writeln('$sh:$sm:$ss,000 --> $eh:$em:$es,000')
          ..writeln('Word$i')
          ..writeln();
      }

      final cues = SubtitleParser.parseSrt(buf.toString());
      expect(cues.length, lessThanOrEqualTo(SubtitleParser.maxCueCount));
    });
  });

  group('Smart Clone coordinate clamping, even H.264 dims & tiny blur boxes', () {
    test('clamps out-of-bounds and sub-2px boxes strictly within frame bounds', () {
      final clampedNeg = WatermarkSolver.clampBoxToFrame(
        const PixelRect(x: -50, y: -30, width: 1, height: 0),
        frameWidth: 1080,
        frameHeight: 1920,
      );
      expect(clampedNeg.x, greaterThanOrEqualTo(0));
      expect(clampedNeg.y, greaterThanOrEqualTo(0));
      expect(clampedNeg.width, greaterThanOrEqualTo(2));
      expect(clampedNeg.height, greaterThanOrEqualTo(2));
      expect(clampedNeg.right, lessThanOrEqualTo(1080));
      expect(clampedNeg.bottom, lessThanOrEqualTo(1920));

      final clampedOverflow = WatermarkSolver.clampBoxToFrame(
        const PixelRect(x: 1050, y: 1900, width: 500, height: 500),
        frameWidth: 1080,
        frameHeight: 1920,
      );
      expect(clampedOverflow.x, greaterThanOrEqualTo(0));
      expect(clampedOverflow.y, greaterThanOrEqualTo(0));
      expect(clampedOverflow.right, lessThanOrEqualTo(1080));
      expect(clampedOverflow.bottom, lessThanOrEqualTo(1920));
    });

    test('enforces even H.264 dimensions, protocol whitelist, and rotate=0 in export args', () {
      const project = Project(
        clips: <VideoClip>[
          VideoClip(
            id: 'c1',
            path: r"C:\Clips\Mom's Clip (2026) 🔥.mp4",
            displayName: "Mom's Clip (2026) 🔥.mp4",
            sourceDuration: Duration(seconds: 6),
            trimStart: Duration.zero,
            trimEnd: Duration(seconds: 6),
            width: 1081, // odd portrait width
            height: 1921, // odd portrait height
            rotation: 90,
          ),
        ],
      );

      final args = FfmpegCommandBuilder.buildExportArgs(
        project: project,
        watermark: const WatermarkSettings(
          mode: WatermarkMode.privacyBlur,
          boxes: <WatermarkBox>[
            WatermarkBox(
              id: 'tiny',
              rect: NormalizedRect(
                left: 0.99,
                top: 0.99,
                width: 0.002,
                height: 0.002,
              ),
            ),
          ],
        ),
        outputPath: r'C:\Temp\exp_0123456789abcdef.mp4',
        encoder: VideoEncoderKind.libx264,
      );

      expect(args, contains('-nostdin'));
      expect(args, contains('-protocol_whitelist'));
      expect(args, contains('file,pipe'));
      expect(args, contains('-metadata:s:v:0'));
      expect(args, contains('rotate=0'));

      final fc = args[args.indexOf('-filter_complex') + 1];
      expect(fc, contains('scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p[vout]'));
      // Tiny box (2x2) must safely clamp chroma radius to 0 so boxblur never crashes
      expect(fc, contains('boxblur=0:2:0:2'));
    });
  });

  group('Media probing validation, rotation metadata & silent videos', () {
    test('rejects NaN/negative duration and absurd >8192px resolutions', () {
      expect(
        () => FfprobeParser.parseJson(
          '{"streams":[{"codec_type":"video","width":1920,"height":1080}],'
          '"format":{"duration":"NaN"}}',
        ),
        throwsFormatException,
      );
      expect(
        () => FfprobeParser.parseJson(
          '{"streams":[{"codec_type":"video","width":1920,"height":1080}],'
          '"format":{"duration":"-3.5"}}',
        ),
        throwsFormatException,
      );
      expect(
        () => FfprobeParser.parseJson(
          '{"streams":[{"codec_type":"video","width":12000,"height":1080}],'
          '"format":{"duration":"5.0"}}',
        ),
        throwsFormatException,
      );

      expect(
        () => const MediaInfo(
          duration: Duration(seconds: 5),
          width: 0,
          height: 1080,
          fps: 30,
          rotation: 0,
          hasAudio: true,
        ).validateForVideo(),
        throwsFormatException,
      );
    });

    test('handles 90, 180, and 270 degree phone rotation metadata cleanly', () {
      final rot90 = FfprobeParser.parseJson('''
      {
        "streams": [{"codec_type": "video", "width": 1920, "height": 1080, "tags": {"rotate": "90.0"}}],
        "format": {"duration": "4.0"}
      }
      ''');
      expect(rot90.width, 1080);
      expect(rot90.height, 1920);
      expect(rot90.rotation, 90);

      final rot180 = FfprobeParser.parseJson('''
      {
        "streams": [{"codec_type": "video", "width": 1920, "height": 1080, "tags": {"rotate": "180"}}],
        "format": {"duration": "4.0"}
      }
      ''');
      expect(rot180.width, 1920);
      expect(rot180.height, 1080);
      expect(rot180.rotation, 180);

      final rot270 = FfprobeParser.parseJson('''
      {
        "streams": [{"codec_type": "video", "width": 1920, "height": 1080, "side_data_list": [{"rotation": -90}]}],
        "format": {"duration": "4.0"}
      }
      ''');
      expect(rot270.width, 1080);
      expect(rot270.height, 1920);
      expect(rot270.rotation, 270);
    });

    test('detects silent videos before transcription and throws NoAudioTrackException', () async {
      final tempDir = Directory.systemTemp.createTempSync('autocap_silent_');
      try {
        final silentClipFile = File(p.join(tempDir.path, 'silent.mp4'))
          ..writeAsBytesSync(const <int>[1, 2, 3, 4]);

        final clips = <VideoClip>[
          VideoClip(
            id: 'silent1',
            path: silentClipFile.path,
            displayName: 'silent.mp4',
            sourceDuration: const Duration(seconds: 5),
            trimStart: Duration.zero,
            trimEnd: const Duration(seconds: 5),
            width: 1080,
            height: 1920,
            hasAudio: false,
          ),
        ];

        await expectLater(
          () => AudioExtractorService.startExtract(
            engine: _FakeSilentMediaEngine(),
            clips: clips,
            tempDirOverride: tempDir,
          ),
          throwsA(
            isA<NoAudioTrackException>().having(
              (e) => e.message,
              'message',
              contains('no audio track'),
            ),
          ),
        );
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });
  });

  group('Archive Zip-Slip protection, HTTPS-only URLs & disk space check', () {
    test('blocks Zip-Slip traversal paths and allows clean nested paths', () {
      final dest = Directory.systemTemp.path;

      expect(
        MediaSecurity.validateArchiveEntryPath(
          destinationDir: dest,
          entryName: '../evil.dll',
        ),
        isNull,
      );
      expect(
        MediaSecurity.validateArchiveEntryPath(
          destinationDir: dest,
          entryName: r'sub\..\..\evil.exe',
        ),
        isNull,
      );
      expect(
        MediaSecurity.validateArchiveEntryPath(
          destinationDir: dest,
          entryName: r'C:\Windows\System32\evil.dll',
        ),
        isNull,
      );
      expect(
        MediaSecurity.validateArchiveEntryPath(
          destinationDir: dest,
          entryName: '/etc/passwd',
        ),
        isNull,
      );
      expect(
        MediaSecurity.validateArchiveEntryPath(
          destinationDir: dest,
          entryName: 'model\x00.onnx',
        ),
        isNull,
      );

      final safe = MediaSecurity.validateArchiveEntryPath(
        destinationDir: dest,
        entryName: 'sherpa-onnx/model.int8.onnx',
      );
      expect(safe, isNotNull);
      expect(p.isWithin(p.canonicalize(dest), safe!), isTrue);
    });

    test('enforces HTTPS-only URLs', () {
      expect(
        () => MediaSecurity.validateHttpsUrl('http://example.com/model.onnx'),
        throwsFormatException,
      );
      expect(
        () => MediaSecurity.validateHttpsUrl('file:///etc/passwd'),
        throwsFormatException,
      );
      final uri = MediaSecurity.validateHttpsUrl(
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx',
      );
      expect(uri.scheme, 'https');
    });

    test('queries available disk space on host platform cleanly', () async {
      final freeBytes = await TempStorageService.getAvailableDiskSpaceBytes(
        Directory.systemTemp.path,
      );
      if (Platform.isWindows) {
        expect(freeBytes, isNotNull);
        expect(freeBytes!, greaterThan(0));
      }
    });
  });
}
