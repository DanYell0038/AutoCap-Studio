import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../project/application/editor_document_controller.dart';
import '../../project/application/project_controller.dart';
import '../domain/ass_subtitle_generator.dart';
import '../domain/srt_generator.dart';

/// One-click `.SRT` and `.ASS` subtitle exporter using the current speed-synced
/// cues, styling settings, and video resolution.
class SubtitleExportService {
  SubtitleExportService(this._ref);

  final Ref _ref;

  Future<Uri?> exportSrt() async {
    final cues = _ref.read(syncedCuesProvider);
    if (cues.isEmpty) return null;

    final project = _ref.read(projectControllerProvider);
    final settings = _ref.read(editorDocumentProvider).captions.settings;
    final content = SrtGenerator.generate(cues: cues, settings: settings);
    final bytes = Uint8List.fromList(utf8.encode(content));
    final fileName = '${_sanitizeFileName(project.name)}.srt';

    return FilePicker.saveFile(
      dialogTitle: 'Export .SRT Subtitles',
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/x-subrip',
    );
  }

  Future<Uri?> exportAss() async {
    final cues = _ref.read(syncedCuesProvider);
    if (cues.isEmpty) return null;

    final project = _ref.read(projectControllerProvider);
    final settings = _ref.read(editorDocumentProvider).captions.settings;
    final videoSize = project.primaryVideoSize;
    final content = AssSubtitleGenerator.generate(
      cues: cues,
      settings: settings,
      videoWidth: videoSize?.width.round() ?? 1920,
      videoHeight: videoSize?.height.round() ?? 1080,
    );
    final bytes = Uint8List.fromList(utf8.encode(content));
    final fileName = '${_sanitizeFileName(project.name)}.ass';

    return FilePicker.saveFile(
      dialogTitle: 'Export .ASS Styled Subtitles',
      fileName: fileName,
      bytes: bytes,
      mimeType: 'text/x-ssa',
    );
  }

  static String _sanitizeFileName(String raw) {
    final cleaned = raw
        .trim()
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\- ]'), '')
        .replaceAll(RegExp(r'\s+'), '_');
    return cleaned.isEmpty ? 'autocap_captions' : cleaned;
  }
}

final subtitleExportServiceProvider = Provider<SubtitleExportService>(
  SubtitleExportService.new,
);
