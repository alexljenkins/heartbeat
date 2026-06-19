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

  static const String _profileSeed =
      'name: (unknown — ask for their name on the first call and save it here)\n'
      'style: short, sharp, direct; never restate what they say back to them\n'
      'summary_rule: stay silent on running commentary; only summarise at the '
      'very end of the call\n'
      'signoff: when every objective is done, give a one-line summary of each '
      'outcome, then a warm sign-off that names the next check-in time, then '
      'hang up\n'
      'morning_goals: help them name 1-3 concrete goals for the day, fast, no '
      'restating\n'
      'evening_reflect: go through today\'s goals one by one (met/missed/'
      'dropped), then a brief daily reflection\n'
      'weekly_review: look across the week for patterns and wins, update goal '
      'statuses, close with a weekly reflection';

  /// Parse newline-separated `key: value` lines into a map. Splits on the FIRST
  /// `:` only; trims; skips blank lines.
  static Map<String, String> _parseProfile(String content) {
    final out = <String, String>{};
    for (final line in content.split('\n')) {
      if (line.trim().isEmpty) continue;
      final i = line.indexOf(':');
      if (i < 0) continue;
      final key = line.substring(0, i).trim();
      final value = line.substring(i + 1).trim();
      if (key.isEmpty) continue;
      out[key] = value;
    }
    return out;
  }

  static String _serializeProfile(Map<String, String> profile) =>
      profile.entries.map((e) => '${e.key}: ${e.value}').join('\n');

  /// The parsed durable `profile` row, or {} if none exists.
  Future<Map<String, String>> loadProfile() async {
    final row = await (db.select(db.memorySummaries)
          ..where((m) => m.scope.equals('profile')))
        .getSingleOrNull();
    if (row == null) return {};
    return _parseProfile(row.content);
  }

  /// Seed the durable profile row if absent. Returns true if it inserted.
  Future<bool> seedProfileIfMissing() async {
    final row = await (db.select(db.memorySummaries)
          ..where((m) => m.scope.equals('profile')))
        .getSingleOrNull();
    if (row != null) return false;
    await db.into(db.memorySummaries).insert(MemorySummariesCompanion(
          scope: const Value('profile'),
          content: const Value(_profileSeed),
        ));
    return true;
  }

  /// Upsert one key into the profile row (lowercase key, trimmed).
  Future<void> remember(String key, String value) async {
    final k = key.trim().toLowerCase();
    final v = value.trim();
    if (k.isEmpty) return;
    final row = await (db.select(db.memorySummaries)
          ..where((m) => m.scope.equals('profile')))
        .getSingleOrNull();
    if (row == null) {
      await db.into(db.memorySummaries).insert(MemorySummariesCompanion(
            scope: const Value('profile'),
            content: Value(_serializeProfile({k: v})),
          ));
      return;
    }
    final profile = _parseProfile(row.content);
    profile[k] = v;
    await (db.update(db.memorySummaries)..where((m) => m.id.equals(row.id)))
        .write(MemorySummariesCompanion(
      content: Value(_serializeProfile(profile)),
    ));
  }

  /// True when a real name is set (not the `(unknown …)` placeholder).
  bool nameKnown(Map<String, String> profile) {
    final name = profile['name'];
    return name != null && name.isNotEmpty && !name.startsWith('(');
  }

  /// Rolling-memory string (long-term + recent calls) for the next call's prompt.
  /// The durable profile is injected separately by [PromptBuilder] via its own
  /// param, so it is deliberately NOT repeated here.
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
