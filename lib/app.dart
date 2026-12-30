import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'core/theme/app_theme.dart';
import 'features/media_engine/data/external_ffmpeg_exe_engine.dart';
import 'features/media_engine/data/ffmpeg_kit_extended_engine.dart';
import 'features/project/presentation/studio_shell.dart';

/// Root widget for AutoCap Studio.
///
/// Registers an [AppLifecycleListener] to guarantee that any running FFmpeg
/// processes or FFI sessions are cleanly terminated when the app exits so
/// orphaned `ffmpeg.exe` zombies never hang in the background.
class AutoCapApp extends StatefulWidget {
  const AutoCapApp({super.key});

  @override
  State<AutoCapApp> createState() => _AutoCapAppState();
}

class _AutoCapAppState extends State<AutoCapApp> {
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onDetach: _terminateBackgroundMediaJobs,
      onExitRequested: () async {
        _terminateBackgroundMediaJobs();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _terminateBackgroundMediaJobs();
    super.dispose();
  }

  void _terminateBackgroundMediaJobs() {
    ExternalFfmpegExeEngine.killAllActiveProcesses();
    FfmpegKitExtendedEngine.cancelAllActiveSessions();
  }

  @override
  Widget build(BuildContext context) {
    final theme = buildStudioTheme();
    return MaterialApp(
      title: 'AutoCap Studio',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      home: const StudioShell(),
    );
  }
}
