import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';
import 'core/utils/temp_storage_service.dart';
import 'features/media_engine/application/media_engine_provider.dart';
import 'features/media_engine/data/media_engine_resolver.dart';
import 'features/project/application/playback_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  // Sweep stale temporary renders, extracted WAVs, thumbnails, and old logs.
  unawaited(TempStorageService.sweepStaleTempFiles());

  ResolvedMediaEngine? resolvedEngine;
  try {
    resolvedEngine = await MediaEngineResolver.resolve();
  } catch (error) {
    if (kDebugMode) {
      debugPrint('AutoCap Studio: MediaEngine initialization error: $error');
    }
  }

  runApp(
    ProviderScope(
      overrides: [
        mediaKitAvailableProvider.overrideWithValue(true),
        if (resolvedEngine != null)
          resolvedMediaEngineProvider.overrideWithValue(resolvedEngine),
      ],
      child: const AutoCapApp(),
    ),
  );
}
