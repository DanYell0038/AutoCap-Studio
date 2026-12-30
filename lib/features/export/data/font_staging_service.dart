import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Copies bundled caption fonts from `assets/fonts/` into a clean temporary
/// directory at runtime so FFmpeg's `libass` filter resolves the exact bundled
/// fonts via `fontsdir=` on both Windows and Android.
abstract final class FontStagingService {
  static const List<String> _bundledFontAssets = <String>[
    'assets/fonts/inter/Inter-Regular.ttf',
    'assets/fonts/inter/Inter-Medium.ttf',
    'assets/fonts/inter/Inter-SemiBold.ttf',
    'assets/fonts/inter/Inter-Bold.ttf',
    'assets/fonts/inter/Inter-ExtraBold.ttf',
    'assets/fonts/poppins/Poppins-Bold.ttf',
    'assets/fonts/poppins/Poppins-ExtraBold.ttf',
    'assets/fonts/poppins/Poppins-Black.ttf',
    'assets/fonts/poppins/Poppins-BlackItalic.ttf',
    'assets/fonts/anton/Anton-Regular.ttf',
  ];

  static Future<String> ensureStagedFontsDir() async {
    final tempDir = await getTemporaryDirectory();
    final fontsDir = Directory(p.join(tempDir.path, 'autocap_fonts'));
    if (!fontsDir.existsSync()) {
      await fontsDir.create(recursive: true);
    }

    for (final assetPath in _bundledFontAssets) {
      final target = File(p.join(fontsDir.path, p.basename(assetPath)));
      if (target.existsSync() && target.lengthSync() > 0) {
        continue;
      }
      final data = await rootBundle.load(assetPath);
      await target.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
    }

    return fontsDir.path;
  }
}
