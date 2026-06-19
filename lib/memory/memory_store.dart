import 'package:drift/drift.dart';

import '../config.dart';
import '../data/database.dart';
import 'summarizer.dart';

/// Tiered rolling memory. After each call the transcript is summarized into a
/// `recent` row; once `recent` rows exceed [_recentKeep], the overflow is folded
/// into a single `longterm` blob and removed. [buildContext] stitches the
/// long-term blob + recent summaries into the next call's prompt.
class MemoryService {
  MemoryService(this.db, this.apiKey, {this.model = kGeminiTextModel});

  final AppDatabase db;
  final String apiKey;
  final String model;

  static const int _recentKeep = 10;

  /// Memory string injected into the next call's system instruction.
  Future<String> buildContext() async {
    final longterm = await db.latestLongTermSummary();
    final recents = await db.recentSummaries(limit: _recentKeep);
    final b = StringBuffer();
    if (longterm != null && longterm.content.trim().isNotEmpty) {
      b
        ..writeln('Background (older history):')
        ..writeln(longterm.content.trim());
    }
    if (recents.isNotEmpty) {
      b.writeln('Recent calls (newest last):');
      for (final r in recents.reversed) {
        b.writeln('- ${r.content.trim()}');
      }
    }
    return b.toString().trim();
  }

  /// Summarize a finished call's transcript into memory. Best-effort + safe to
  /// fire-and-forget; never throws into the caller.
  Future<void> ingestCall(int callSessionId, List<Objective> objectives) async {
    try {
      final session = await db.callSessionById(callSessionId);
      final transcript = session?.transcript;
      if (transcript == null || transcript.trim().isEmpty) return;

      final summarizer = GeminiSummarizer(apiKey, model: model);
      final summary = await summarizer.generate(_summaryPrompt(transcript, objectives));
      if (summary == null) return;

      await db.insertMemorySummary(MemorySummariesCompanion(
        scope: const Value('recent'),
        content: Value(summary),
        coversThrough: Value(DateTime.now()),
      ));

      await _maybeFold(summarizer);
    } catch (_) {
      // memory is additive; a failed ingest just means less context next time
    }
  }

  Future<void> _maybeFold(GeminiSummarizer summarizer) async {
    final recents = await db.recentSummaries(limit: 100); // newest first
    if (recents.length <= _recentKeep) return;
    final overflow = recents.sublist(_recentKeep); // oldest beyond the keep window

    final existing = await db.latestLongTermSummary();
    final folded = await summarizer.generate(
      _foldPrompt(existing?.content ?? '', overflow.map((r) => r.content).toList()),
    );
    if (folded == null) return;

    await db.insertMemorySummary(MemorySummariesCompanion(
      scope: const Value('longterm'),
      content: Value(folded),
      coversThrough: Value(DateTime.now()),
    ));
    for (final r in overflow) {
      await db.deleteMemorySummary(r.id);
    }
    if (existing != null) await db.deleteMemorySummary(existing.id);
  }

  String _summaryPrompt(String transcript, List<Objective> objectives) {
    final purpose = objectives.map((o) => o.label).join(', ');
    return 'Summarize this planning call in 2–3 terse sentences for future call '
        'context. Capture goals set/updated, what they reflected on, mood, and any '
        'recurring excuse or pattern. No preamble.\n'
        'Call purpose: $purpose\n\nTranscript:\n$transcript';
  }

  String _foldPrompt(String existing, List<String> olderSummaries) {
    return 'Fold the older call notes into the existing long-term memory. Keep it '
        'under ~150 words: durable patterns, recurring goals, tendencies — drop '
        'day-to-day detail. Return only the updated memory.\n\n'
        'Existing long-term memory:\n${existing.isEmpty ? '(none yet)' : existing}\n\n'
        'Older call notes to fold in:\n- ${olderSummaries.join('\n- ')}';
  }
}
