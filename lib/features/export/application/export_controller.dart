import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/utils/media_security.dart';
import '../../../core/utils/temp_storage_service.dart';
import '../../captions/domain/ass_subtitle_generator.dart';
import '../../media_engine/application/media_engine_provider.dart';
import '../../media_engine/domain/ffmpeg_execution.dart';
import '../../media_engine/domain/media_capabilities.dart';
import '../../project/application/editor_document_controller.dart';
import '../../project/application/project_controller.dart';
import '../data/font_staging_service.dart';
import '../domain/ffmpeg_command_builder.dart';

enum ExportStatus { idle, running, completed, error }

@immutable
class ExportCompletedInfo {
  const ExportCompletedInfo({
    required this.outputPath,
    required this.displayLocation,
    required this.fileSizeBytes,
    required this.dimensions,
    required this.encoderUsed,
    required this.elapsed,
    required this.savedToGallery,
  });

  final String outputPath;
  final String displayLocation;
  final int fileSizeBytes;
  final ExportDimensions dimensions;
  final VideoEncoderKind encoderUsed;
  final Duration elapsed;
  final bool savedToGallery;
}

@immutable
class ExportJobState {
  const ExportJobState({
    this.status = ExportStatus.idle,
    this.progress = 0.0,
    this.elapsed = Duration.zero,
    this.stageMessage = '',
    this.activeEncoder,
    this.completedInfo,
    this.errorMessage,
    this.errorLogPath,
  });

  final ExportStatus status;
  final double progress;
  final Duration elapsed;
  final String stageMessage;
  final VideoEncoderKind? activeEncoder;
  final ExportCompletedInfo? completedInfo;
  final String? errorMessage;
  final String? errorLogPath;

  bool get isRunning => status == ExportStatus.running;

  ExportJobState copyWith({
    ExportStatus? status,
    double? progress,
    Duration? elapsed,
    String? stageMessage,
    VideoEncoderKind? activeEncoder,
    ExportCompletedInfo? completedInfo,
    bool clearCompleted = false,
    String? errorMessage,
    String? errorLogPath,
    bool clearError = false,
  }) {
    return ExportJobState(
      status: status ?? this.status,
      progress: progress ?? this.progress,
      elapsed: elapsed ?? this.elapsed,
      stageMessage: stageMessage ?? this.stageMessage,
      activeEncoder: activeEncoder ?? this.activeEncoder,
      completedInfo: clearCompleted
          ? null
          : (completedInfo ?? this.completedInfo),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      errorLogPath: clearError ? null : (errorLogPath ?? this.errorLogPath),
    );
  }
}

/// Executes single-pass FFmpeg video export with automatic runtime hardware
/// encoder fallback to `libx264 -crf 18 -preset fast`, temp font staging,
/// Android MediaStore saving via `gal`, and Windows `Videos\AutoCap Studio\`
/// saving.
class ExportController extends Notifier<ExportJobState> {
  MediaExecutionHandle? _activeHandle;
  Timer? _elapsedTimer;
  bool _cancelled = false;
  bool _busyLock = false;

  @override
  ExportJobState build() {
    ref.onDispose(() {
      _cancelled = true;
      _elapsedTimer?.cancel();
      final handle = _activeHandle;
      if (handle != null) {
        unawaited(handle.cancel());
      }
    });
    return const ExportJobState();
  }

  /// Resolves ordered encoder candidates: hardware encoders first (if reported
  /// available by the active FFmpeg backend), always ending with `libx264`.
  static List<VideoEncoderKind> resolveEncoderCandidates({
    required MediaCapabilities capabilities,
    required bool isAndroid,
    required bool isWindows,
  }) {
    final available = capabilities.availableHardwareEncoders.toSet();
    final ordered = <VideoEncoderKind>[];

    if (isAndroid && available.contains('h264_mediacodec')) {
      ordered.add(VideoEncoderKind.h264Mediacodec);
    } else if (isWindows) {
      for (final hw in const <VideoEncoderKind>[
        VideoEncoderKind.h264Nvenc,
        VideoEncoderKind.h264Qsv,
        VideoEncoderKind.h264Amf,
      ]) {
        if (available.contains(hw.ffmpegName)) {
          ordered.add(hw);
        }
      }
    }

    ordered.add(VideoEncoderKind.libx264);
    return ordered;
  }

  Future<void> startExport() async {
    if (_busyLock || state.isRunning) return;
    _busyLock = true;

    final project = ref.read(projectControllerProvider);
    if (project.clips.isEmpty) {
      _busyLock = false;
      state = const ExportJobState(
        status: ExportStatus.error,
        errorMessage: 'Import at least one video clip before exporting.',
      );
      return;
    }

    final engine = ref.read(mediaEngineProvider);
    if (engine == null) {
      _busyLock = false;
      state = const ExportJobState(
        status: ExportStatus.error,
        errorMessage: 'MediaEngine is not initialized.',
      );
      return;
    }

    final capabilities = ref.read(mediaCapabilitiesProvider);
    final doc = ref.read(editorDocumentProvider);
    final syncedCues = ref.read(syncedCuesProvider);

    _cancelled = false;
    final stopwatch = Stopwatch()..start();
    _elapsedTimer?.cancel();
    _elapsedTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (state.isRunning) {
        state = state.copyWith(elapsed: stopwatch.elapsed);
      }
    });

    state = const ExportJobState(
      status: ExportStatus.running,
      progress: 0.02,
      stageMessage: 'Preparing single-pass export…',
    );

    String? tempAssPath;
    String? tempMp4Path;

    try {
      final tempDir = await getTemporaryDirectory();
      final workDir = Directory(p.join(tempDir.path, 'autocap_export'));
      if (!workDir.existsSync()) {
        await workDir.create(recursive: true);
      }

      // Check available disk space before starting export.
      await TempStorageService.ensureSufficientDiskSpace(
        directoryPath: workDir.path,
      );
      if (Platform.isWindows) {
        final videosDir = await _resolveWindowsExportDir();
        await TempStorageService.ensureSufficientDiskSpace(
          directoryPath: videosDir.path,
        );
      }

      // Validate every input clip and optional music file before spawning FFmpeg.
      final validatedClips = project.clips
          .map(
            (c) =>
                c.copyWith(path: MediaSecurity.validateLocalInputFile(c.path)),
          )
          .toList(growable: false);
      final validatedMusic = project.music?.copyWith(
        path: MediaSecurity.validateLocalInputFile(project.music!.path),
      );
      final safeProject = project.copyWith(
        clips: validatedClips,
        music: validatedMusic,
      );

      final primary = safeProject.clips.first;
      final dims = FfmpegCommandBuilder.resolveOutputDimensions(
        sourceWidth: primary.width,
        sourceHeight: primary.height,
        preset: safeProject.exportPreset,
      );

      // Probe per-clip audio presence and source FPS cleanly.
      final clipHasAudio = <bool>[];
      var targetFps = 30.0;
      for (var i = 0; i < safeProject.clips.length; i++) {
        if (_cancelled) {
          _resetIdle();
          return;
        }
        try {
          final info = await engine.probe(safeProject.clips[i].path);
          clipHasAudio.add(info.hasAudio);
          if (i == 0 && info.fps > 1.0 && info.fps <= 120.0) {
            targetFps = info.fps;
          }
        } catch (_) {
          clipHasAudio.add(safeProject.clips[i].hasAudio);
        }
      }

      if (_cancelled) {
        _resetIdle();
        return;
      }

      // Stage bundled fonts and generate strictly alphanumeric .ASS filename
      // inside private temp dir so raw user paths never enter filtergraphs.
      String? fontsDir;
      if (syncedCues.isNotEmpty) {
        state = state.copyWith(
          progress: 0.05,
          stageMessage: 'Staging caption fonts and generating .ASS…',
        );
        fontsDir = await FontStagingService.ensureStagedFontsDir();
        final assContent = AssSubtitleGenerator.generate(
          cues: syncedCues,
          settings: doc.captions.settings,
          videoWidth: dims.width,
          videoHeight: dims.height,
        );
        tempAssPath = p.join(
          workDir.path,
          MediaSecurity.generateSafeTempFileName(
            prefix: 'cap',
            extension: 'ass',
          ),
        );
        await File(tempAssPath).writeAsString(assContent, flush: true);
      }

      final candidates = resolveEncoderCandidates(
        capabilities: capabilities,
        isAndroid: Platform.isAndroid,
        isWindows: Platform.isWindows,
      );

      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final friendlyFileName =
          '${_sanitizeFileName(safeProject.name)}_$timestamp.mp4';
      tempMp4Path = p.join(
        workDir.path,
        MediaSecurity.generateSafeTempFileName(prefix: 'exp', extension: 'mp4'),
      );

      MediaExecutionResult? lastFailure;
      VideoEncoderKind? succeededEncoder;

      for (final encoder in candidates) {
        if (_cancelled) {
          _resetIdle();
          return;
        }

        // Remove any partial file from a previous failed hardware attempt.
        final outFile = File(tempMp4Path);
        if (outFile.existsSync()) {
          await outFile.delete();
        }

        state = state.copyWith(
          activeEncoder: encoder,
          progress: 0.08,
          stageMessage: encoder.isHardware
              ? 'Encoding with ${encoder.label}…'
              : 'Encoding high-quality H.264 (libx264)…',
        );

        final args = FfmpegCommandBuilder.buildExportArgs(
          project: safeProject,
          watermark: doc.watermark,
          outputPath: tempMp4Path,
          encoder: encoder,
          clipHasAudio: clipHasAudio,
          assFilePath: tempAssPath,
          fontsDirPath: fontsDir,
          targetFps: targetFps,
        );

        final handle = engine.executeFfmpeg(
          args,
          expectedDuration: safeProject.outputDuration,
          onProgress: (prog) {
            if (_cancelled) return;
            state = state.copyWith(
              progress: (0.08 + prog.fraction * 0.87).clamp(0.08, 0.95),
              elapsed: stopwatch.elapsed,
            );
          },
        );
        _activeHandle = handle;
        if (_cancelled) {
          await handle.cancel();
        }

        final result = await handle.done;
        _activeHandle = null;

        if (_cancelled || result.cancelled) {
          await _deleteQuietly(tempMp4Path);
          _resetIdle();
          return;
        }

        final producedValidFile =
            result.success && outFile.existsSync() && outFile.lengthSync() > 0;

        if (producedValidFile) {
          succeededEncoder = encoder;
          break;
        }

        // Silent fallback from failing hardware encoder to next candidate
        // (ultimately libx264 -crf 18 -preset fast).
        lastFailure = result;
        await _deleteQuietly(tempMp4Path);
      }

      if (succeededEncoder == null) {
        state = ExportJobState(
          status: ExportStatus.error,
          elapsed: stopwatch.elapsed,
          errorMessage:
              'Export failed (exit ${lastFailure?.exitCode ?? -1}). '
              'Check the FFmpeg log for details.',
          errorLogPath: lastFailure?.logFilePath,
        );
        return;
      }

      // Save output to platform-native location.
      state = state.copyWith(
        progress: 0.97,
        stageMessage: Platform.isAndroid
            ? 'Saving to Android Gallery…'
            : 'Saving to Videos\\AutoCap Studio…',
      );

      String finalPath;
      String displayLocation;
      var savedToGallery = false;

      if (Platform.isWindows) {
        final videosDir = await _resolveWindowsExportDir();
        finalPath = p.join(videosDir.path, friendlyFileName);
        await _moveOrCopyFile(tempMp4Path, finalPath);
        tempMp4Path = null; // Already moved to final destination.
        displayLocation = finalPath;
      } else if (Platform.isAndroid) {
        await Gal.putVideo(tempMp4Path, album: 'AutoCap Studio');
        savedToGallery = true;
        finalPath = tempMp4Path;
        tempMp4Path = null; // Keep temp copy so Share works immediately.
        displayLocation = 'Gallery / AutoCap Studio ($friendlyFileName)';
      } else {
        finalPath = tempMp4Path;
        tempMp4Path = null;
        displayLocation = finalPath;
      }

      final fileSize = File(finalPath).existsSync()
          ? File(finalPath).lengthSync()
          : 0;

      stopwatch.stop();
      _elapsedTimer?.cancel();

      state = ExportJobState(
        status: ExportStatus.completed,
        progress: 1.0,
        elapsed: stopwatch.elapsed,
        stageMessage: 'Export complete',
        activeEncoder: succeededEncoder,
        completedInfo: ExportCompletedInfo(
          outputPath: finalPath,
          displayLocation: displayLocation,
          fileSizeBytes: fileSize,
          dimensions: dims,
          encoderUsed: succeededEncoder,
          elapsed: stopwatch.elapsed,
          savedToGallery: savedToGallery,
        ),
      );
    } catch (error) {
      stopwatch.stop();
      _elapsedTimer?.cancel();
      if (_cancelled) {
        await _deleteQuietly(tempMp4Path);
        _resetIdle();
      } else {
        await _deleteQuietly(tempMp4Path);
        state = ExportJobState(
          status: ExportStatus.error,
          elapsed: stopwatch.elapsed,
          errorMessage: MediaSecurity.formatUserError(error),
        );
      }
    } finally {
      _activeHandle = null;
      _elapsedTimer?.cancel();
      _busyLock = false;
      await _deleteQuietly(tempAssPath);
    }
  }

  Future<void> cancelExport() async {
    _cancelled = true;
    final handle = _activeHandle;
    if (handle != null) {
      await handle.cancel();
    }
    _resetIdle();
  }

  void reset() {
    if (state.isRunning) return;
    _resetIdle();
  }

  /// Opens the exported file's folder on Windows (`explorer /select`) or opens
  /// the Gallery app on Android.
  Future<void> openExportLocation(ExportCompletedInfo info) async {
    if (Platform.isWindows) {
      final canonical = MediaSecurity.validateLocalInputFile(info.outputPath);
      final windir = Platform.environment['WINDIR'];
      final explorerExe = (windir != null && windir.isNotEmpty)
          ? p.join(windir, 'explorer.exe')
          : r'C:\Windows\explorer.exe';
      await Process.run(
        explorerExe,
        <String>['/select,$canonical'],
        // Explicit zero-shell guarantee (matches Dart default).
        // ignore: avoid_redundant_argument_values
        runInShell: false,
      );
    } else if (Platform.isAndroid) {
      await Gal.open();
    }
  }

  /// Shares the exported video via the platform native share sheet.
  Future<void> shareExportedVideo(ExportCompletedInfo info) async {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(info.outputPath, mimeType: 'video/mp4')],
        text: 'Exported with AutoCap Studio',
      ),
    );
  }

  void _resetIdle() {
    _elapsedTimer?.cancel();
    state = const ExportJobState();
  }

  static Future<Directory> _resolveWindowsExportDir() async {
    final userProfile = Platform.environment['USERPROFILE'];
    final baseDir = (userProfile != null && userProfile.isNotEmpty)
        ? p.join(userProfile, 'Videos', 'AutoCap Studio')
        : p.join(
            (await getApplicationDocumentsDirectory()).path,
            'AutoCap Studio',
          );
    final dir = Directory(baseDir);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<void> _moveOrCopyFile(String source, String destination) async {
    final src = File(source);
    try {
      await src.rename(destination);
    } on FileSystemException {
      // Cross-volume move fallback.
      await src.copy(destination);
      await src.delete();
    }
  }

  static Future<void> _deleteQuietly(String? path) async {
    if (path == null) return;
    try {
      final f = File(path);
      if (f.existsSync()) {
        await f.delete();
      }
    } catch (_) {}
  }

  static String _sanitizeFileName(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\- ]'), '')
        .replaceAll(RegExp(r'\s+'), '_');
    return cleaned.isEmpty ? 'AutoCap_Export' : cleaned;
  }
}

final exportControllerProvider =
    NotifierProvider<ExportController, ExportJobState>(ExportController.new);
