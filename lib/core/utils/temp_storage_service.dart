import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Thrown when available free disk space is below the safety threshold for an
/// export or model download.
class InsufficientDiskSpaceException implements Exception {
  const InsufficientDiskSpaceException({
    required this.availableBytes,
    required this.requiredBytes,
  });

  final int availableBytes;
  final int requiredBytes;

  @override
  String toString() {
    final availMb = (availableBytes / (1024 * 1024)).toStringAsFixed(0);
    final reqMb = (requiredBytes / (1024 * 1024)).toStringAsFixed(0);
    return 'Not enough free disk space ($availMb MB available, at least $reqMb MB required).';
  }
}

typedef _GetDiskFreeSpaceExWNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint16> lpDirectoryName,
      ffi.Pointer<ffi.Uint64> lpFreeBytesAvailableToCaller,
      ffi.Pointer<ffi.Uint64> lpTotalNumberOfBytes,
      ffi.Pointer<ffi.Uint64> lpTotalNumberOfFreeBytes,
    );

typedef _GetDiskFreeSpaceExWDart =
    int Function(
      ffi.Pointer<ffi.Uint16> lpDirectoryName,
      ffi.Pointer<ffi.Uint64> lpFreeBytesAvailableToCaller,
      ffi.Pointer<ffi.Uint64> lpTotalNumberOfBytes,
      ffi.Pointer<ffi.Uint64> lpTotalNumberOfFreeBytes,
    );

typedef _LocalAllocNative =
    ffi.Pointer<ffi.Void> Function(ffi.Uint32 uFlags, ffi.IntPtr uBytes);
typedef _LocalAllocDart =
    ffi.Pointer<ffi.Void> Function(int uFlags, int uBytes);
typedef _LocalFreeNative =
    ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void> hMem);
typedef _LocalFreeDart =
    ffi.Pointer<ffi.Void> Function(ffi.Pointer<ffi.Void> hMem);

/// Manages OS-private temporary directories, stale temp file cleanup at
/// startup, and cross-platform free disk space checks prior to export.
abstract final class TempStorageService {
  static const List<String> _ephemeralSubdirs = <String>[
    'autocap_export',
    'autocap_asr',
    'autocap_thumbs',
  ];

  static const String _logsSubdir = 'autocap_logs';

  /// Minimum free disk space safety floor before starting a video export
  /// (100 MB).
  static const int minExportFreeSpaceBytes = 100 * 1024 * 1024;

  /// Sweeps stale temporary files created by prior sessions (e.g. crashed
  /// exports, orphaned WAVs, old thumbnails, and logs older than [logMaxAge]).
  ///
  /// Never deletes `autocap_fonts` so bundled caption fonts remain staged.
  static Future<void> sweepStaleTempFiles({
    Duration logMaxAge = const Duration(days: 7),
  }) async {
    try {
      final tempDir = await getTemporaryDirectory();
      for (final subdirName in _ephemeralSubdirs) {
        final dir = Directory(p.join(tempDir.path, subdirName));
        if (!dir.existsSync()) continue;
        await for (final entity in dir.list(followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {
            // Best effort: skip files currently locked by the OS.
          }
        }
      }

      final logsDir = Directory(p.join(tempDir.path, _logsSubdir));
      if (logsDir.existsSync()) {
        final cutoff = DateTime.now().subtract(logMaxAge);
        await for (final entity in logsDir.list(followLinks: false)) {
          if (entity is File) {
            try {
              final stat = await entity.stat();
              if (stat.modified.isBefore(cutoff)) {
                await entity.delete();
              }
            } catch (_) {}
          }
        }
      }
    } catch (_) {
      // Non-fatal in headless test environments without path_provider.
    }
  }

  /// Returns free bytes available to the current user on the volume containing
  /// [directoryPath], or `null` if the platform cannot report free space.
  static Future<int?> getAvailableDiskSpaceBytes(String directoryPath) async {
    try {
      if (Platform.isWindows) {
        return _windowsFreeSpaceBytes(directoryPath);
      }
      if (Platform.isAndroid || Platform.isLinux || Platform.isMacOS) {
        return await _posixFreeSpaceBytes(directoryPath);
      }
    } catch (_) {
      // Fall back to unknown rather than blocking export on non-standard hosts.
    }
    return null;
  }

  /// Verifies that the volume containing [directoryPath] has at least
  /// [requiredBytes] of free space, throwing [InsufficientDiskSpaceException]
  /// if confirmed insufficient.
  static Future<void> ensureSufficientDiskSpace({
    required String directoryPath,
    int requiredBytes = minExportFreeSpaceBytes,
  }) async {
    final available = await getAvailableDiskSpaceBytes(directoryPath);
    if (available != null && available < requiredBytes) {
      throw InsufficientDiskSpaceException(
        availableBytes: available,
        requiredBytes: requiredBytes,
      );
    }
  }

  /// Queries Win32 `GetDiskFreeSpaceExW` directly via `dart:ffi` with zero
  /// shell or subprocess invocation.
  static int? _windowsFreeSpaceBytes(String directoryPath) {
    final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
    final getDiskFreeSpace = kernel32
        .lookupFunction<_GetDiskFreeSpaceExWNative, _GetDiskFreeSpaceExWDart>(
          'GetDiskFreeSpaceExW',
        );
    final localAlloc = kernel32
        .lookupFunction<_LocalAllocNative, _LocalAllocDart>('LocalAlloc');
    final localFree = kernel32
        .lookupFunction<_LocalFreeNative, _LocalFreeDart>('LocalFree');

    // LPTR (0x0040) = LMEM_FIXED | LMEM_ZEROINIT
    const lptr = 0x0040;
    final units = directoryPath.codeUnits;
    final pathPtr = localAlloc(lptr, (units.length + 1) * 2).cast<ffi.Uint16>();
    final freeAvailPtr = localAlloc(lptr, 8).cast<ffi.Uint64>();
    final totalBytesPtr = localAlloc(lptr, 8).cast<ffi.Uint64>();
    final totalFreePtr = localAlloc(lptr, 8).cast<ffi.Uint64>();

    if (pathPtr == ffi.nullptr ||
        freeAvailPtr == ffi.nullptr ||
        totalBytesPtr == ffi.nullptr ||
        totalFreePtr == ffi.nullptr) {
      if (pathPtr != ffi.nullptr) localFree(pathPtr.cast());
      if (freeAvailPtr != ffi.nullptr) localFree(freeAvailPtr.cast());
      if (totalBytesPtr != ffi.nullptr) localFree(totalBytesPtr.cast());
      if (totalFreePtr != ffi.nullptr) localFree(totalFreePtr.cast());
      return null;
    }

    try {
      final pathView = pathPtr.asTypedList(units.length + 1);
      pathView.setRange(0, units.length, Uint16List.fromList(units));
      pathView[units.length] = 0;

      final ok = getDiskFreeSpace(
        pathPtr,
        freeAvailPtr,
        totalBytesPtr,
        totalFreePtr,
      );
      if (ok == 0) return null;
      return freeAvailPtr.value;
    } finally {
      localFree(pathPtr.cast());
      localFree(freeAvailPtr.cast());
      localFree(totalBytesPtr.cast());
      localFree(totalFreePtr.cast());
    }
  }

  static Future<int?> _posixFreeSpaceBytes(String directoryPath) async {
    final res = await Process.run(
      'df',
      <String>['-k', directoryPath],
      // Explicit zero-shell guarantee (matches Dart default).
      // ignore: avoid_redundant_argument_values
      runInShell: false,
    );
    if (res.exitCode != 0) return null;
    final lines = '${res.stdout}'
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) return null;
    final cols = lines.last.split(RegExp(r'\s+'));
    if (cols.length < 4) return null;
    final availableKb = int.tryParse(cols[3]);
    if (availableKb == null || availableKb < 0) return null;
    return availableKb * 1024;
  }
}
