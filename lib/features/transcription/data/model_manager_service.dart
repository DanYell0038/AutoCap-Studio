import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/utils/media_security.dart';
import '../domain/asr_model_manifest.dart';

/// Progress snapshot emitted while downloading, verifying, or extracting models.
class ModelDownloadProgress {
  const ModelDownloadProgress({
    required this.stage,
    required this.fraction,
    required this.downloadedBytes,
    required this.totalBytes,
  });

  final String stage;
  final double fraction;
  final int downloadedBytes;
  final int totalBytes;
}

/// Thrown when the user cancels an active model download.
class ModelDownloadCancelledException implements Exception {
  const ModelDownloadCancelledException();
}

/// Manages downloading, resuming, SHA-256 verification, off-UI-thread
/// `.tar.bz2` extraction, disk-size inspection, and deletion of offline ASR
/// model weights inside `getApplicationSupportDirectory()/models/`.
class ModelManagerService {
  http.Client? _activeClient;
  bool _cancelRequested = false;

  Future<Directory> getModelsDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'models', AsrModelManifest.bundleId));
  }

  /// Checks whether both Silero VAD and the English ASR model files are
  /// installed and valid on disk.
  Future<InstalledAsrModelPaths?> inspectInstalledModel() async {
    final dir = await getModelsDirectory();
    if (!dir.existsSync()) return null;

    final vadFile = File(p.join(dir.path, AsrModelManifest.sileroVad.fileName));
    if (!vadFile.existsSync() || vadFile.lengthSync() < 100000) {
      return null;
    }

    final resolvedAsr = _locateExtractedAsrFiles(dir);
    if (resolvedAsr == null) return null;

    final bytes = await _directorySizeBytes(dir);
    return InstalledAsrModelPaths(
      rootDir: dir.path,
      vadModelPath: vadFile.path,
      asrModelPath: resolvedAsr.$1,
      tokensPath: resolvedAsr.$2,
      diskUsageBytes: bytes,
    );
  }

  /// Returns bytes already downloaded in `.part` files (for resume UI hints).
  Future<int> partialDownloadedBytes() async {
    final dir = await getModelsDirectory();
    if (!dir.existsSync()) return 0;
    var total = 0;
    for (final artifact in AsrModelManifest.allArtifacts) {
      final partFile = File(p.join(dir.path, '${artifact.fileName}.part'));
      if (partFile.existsSync()) {
        total += partFile.lengthSync();
      }
      final finalFile = File(p.join(dir.path, artifact.fileName));
      if (finalFile.existsSync()) {
        total += finalFile.lengthSync();
      }
    }
    return total;
  }

  /// Cancels any active HTTP download cleanly while preserving `.part` files
  /// so the next attempt can resume from the last written byte.
  void cancelDownload() {
    _cancelRequested = true;
    _activeClient?.close();
    _activeClient = null;
  }

  /// Downloads, verifies SHA-256, and extracts all required offline models.
  Future<InstalledAsrModelPaths> downloadAndInstall({
    required void Function(ModelDownloadProgress progress) onProgress,
  }) async {
    _cancelRequested = false;
    final dir = await getModelsDirectory();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }

    final totalBytes = AsrModelManifest.totalDownloadBytes;
    var completedBaseBytes = 0;

    // 1. Download + verify Silero VAD.
    const vadSpec = AsrModelManifest.sileroVad;
    final vadTarget = File(p.join(dir.path, vadSpec.fileName));
    var vadVerified = false;
    if (vadTarget.existsSync() &&
        vadTarget.lengthSync() == vadSpec.expectedBytes) {
      try {
        await _verifySha256OrThrow(vadTarget.path, vadSpec.sha256Hex);
        vadVerified = true;
      } catch (_) {
        vadVerified = false;
      }
    }
    if (!vadVerified) {
      await _downloadWithResume(
        spec: vadSpec,
        destinationFile: vadTarget,
        onBytes: (bytes) {
          onProgress(
            ModelDownloadProgress(
              stage: 'Downloading ${vadSpec.name}…',
              fraction: ((completedBaseBytes + bytes) / totalBytes).clamp(
                0.0,
                0.9,
              ),
              downloadedBytes: completedBaseBytes + bytes,
              totalBytes: totalBytes,
            ),
          );
        },
      );
      onProgress(
        ModelDownloadProgress(
          stage: 'Verifying ${vadSpec.name} SHA-256…',
          fraction: ((completedBaseBytes + vadSpec.expectedBytes) / totalBytes)
              .clamp(0.0, 0.92),
          downloadedBytes: completedBaseBytes + vadSpec.expectedBytes,
          totalBytes: totalBytes,
        ),
      );
      await _verifySha256OrThrow(vadTarget.path, vadSpec.sha256Hex);
    }
    completedBaseBytes += vadSpec.expectedBytes;

    // 2. Download + verify + extract English ASR model if not already extracted.
    final existingAsr = _locateExtractedAsrFiles(dir);
    if (existingAsr == null) {
      const asrSpec = AsrModelManifest.englishAsr;
      final archiveFile = File(p.join(dir.path, asrSpec.fileName));
      await _downloadWithResume(
        spec: asrSpec,
        destinationFile: archiveFile,
        onBytes: (bytes) {
          onProgress(
            ModelDownloadProgress(
              stage: 'Downloading ${asrSpec.name}…',
              fraction: ((completedBaseBytes + bytes) / totalBytes).clamp(
                0.0,
                0.9,
              ),
              downloadedBytes: completedBaseBytes + bytes,
              totalBytes: totalBytes,
            ),
          );
        },
      );

      onProgress(
        ModelDownloadProgress(
          stage: 'Verifying archive SHA-256…',
          fraction: 0.92,
          downloadedBytes: totalBytes,
          totalBytes: totalBytes,
        ),
      );
      await _verifySha256OrThrow(archiveFile.path, asrSpec.sha256Hex);

      onProgress(
        ModelDownloadProgress(
          stage: 'Extracting English model weights…',
          fraction: 0.95,
          downloadedBytes: totalBytes,
          totalBytes: totalBytes,
        ),
      );
      await _extractTarBz2InIsolate(archiveFile.path, dir.path);

      // Remove compressed archive after verified extraction to save ~100 MB.
      if (archiveFile.existsSync()) {
        await archiveFile.delete();
      }
    }

    final installed = await inspectInstalledModel();
    if (installed == null) {
      throw StateError(
        'Model files were extracted but model.onnx / tokens.txt could not be found.',
      );
    }

    onProgress(
      ModelDownloadProgress(
        stage: 'Model ready',
        fraction: 1.0,
        downloadedBytes: totalBytes,
        totalBytes: totalBytes,
      ),
    );
    return installed;
  }

  /// Removes all downloaded model files and partial downloads from disk.
  Future<void> deleteModel() async {
    cancelDownload();
    final dir = await getModelsDirectory();
    if (dir.existsSync()) {
      await dir.delete(recursive: true);
    }
  }

  Future<void> _downloadWithResume({
    required ModelArtifactSpec spec,
    required File destinationFile,
    required void Function(int bytes) onBytes,
  }) async {
    if (_cancelRequested) throw const ModelDownloadCancelledException();

    if (destinationFile.existsSync() &&
        destinationFile.lengthSync() == spec.expectedBytes) {
      onBytes(spec.expectedBytes);
      return;
    }

    final partFile = File('${destinationFile.path}.part');
    var existingBytes = partFile.existsSync() ? partFile.lengthSync() : 0;
    if (existingBytes > spec.expectedBytes) {
      await partFile.delete();
      existingBytes = 0;
    }

    final requestUri = MediaSecurity.validateHttpsUrl(spec.url);
    final client = http.Client();
    _activeClient = client;
    IOSink? sink;

    try {
      final request = http.Request('GET', requestUri);
      request.headers['User-Agent'] = 'AutoCapStudio/0.1';
      if (existingBytes > 0) {
        request.headers['Range'] = 'bytes=$existingBytes-';
      }

      final response = await client.send(request);
      if (_cancelRequested) throw const ModelDownloadCancelledException();

      if (response.statusCode == 206 && existingBytes > 0) {
        sink = partFile.openWrite(mode: FileMode.append);
      } else if (response.statusCode == 200) {
        existingBytes = 0;
        sink = partFile.openWrite();
      } else if (response.statusCode == 416 &&
          existingBytes == spec.expectedBytes) {
        // Already completely downloaded in `.part`.
        await partFile.rename(destinationFile.path);
        onBytes(spec.expectedBytes);
        return;
      } else {
        throw HttpException(
          'Failed to download ${spec.name} (HTTP ${response.statusCode})',
          uri: Uri.parse(spec.url),
        );
      }

      var received = existingBytes;
      onBytes(received);

      await for (final chunk in response.stream) {
        if (_cancelRequested) {
          throw const ModelDownloadCancelledException();
        }
        sink.add(chunk);
        received += chunk.length;
        onBytes(received);
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (_cancelRequested) {
        throw const ModelDownloadCancelledException();
      }

      if (destinationFile.existsSync()) {
        await destinationFile.delete();
      }
      await partFile.rename(destinationFile.path);
    } on http.ClientException {
      if (_cancelRequested) {
        throw const ModelDownloadCancelledException();
      }
      rethrow;
    } finally {
      await sink?.close();
      client.close();
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
    }
  }

  static Future<void> _verifySha256OrThrow(
    String filePath,
    String expectedHex,
  ) async {
    final actualHex = await Isolate.run<String>(() async {
      final digest = await sha256.bind(File(filePath).openRead()).first;
      return digest.toString().toLowerCase();
    });

    if (actualHex != expectedHex.toLowerCase()) {
      final f = File(filePath);
      if (f.existsSync()) {
        await f.delete();
      }
      throw StateError(
        'Integrity check failed for ${p.basename(filePath)} '
        '(expected $expectedHex, got $actualHex).',
      );
    }
  }

  static const int _maxExtractedBytes = 512 * 1024 * 1024; // 512 MB cap
  static const int _maxExtractedFiles = 500;

  static Future<void> _extractTarBz2InIsolate(
    String archivePath,
    String destinationDir,
  ) async {
    await Isolate.run<void>(() {
      final destRoot = Directory(destinationDir);
      if (!destRoot.existsSync()) {
        destRoot.createSync(recursive: true);
      }
      final canonicalDest = p.canonicalize(destRoot.resolveSymbolicLinksSync());

      final tempTarPath = '$archivePath.tmp.tar';
      final bz2Input = InputFileStream(archivePath);
      final tarOutput = OutputFileStream(tempTarPath);
      try {
        final ok = BZip2Decoder().decodeStream(bz2Input, tarOutput);
        if (!ok) {
          throw StateError('Failed to decompress bzip2 archive.');
        }
      } finally {
        bz2Input.closeSync();
        tarOutput.closeSync();
      }

      final tarInput = InputFileStream(tempTarPath);
      try {
        final archive = TarDecoder().decodeStream(tarInput);
        var extractedFiles = 0;
        var extractedBytes = 0;

        for (final entry in archive) {
          // Reject symlinks to eliminate symlink-based Zip-Slip escapes.
          if (entry.isSymbolicLink) {
            continue;
          }

          final safeOutPath = MediaSecurity.validateArchiveEntryPath(
            destinationDir: canonicalDest,
            entryName: entry.name,
          );
          if (safeOutPath == null) {
            throw StateError(
              'Archive entry "${entry.name}" blocked by Zip-Slip protection.',
            );
          }

          if (entry.isFile) {
            extractedFiles += 1;
            extractedBytes += entry.size;
            if (extractedFiles > _maxExtractedFiles ||
                extractedBytes > _maxExtractedBytes) {
              throw StateError(
                'Model archive exceeds extraction safety limits.',
              );
            }

            final outFile = File(safeOutPath);
            outFile.parent.createSync(recursive: true);
            final fileOut = OutputFileStream(safeOutPath);
            try {
              entry.writeContent(fileOut);
            } finally {
              fileOut.closeSync();
            }
          } else {
            Directory(safeOutPath).createSync(recursive: true);
          }
        }
      } finally {
        tarInput.closeSync();
        final tmp = File(tempTarPath);
        if (tmp.existsSync()) {
          tmp.deleteSync();
        }
      }
    });
  }

  static (String, String)? _locateExtractedAsrFiles(Directory root) {
    String? modelPath;
    String? tokensPath;

    for (final entity in root.listSync(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path).toLowerCase();
      if (name == AsrModelManifest.sileroVad.fileName) continue;
      if (name == 'tokens.txt') {
        tokensPath = entity.path;
      } else if (name == 'model.int8.onnx') {
        modelPath = entity.path;
      } else if (name.endsWith('.onnx') && modelPath == null) {
        modelPath = entity.path;
      }
    }

    if (modelPath != null && tokensPath != null) {
      return (modelPath, tokensPath);
    }
    return null;
  }

  static Future<int> _directorySizeBytes(Directory dir) async {
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }
}
