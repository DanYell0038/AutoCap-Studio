import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

/// Runtime capability report produced by probing the active FFmpeg backend.
@immutable
class MediaCapabilities {
  const MediaCapabilities({
    required this.backendName,
    required this.ffmpegVersion,
    required this.isGpl,
    required this.bundleType,
    required this.hasLibx264,
    required this.hasLibass,
    required this.hasDelogo,
    required this.hasBoxblur,
    required this.availableHardwareEncoders,
    required this.usingFallbackExe,
    this.warningMessage,
  });

  const MediaCapabilities.uninitialized()
    : backendName = 'Uninitialized',
      ffmpegVersion = '',
      isGpl = false,
      bundleType = '',
      hasLibx264 = false,
      hasLibass = false,
      hasDelogo = false,
      hasBoxblur = false,
      availableHardwareEncoders = const [],
      usingFallbackExe = false,
      warningMessage = null;

  final String backendName;
  final String ffmpegVersion;
  final bool isGpl;
  final String bundleType;
  final bool hasLibx264;
  final bool hasLibass;
  final bool hasDelogo;
  final bool hasBoxblur;
  final List<String> availableHardwareEncoders;
  final bool usingFallbackExe;
  final String? warningMessage;

  bool get hasAllRequiredCapabilities =>
      hasLibx264 && hasLibass && hasDelogo && hasBoxblur;

  List<String> get missingRequired {
    return <String>[
      if (!hasLibx264) 'libx264',
      if (!hasLibass) 'libass',
      if (!hasDelogo) 'delogo',
      if (!hasBoxblur) 'boxblur',
    ];
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MediaCapabilities &&
        other.backendName == backendName &&
        other.ffmpegVersion == ffmpegVersion &&
        other.isGpl == isGpl &&
        other.bundleType == bundleType &&
        other.hasLibx264 == hasLibx264 &&
        other.hasLibass == hasLibass &&
        other.hasDelogo == hasDelogo &&
        other.hasBoxblur == hasBoxblur &&
        const ListEquality<String>().equals(
          other.availableHardwareEncoders,
          availableHardwareEncoders,
        ) &&
        other.usingFallbackExe == usingFallbackExe &&
        other.warningMessage == warningMessage;
  }

  @override
  int get hashCode => Object.hash(
    backendName,
    ffmpegVersion,
    isGpl,
    bundleType,
    hasLibx264,
    hasLibass,
    hasDelogo,
    hasBoxblur,
    const ListEquality<String>().hash(availableHardwareEncoders),
    usingFallbackExe,
    warningMessage,
  );
}
