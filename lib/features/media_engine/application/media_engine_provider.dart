import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/media_engine_resolver.dart';
import '../domain/media_capabilities.dart';
import '../domain/media_engine.dart';

/// Holds the resolved [MediaEngine] and its startup capability report.
///
/// Overridden at app startup in `main.dart` after [MediaEngineResolver.resolve]
/// finishes; remains `null` in headless unit/widget tests unless overridden.
final resolvedMediaEngineProvider = Provider<ResolvedMediaEngine?>(
  (ref) => null,
);

final mediaEngineProvider = Provider<MediaEngine?>(
  (ref) => ref.watch(resolvedMediaEngineProvider)?.engine,
);

final mediaCapabilitiesProvider = Provider<MediaCapabilities>(
  (ref) =>
      ref.watch(resolvedMediaEngineProvider)?.capabilities ??
      const MediaCapabilities.uninitialized(),
);
