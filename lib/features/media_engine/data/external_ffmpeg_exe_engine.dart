import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/utils/media_security.dart';
import '../domain/ffmpeg_execution.dart';
import '../domain/media_capabilities.dart';
import '../domain/media_engine.dart';
import '../domain/media_info.dart';
import 'ffmpeg_progress_parser.dart';
import 'ffprobe_parser.dart';
import 'stderr_log_writer.dart';

/// Windows fallback [MediaEngine] executing bundled `ffmpeg.exe` /
/// `ffprobe.exe` asynchronously off the UI isolate via [Process.start].
///
/// Security guarantees:
/// - Binaries are resolved strictly inside `File(Platform.resolvedExecutable).parent`
///   to prevent Windows CWD/PATH binary hijacking.
/// - Every process runs with `runInShell: false` and explicit `List<String>`.
/// - Every invocation enforces `-nostdin` and `-protocol_whitelist file,pipe`.
/// - All active [Process] handles are tracked and killed on cancel or app exit.
class ExternalFfmpegExeEngine implements MediaEngine {
  ExternalFfmpegExeEngine({
    required this.ffmpegPath,
    required this.ffprobePath,
  });

  final String ffmpegPath;
  final String ffprobePath;

  static final Set<Process> _activeProcesses = <Process>{};

  /// Force-kills any running external FFmpeg processes (called on app exit /
  /// window close so orphaned `ffmpeg.exe` zombies never linger).
  static void killAllActiveProcesses() {
    for (final proc in _activeProcesses.toList()) {
      try {
        proc.kill(ProcessSignal.sigkill);
      } catch (_) {
        try {
          proc.kill();
        } catch (_) {}
      }
    }
    _activeProcesses.clear();
  }

  @override
  String get backendName => 'External FFmpeg (${p.basename(ffmpegPath)})';

  static const List<String> _knownHwEncoders = <String>[
    'h264_nvenc',
    'h264_qsv',
    'h264_amf',
  ];

  /// Locates bundled `ffmpeg.exe` + `ffprobe.exe` strictly relative to the
  /// running application executable directory (`<exeDir>/ffmpeg/` or
  /// `<exeDir>/`).
  ///
  /// Never invokes bare `'ffmpeg'` / `'ffprobe'` or `where` from CWD/PATH to
  /// eliminate Windows DLL / binary hijacking vectors.
  static Future<ExternalFfmpegExeEngine?> discoverOnWindows({
    String? executablePathOverride,
  }) async {
    if (!Platform.isWindows && executablePathOverride == null) return null;

    final exeFile = File(executablePathOverride ?? Platform.resolvedExecutable);
    final appDir = exeFile.parent;
    if (!appDir.existsSync()) return null;

    final canonicalAppDir = p.canonicalize(appDir.resolveSymbolicLinksSync());
    final candidateDirs = <String>[
      p.join(canonicalAppDir, 'ffmpeg'),
      canonicalAppDir,
    ];

    for (final dir in candidateDirs) {
      final ffmpegFile = File(p.join(dir, 'ffmpeg.exe'));
      final ffprobeFile = File(p.join(dir, 'ffprobe.exe'));
      if (!ffmpegFile.existsSync() || !ffprobeFile.existsSync()) {
        continue;
      }

      final canonicalFfmpeg = p.canonicalize(
        ffmpegFile.resolveSymbolicLinksSync(),
      );
      final canonicalFfprobe = p.canonicalize(
        ffprobeFile.resolveSymbolicLinksSync(),
      );

      // Verify both resolved binaries reside strictly inside the app directory.
      if (p.isWithin(canonicalAppDir, canonicalFfmpeg) &&
          p.isWithin(canonicalAppDir, canonicalFfprobe)) {
        return ExternalFfmpegExeEngine(
          ffmpegPath: canonicalFfmpeg,
          ffprobePath: canonicalFfprobe,
        );
      }
    }

    return null;
  }

  @override
  Future<MediaCapabilities> detectCapabilities() async {
    final versionRes = await Process.run(
      ffmpegPath,
      const <String>['-nostdin', '-version'],
      // ignore: avoid_redundant_argument_values
      runInShell: false,
    );
    final filtersRes = await Process.run(
      ffmpegPath,
      const <String>['-nostdin', '-hide_banner', '-filters'],
      // ignore: avoid_redundant_argument_values
      runInShell: false,
    );
    final encodersRes = await Process.run(
      ffmpegPath,
      const <String>['-nostdin', '-hide_banner', '-encoders'],
      // ignore: avoid_redundant_argument_values
      runInShell: false,
    );

    final versionText = '${versionRes.stdout}';
    final filtersText = '${filtersRes.stdout}';
    final encodersText = '${encodersRes.stdout}';

    final versionLine = versionText
        .split(RegExp(r'\r?\n'))
        .firstWhere((l) => l.trim().isNotEmpty, orElse: () => 'unknown');
    final isGpl = versionText.contains('--enable-gpl');

    final hasLibx264 = RegExp(r'\blibx264\b').hasMatch(encodersText);
    final hasLibass =
        RegExp(r'\bass\b').hasMatch(filtersText) ||
        RegExp(r'\bsubtitles\b').hasMatch(filtersText);
    final hasDelogo = RegExp(r'\bdelogo\b').hasMatch(filtersText);
    final hasBoxblur = RegExp(r'\bboxblur\b').hasMatch(filtersText);
    final hwEncoders = _knownHwEncoders
        .where((e) => RegExp('\\b$e\\b').hasMatch(encodersText))
        .toList(growable: false);

    return MediaCapabilities(
      backendName: backendName,
      ffmpegVersion: versionLine,
      isGpl: isGpl,
      bundleType: 'external-exe',
      hasLibx264: hasLibx264,
      hasLibass: hasLibass,
      hasDelogo: hasDelogo,
      hasBoxblur: hasBoxblur,
      availableHardwareEncoders: hwEncoders,
      usingFallbackExe: true,
    );
  }

  @override
  MediaExecutionHandle executeFfmpeg(
    List<String> arguments, {
    Duration? expectedDuration,
    void Function(MediaProgress progress)? onProgress,
    void Function(String logLine)? onLog,
  }) {
    final hardenedArgs = MediaSecurity.ensureFfmpegSecurityArgs(arguments);
    Process? activeProcess;
    var cancelled = false;

    final done = () async {
      final stdoutBuffer = StringBuffer();
      final stderrBuffer = StringBuffer();

      try {
        final process = await Process.start(
          ffmpegPath,
          hardenedArgs,
          // ignore: avoid_redundant_argument_values
          runInShell: false,
        );
        activeProcess = process;
        _activeProcesses.add(process);
        if (cancelled) {
          process.kill();
        }

        final stdoutSub = process.stdout
            .transform(utf8.decoder)
            .listen(stdoutBuffer.write);
        final stderrSub = process.stderr
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen((line) {
              stderrBuffer.writeln(line);
              onLog?.call(line);
              if (onProgress != null) {
                final parsed = FfmpegProgressParser.parseLine(
                  line,
                  expectedDuration: expectedDuration,
                );
                if (parsed != null) {
                  onProgress(parsed);
                }
              }
            });

        final exitCode = await process.exitCode;
        await Future.wait<void>(<Future<void>>[
          stdoutSub.cancel(),
          stderrSub.cancel(),
        ]);

        final success = !cancelled && exitCode == 0;
        String? logFilePath;
        if (!success && !cancelled) {
          logFilePath = await StderrLogWriter.writeFailureLog(
            backendName: backendName,
            arguments: hardenedArgs,
            exitCode: exitCode,
            stderr: stderrBuffer.toString(),
          );
        }

        return MediaExecutionResult(
          success: success,
          cancelled: cancelled,
          exitCode: exitCode,
          stdout: stdoutBuffer.toString(),
          stderr: stderrBuffer.toString(),
          logFilePath: logFilePath,
        );
      } catch (error) {
        final msg = '$error';
        final logPath = await StderrLogWriter.writeFailureLog(
          backendName: backendName,
          arguments: hardenedArgs,
          exitCode: -1,
          stderr: msg,
        );
        return MediaExecutionResult(
          success: false,
          cancelled: cancelled,
          exitCode: -1,
          stderr: msg,
          logFilePath: logPath,
        );
      } finally {
        if (activeProcess != null) {
          _activeProcesses.remove(activeProcess);
          activeProcess = null;
        }
      }
    }();

    return MediaExecutionHandle(
      done: done,
      onCancel: () async {
        cancelled = true;
        final proc = activeProcess;
        if (proc != null) {
          proc.kill();
          _activeProcesses.remove(proc);
        }
      },
    );
  }

  @override
  Future<MediaInfo> probe(String path) async {
    final canonicalPath = MediaSecurity.validateLocalInputFile(path);
    final args = MediaSecurity.ensureFfprobeSecurityArgs(<String>[
      '-v',
      'quiet',
      '-print_format',
      'json',
      '-show_format',
      '-show_streams',
      '-i',
      canonicalPath,
    ]);
    final result = await Process.run(
      ffprobePath,
      args,
      // ignore: avoid_redundant_argument_values
      runInShell: false,
    );
    if (result.exitCode != 0) {
      throw ProcessException(
        p.basename(ffprobePath),
        <String>[p.basename(canonicalPath)],
        '${result.stderr}',
        result.exitCode,
      );
    }
    return FfprobeParser.parseJson('${result.stdout}');
  }

  @override
  Future<String?> extractThumbnail(
    String videoPath, {
    required String outputPath,
    Duration position = const Duration(milliseconds: 500),
    int maxWidth = 320,
  }) async {
    final canonicalVideo = MediaSecurity.validateLocalInputFile(videoPath);
    final safeWidth = maxWidth.clamp(16, 1920);
    final seekSeconds = (position.inMilliseconds / 1000.0).toStringAsFixed(3);
    final handle = executeFfmpeg(<String>[
      '-y',
      '-ss',
      seekSeconds,
      '-i',
      canonicalVideo,
      '-frames:v',
      '1',
      '-vf',
      'scale=$safeWidth:-2:force_original_aspect_ratio=decrease',
      '-q:v',
      '4',
      outputPath,
    ]);
    final result = await handle.done;
    if (result.success && File(outputPath).existsSync()) {
      return outputPath;
    }
    if (position > Duration.zero) {
      final retry = executeFfmpeg(<String>[
        '-y',
        '-ss',
        '0',
        '-i',
        canonicalVideo,
        '-frames:v',
        '1',
        '-vf',
        'scale=$safeWidth:-2:force_original_aspect_ratio=decrease',
        '-q:v',
        '4',
        outputPath,
      ]);
      final retryResult = await retry.done;
      if (retryResult.success && File(outputPath).existsSync()) {
        return outputPath;
      }
    }
    return null;
  }
}
