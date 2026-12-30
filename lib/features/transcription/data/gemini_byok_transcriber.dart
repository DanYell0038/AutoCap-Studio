import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../../core/utils/media_security.dart';
import '../../captions/domain/caption_models.dart';

/// Optional Cloud BYOK speech-to-text backend using the user's own Gemini API
/// key stored securely in `flutter_secure_storage`.
class GeminiByokTranscriber {
  static const String defaultModelId = 'gemini-2.5-flash';
  static const int _inlineBytesLimit =
      18 * 1024 * 1024; // 18 MB safe inline cap

  http.Client? _activeClient;

  void cancel() {
    _activeClient?.close();
    _activeClient = null;
  }

  /// Transcribes a 16 kHz mono WAV file (trimmed video clips only, 1.0x) into
  /// word-level timestamps using Gemini structured JSON output.
  Future<List<CaptionWord>> transcribeWav({
    required String wavPath,
    required String apiKey,
    required String modelId,
    void Function(double progress, String status)? onProgress,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw StateError('Please add your Gemini API key in Settings first.');
    }
    final safeModel = modelId.trim().isEmpty ? defaultModelId : modelId.trim();

    final file = File(wavPath);
    if (!file.existsSync()) {
      throw StateError('Extracted audio file not found.');
    }

    final fileBytes = await file.readAsBytes();
    final client = http.Client();
    _activeClient = client;

    try {
      Map<String, Object> audioPart;
      if (fileBytes.length <= _inlineBytesLimit) {
        onProgress?.call(0.35, 'Encoding audio for Gemini…');
        audioPart = <String, Object>{
          'inline_data': <String, Object>{
            'mime_type': 'audio/wav',
            'data': base64Encode(fileBytes),
          },
        };
      } else {
        onProgress?.call(0.35, 'Uploading audio to Gemini Files API…');
        final fileUri = await _uploadToGeminiFilesApi(
          client: client,
          apiKey: trimmedKey,
          wavBytes: fileBytes,
        );
        audioPart = <String, Object>{
          'file_data': <String, Object>{
            'mime_type': 'audio/wav',
            'file_uri': fileUri,
          },
        };
      }

      onProgress?.call(0.60, 'Requesting word-level timestamps ($safeModel)…');

      final endpoint = MediaSecurity.validateHttpsUrl(
        'https://generativelanguage.googleapis.com/v1beta/models/'
        '${Uri.encodeComponent(safeModel)}:generateContent',
      );

      final requestBody = <String, Object>{
        'contents': <Object>[
          <String, Object>{
            'parts': <Object>[
              <String, Object>{
                'text':
                    'Transcribe all spoken English dialogue in this audio '
                    'accurately with exact word-level timestamps in seconds. '
                    'Ignore background noise or non-speech sounds. Return ONLY '
                    'the JSON object matching the schema.',
              },
              audioPart,
            ],
          },
        ],
        'generationConfig': <String, Object>{
          'temperature': 0.0,
          'responseMimeType': 'application/json',
          'responseSchema': <String, Object>{
            'type': 'OBJECT',
            'properties': <String, Object>{
              'words': <String, Object>{
                'type': 'ARRAY',
                'items': <String, Object>{
                  'type': 'OBJECT',
                  'properties': <String, Object>{
                    'text': <String, Object>{'type': 'STRING'},
                    'startSeconds': <String, Object>{'type': 'NUMBER'},
                    'endSeconds': <String, Object>{'type': 'NUMBER'},
                  },
                  'required': <String>['text', 'startSeconds', 'endSeconds'],
                },
              },
            },
            'required': <String>['words'],
          },
        },
      };

      final response = await client.post(
        endpoint,
        headers: <String, String>{
          'Content-Type': 'application/json',
          'x-goog-api-key': trimmedKey,
        },
        body: jsonEncode(requestBody),
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Gemini API error (${response.statusCode}): '
          '${_extractApiError(response.body)}',
          uri: endpoint,
        );
      }

      onProgress?.call(0.92, 'Parsing structured word timestamps…');
      final responseJson = jsonDecode(response.body);
      final textPayload = _extractCandidateText(responseJson);
      return parseGeminiWordJson(textPayload);
    } finally {
      client.close();
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
    }
  }

  /// Pure-Dart parser for Gemini structured JSON word output.
  static List<CaptionWord> parseGeminiWordJson(String rawJson) {
    final cleaned = rawJson
        .trim()
        .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
        .replaceFirst(RegExp(r'\s*```$'), '');
    final decoded = jsonDecode(cleaned);

    final List<Object?> items;
    if (decoded is Map<String, dynamic> && decoded['words'] is List) {
      items = decoded['words'] as List<Object?>;
    } else if (decoded is List) {
      items = decoded;
    } else {
      throw const FormatException('Gemini response missing "words" array.');
    }

    final words = <CaptionWord>[];
    for (final item in items.whereType<Map<String, dynamic>>()) {
      final text = (item['text'] ?? item['word'])?.toString().trim() ?? '';
      if (text.isEmpty) continue;

      final startSec = _toDouble(item['startSeconds'] ?? item['start']);
      final endSec = _toDouble(item['endSeconds'] ?? item['end']);
      if (startSec == null || !startSec.isFinite) continue;
      final safeEndSec = (endSec != null && endSec.isFinite)
          ? endSec
          : (startSec + 0.25);

      final safeStartUs = (startSec.clamp(0.0, 86400.0) * 1e6).round();
      final rawEndUs = (safeEndSec.clamp(0.0, 86400.0) * 1e6).round();
      final safeEndUs = rawEndUs > safeStartUs ? rawEndUs : safeStartUs + 80000;

      words.add(
        CaptionWord(
          text: text,
          start: Duration(microseconds: safeStartUs),
          end: Duration(microseconds: safeEndUs),
        ),
      );
    }

    return List<CaptionWord>.unmodifiable(words);
  }

  Future<String> _uploadToGeminiFilesApi({
    required http.Client client,
    required String apiKey,
    required List<int> wavBytes,
  }) async {
    final uploadUri = MediaSecurity.validateHttpsUrl(
      'https://generativelanguage.googleapis.com/upload/v1beta/files',
    );
    final resp = await client.post(
      uploadUri,
      headers: <String, String>{
        'x-goog-api-key': apiKey,
        'X-Goog-Upload-Protocol': 'raw',
        'Content-Type': 'audio/wav',
      },
      body: wavBytes,
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException(
        'Gemini file upload failed (${resp.statusCode}): '
        '${_extractApiError(resp.body)}',
        uri: uploadUri,
      );
    }
    final data = jsonDecode(resp.body);
    if (data is Map<String, dynamic>) {
      final fileObj = data['file'];
      if (fileObj is Map<String, dynamic> && fileObj['uri'] is String) {
        return fileObj['uri'] as String;
      }
    }
    throw const FormatException('Gemini file upload did not return file.uri');
  }

  static String _extractCandidateText(Object? decoded) {
    if (decoded is Map<String, dynamic>) {
      final candidates = decoded['candidates'];
      if (candidates is List && candidates.isNotEmpty) {
        final first = candidates.first;
        if (first is Map<String, dynamic>) {
          final content = first['content'];
          if (content is Map<String, dynamic>) {
            final parts = content['parts'];
            if (parts is List && parts.isNotEmpty) {
              final text = parts
                  .whereType<Map<String, dynamic>>()
                  .map((p) => p['text']?.toString() ?? '')
                  .join();
              if (text.trim().isNotEmpty) return text;
            }
          }
        }
      }
    }
    throw const FormatException('Gemini returned no transcription text.');
  }

  static String _extractApiError(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          return err['message'] as String;
        }
      }
    } catch (_) {
      // Fallback to raw truncated body.
    }
    return body.length > 200 ? '${body.substring(0, 200)}…' : body;
  }

  static double? _toDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw);
    return null;
  }
}
