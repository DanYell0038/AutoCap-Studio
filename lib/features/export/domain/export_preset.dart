/// Output quality presets for single-pass video export.
enum ExportPreset {
  fast720p('Fast 720p', maxHeight: 720, maxFps: 30),
  smoothHd1080p('Smooth HD 1080p', maxHeight: 1080),
  nativeMax('Native Max / 4K');

  const ExportPreset(this.label, {this.maxHeight, this.maxFps});

  final String label;
  final int? maxHeight;
  final int? maxFps;

  /// Default preset per platform (Windows: Native Max / 4K, Android: 1080p).
  static ExportPreset platformDefault({required bool isWindows}) {
    return isWindows ? ExportPreset.nativeMax : ExportPreset.smoothHd1080p;
  }
}
