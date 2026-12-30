import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../export/presentation/export_dialog.dart';
import '../application/editor_document_controller.dart';
import '../application/playback_controller.dart';

class _TogglePlayIntent extends Intent {
  const _TogglePlayIntent();
}

class _SeekIntent extends Intent {
  const _SeekIntent(this.delta);

  final Duration delta;
}

class _UndoIntent extends Intent {
  const _UndoIntent();
}

class _RedoIntent extends Intent {
  const _RedoIntent();
}

class _ExportIntent extends Intent {
  const _ExportIntent();
}

/// Global keyboard shortcuts for the desktop studio workstation.
class StudioShortcuts extends ConsumerWidget {
  const StudioShortcuts({super.key, required this.child});

  final Widget child;

  bool _isEditingText() {
    final widget = FocusManager.instance.primaryFocus?.context?.widget;
    return widget is EditableText;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.read(playbackControllerProvider.notifier);
    final editor = ref.read(editorHistoryProvider.notifier);

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.space): _TogglePlayIntent(),
        SingleActivator(LogicalKeyboardKey.arrowLeft): _SeekIntent(
          Duration(seconds: -1),
        ),
        SingleActivator(LogicalKeyboardKey.arrowRight): _SeekIntent(
          Duration(seconds: 1),
        ),
        SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): _SeekIntent(
          Duration(seconds: -5),
        ),
        SingleActivator(LogicalKeyboardKey.arrowRight, shift: true):
            _SeekIntent(Duration(seconds: 5)),
        SingleActivator(LogicalKeyboardKey.keyZ, control: true): _UndoIntent(),
        SingleActivator(LogicalKeyboardKey.keyY, control: true): _RedoIntent(),
        SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true):
            _RedoIntent(),
        SingleActivator(LogicalKeyboardKey.keyE, control: true):
            _ExportIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _TogglePlayIntent: CallbackAction<_TogglePlayIntent>(
            onInvoke: (_) {
              if (!_isEditingText()) {
                playback.togglePlay();
              }
              return null;
            },
          ),
          _SeekIntent: CallbackAction<_SeekIntent>(
            onInvoke: (intent) {
              if (!_isEditingText()) {
                playback.seekBy(intent.delta);
              }
              return null;
            },
          ),
          _UndoIntent: CallbackAction<_UndoIntent>(
            onInvoke: (_) {
              editor.undo();
              return null;
            },
          ),
          _RedoIntent: CallbackAction<_RedoIntent>(
            onInvoke: (_) {
              editor.redo();
              return null;
            },
          ),
          _ExportIntent: CallbackAction<_ExportIntent>(
            onInvoke: (_) {
              ExportDialog.show(context);
              return null;
            },
          ),
        },
        child: Focus(autofocus: true, child: child),
      ),
    );
  }
}
