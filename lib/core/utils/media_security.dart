import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

/// Centralized security, input-validation, path-escaping, and archive-safety
/// utilities used across FFmpeg execution, media import, and model management.
abstract final class MediaSecurity {
  static final Random _secureRandom = _createSecureRandom();

  static Random _createSecureRandom() {
    try {
      return Random.secure();
    } catch (_) {
      return Random();
    }
  }

  /// Strict FFmpeg protocol whitelist preventing crafted media/playlists from
  /// making hidden network requests or reading exotic protocols.
  static const String protocolWhitelist = 'file,pipe';

  /// Maximum supported video width or height (8K UHD).
  static const int maxSupportedDimension = 8192;

  /// Validates basic syntax of a user-supplied file path without touching disk.
  ///
  /// Rejects empty strings, null bytes, ASCII control characters, and raw
  /// option-like flag strings starting with `-`.
  static void validateFilePathSyntax(String rawPath) {
    if (rawPath.trim().isEmpty) {
      throw const FormatException('File path cannot be empty.');
    }
    if (rawPath.contains('\x00') ||
        rawPath.contains('\r') ||
        rawPath.contains('\n')) {
      throw const FormatException(
        'File path contains illegal control characters.',
      );
    }
    for (final unit in rawPath.codeUnits) {
      if (unit < 0x20 || unit == 0x7F) {
        throw const FormatException(
          'File path contains illegal control characters.',
        );
      }
    }
    final trimmed = rawPath.trimLeft();
    if (trimmed.startsWith('-')) {
      throw const FormatException(
        'Invalid file path: flag-prefixed paths are not allowed.',
      );
    }
  }

  /// Validates that [rawPath] refers to a real, non-empty, regular local file
  /// and returns its canonical resolved path (which never starts with `-`).
  static String validateLocalInputFile(String rawPath) {
    validateFilePathSyntax(rawPath);

    final file = File(rawPath);
    if (!file.existsSync()) {
      throw FileSystemException('Selected file does not exist.', rawPath);
    }

    final type = FileSystemEntity.typeSync(rawPath);
    if (type != FileSystemEntityType.file) {
      throw FileSystemException(
        'Selected path is not a regular file.',
        rawPath,
      );
    }

    final canonicalPath = file.resolveSymbolicLinksSync();
    if (canonicalPath.trim().isEmpty || canonicalPath.startsWith('-')) {
      throw const FormatException(
        'Resolved file path is invalid or unsafe.',
      );
    }

    final length = File(canonicalPath).lengthSync();
    if (length <= 0) {
      throw FormatException(
        'File "${p.basename(canonicalPath)}" is empty (0 bytes).',
      );
    }

    return canonicalPath;
  }

  /// Escapes a filesystem path for safe inclusion inside FFmpeg filtergraph
  /// single-quoted option values such as `ass=filename='...':fontsdir='...'`.
  ///
  /// Converts Windows backslashes to forward slashes and escapes all FFmpeg
  /// filtergraph metacharacters (`:`, `'`, `;`, `,`, `[`, `]`) while rejecting
  /// control characters (`\x00`, `\r`, `\n`).
  static String escapeFfmpegFilterPath(String rawPath) {
    if (rawPath.contains('\x00') ||
        rawPath.contains('\r') ||
        rawPath.contains('\n')) {
      throw const FormatException(
        'Filter path contains illegal control characters.',
      );
    }
    return rawPath
        .replaceAll('\\', '/')
        .replaceAll(':', r'\:')
        .replaceAll("'", r"\'")
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,')
        .replaceAll('[', r'\[')
        .replaceAll(']', r'\]');
  }

  /// Ensures FFmpeg command arguments always lock down protocols to
  /// `file,pipe` and disable interactive stdin (`-nostdin`) without duplicating
  /// flags if already present.
  static List<String> ensureFfmpegSecurityArgs(List<String> arguments) {
    final result = <String>[];
    if (!arguments.contains('-nostdin')) {
      result.add('-nostdin');
    }
    if (!arguments.contains('-protocol_whitelist')) {
      result.addAll(const <String>['-protocol_whitelist', protocolWhitelist]);
    }
    result.addAll(arguments);
    return result;
  }

  /// Ensures FFprobe arguments always restrict protocols to `file,pipe`.
  static List<String> ensureFfprobeSecurityArgs(List<String> arguments) {
    if (arguments.contains('-protocol_whitelist')) {
      return List<String>.of(arguments);
    }
    return <String>['-protocol_whitelist', protocolWhitelist, ...arguments];
  }

  /// Generates a strictly alphanumeric temporary filename (e.g.
  /// `cap_a1b2c3d4e5f60708.ass`) so raw user filenames never reach FFmpeg
  /// filtergraph strings.
  static String generateSafeTempFileName({
    required String prefix,
    required String extension,
  }) {
    final safePrefix = prefix.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '');
    final safeExt = extension.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final hex = List<String>.generate(
      16,
      (_) => _secureRandom.nextInt(16).toRadixString(16),
    ).join();
    final pfx = safePrefix.isEmpty ? 'tmp' : safePrefix;
    return safeExt.isEmpty ? '${pfx}_$hex' : '${pfx}_$hex.$safeExt';
  }

  /// Validates an archive entry path against Zip-Slip / path traversal.
  ///
  /// Returns the verified canonical destination path inside [destinationDir],
  /// or `null` if the entry escapes [destinationDir] or uses forbidden syntax.
  static String? validateArchiveEntryPath({
    required String destinationDir,
    required String entryName,
  }) {
    if (entryName.isEmpty ||
        entryName.contains('\x00') ||
        entryName.contains('\r') ||
        entryName.contains('\n')) {
      return null;
    }

    // Reject Windows drive letters or colon-prefixed alternate data streams.
    if (entryName.contains(':')) {
      return null;
    }

    // Normalize both POSIX and Windows separators.
    final normalized = entryName.replaceAll('\\', '/');
    if (normalized.startsWith('/')) {
      return null;
    }

    final segments = normalized.split('/');
    for (final seg in segments) {
      if (seg == '..') {
        return null;
      }
    }

    final canonicalDest = p.canonicalize(destinationDir);
    final candidate = p.canonicalize(p.join(canonicalDest, normalized));
    if (candidate == canonicalDest) {
      return null;
    }
    if (!p.isWithin(canonicalDest, candidate)) {
      return null;
    }
    return candidate;
  }

  /// Enforces HTTPS-only network URLs with a non-empty host.
  static Uri validateHttpsUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'https' || uri.host.isEmpty) {
      throw FormatException('Only HTTPS URLs are permitted: $rawUrl');
    }
    return uri;
  }

  /// Produces a clean user-facing error message without raw Dart exception
  /// type prefixes.
  static String formatUserError(Object error) {
    final raw = '$error'.trim();
    const prefixes = <String>[
      'Bad state: ',
      'FormatException: ',
      'Invalid argument(s): ',
      'Exception: ',
    ];
    for (final prefix in prefixes) {
      if (raw.startsWith(prefix)) {
        return raw.substring(prefix.length).trim();
      }
    }
    return raw;
  }
}
