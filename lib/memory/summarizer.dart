import 'dart:convert';
import 'dart:io';

import '../config.dart';

/// One-shot text generation against the Gemini REST API (not Live), used off-call
/// to summarize transcripts and fold long-term memory. Uses dart:io so no extra
/// HTTP dependency. Best-effort: returns null on any failure (memory is additive).
class GeminiSummarizer {
  GeminiSummarizer(this.apiKey, {this.model = kGeminiTextModel});

  final String apiKey;
  final String model;

  Future<String?> generate(String prompt) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
    );
    final client = HttpClient();
    try {
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt},
            ],
          },
        ],
        'generationConfig': {'temperature': 0.3, 'maxOutputTokens': 400},
      })));
      final resp = await req.close();
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) return null;
      final json = jsonDecode(body) as Map<String, dynamic>;
      final candidates = json['candidates'] as List<dynamic>?;
      if (candidates == null || candidates.isEmpty) return null;
      final parts = ((candidates.first as Map<String, dynamic>)['content']
          as Map<String, dynamic>?)?['parts'] as List<dynamic>?;
      if (parts == null) return null;
      final text = parts
          .map((p) => (p as Map<String, dynamic>)['text'] as String? ?? '')
          .join()
          .trim();
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }
}
