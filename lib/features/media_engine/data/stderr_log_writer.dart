import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persists full FFmpeg command + stderr logs on execution failure.
abstract final class StderrLogWriter {
  static Future<String?> writeFailureLog({
    required String backendName,
    required List<String> arguments,
    required int exitCode,
    required String stderr,
  }) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final logsDir = Directory(p.join(tempDir.path, 'autocap_logs'));
      if (!logsDir.existsSync()) {
        await logsDir.create(recursive: true);
      }
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final file = File(p.join(logsDir.path, 'ffmpeg_$timestamp.log'));
      final buffer = StringBuffer()
        ..writeln('Backend: $backendName')
        ..writeln('Exit code: $exitCode')
        ..writeln('Arguments: ${arguments.join(' ')}')
        ..writeln('--- STDERR ---')
        ..writeln(stderr);
      await file.writeAsString(buffer.toString());
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
