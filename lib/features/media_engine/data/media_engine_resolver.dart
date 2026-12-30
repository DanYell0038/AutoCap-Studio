import 'dart:io';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart';
import 'package:flutter/foundation.dart';

import '../domain/media_capabilities.dart';
import '../domain/media_engine.dart';
import 'external_ffmpeg_exe_engine.dart';
import 'ffmpeg_kit_extended_engine.dart';

/// Result of resolving the active [MediaEngine] and probing its capabilities.
@immutable
class ResolvedMediaEngine {
  const ResolvedMediaEngine({required this.engine, required this.capabilities});

  final MediaEngine engine;
  final MediaCapabilities capabilities;
}

/// Initializes `FFmpegKitExtended` and verifies `libx264`, `libass`, `delogo`,
/// and `boxblur` at startup, automatically falling back to `ffmpeg.exe` on
/// Windows if any required capability is missing.
abstract final class MediaEngineResolver {
  static Future<ResolvedMediaEngine> resolve() async {
    FfmpegKitExtendedEngine? ffiEngine;
    MediaCapabilities? ffiCaps;
    Object? ffiError;

    try {
      await FFmpegKitExtended.initialize();
      ffiEngine = FfmpegKitExtendedEngine();
      ffiCaps = await ffiEngine.detectCapabilities();
      if (ffiCaps.hasAllRequiredCapabilities) {
        return ResolvedMediaEngine(engine: ffiEngine, capabilities: ffiCaps);
      }
    } catch (error) {
      ffiError = error;
    }

    // Windows automatic fallback when FFI init failed or a required filter/encoder
    // (such as libass or libx264) is missing from the FFI binary.
    if (Platform.isWindows) {
      final external = await ExternalFfmpegExeEngine.discoverOnWindows();
      if (external != null) {
        final extCaps = await external.detectCapabilities();
        final warning = extCaps.hasAllRequiredCapabilities
            ? null
            : 'External ffmpeg.exe missing: ${extCaps.missingRequired.join(', ')}';
        return ResolvedMediaEngine(
          engine: external,
          capabilities: MediaCapabilities(
            backendName: extCaps.backendName,
            ffmpegVersion: extCaps.ffmpegVersion,
            isGpl: extCaps.isGpl,
            bundleType: extCaps.bundleType,
            hasLibx264: extCaps.hasLibx264,
            hasLibass: extCaps.hasLibass,
            hasDelogo: extCaps.hasDelogo,
            hasBoxblur: extCaps.hasBoxblur,
            availableHardwareEncoders: extCaps.availableHardwareEncoders,
            usingFallbackExe: true,
            warningMessage: warning,
          ),
        );
      }
    }

    if (ffiEngine != null && ffiCaps != null) {
      final missing = ffiCaps.missingRequired.join(', ');
      return ResolvedMediaEngine(
        engine: ffiEngine,
        capabilities: MediaCapabilities(
          backendName: ffiCaps.backendName,
          ffmpegVersion: ffiCaps.ffmpegVersion,
          isGpl: ffiCaps.isGpl,
          bundleType: ffiCaps.bundleType,
          hasLibx264: ffiCaps.hasLibx264,
          hasLibass: ffiCaps.hasLibass,
          hasDelogo: ffiCaps.hasDelogo,
          hasBoxblur: ffiCaps.hasBoxblur,
          availableHardwareEncoders: ffiCaps.availableHardwareEncoders,
          usingFallbackExe: false,
          warningMessage:
              'Bundled FFmpeg is missing: $missing'
              '${Platform.isWindows ? ' (place ffmpeg.exe in app folder for automatic fallback)' : ''}.',
        ),
      );
    }

    throw StateError('Failed to initialize MediaEngine: $ffiError');
  }
}
