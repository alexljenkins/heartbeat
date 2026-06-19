import '../config.dart';
import '../data/database.dart';

/// Builds the Live system instruction from an alarm's objectives, the current
/// open goals, and rolling memory (M5). Per-objective guidance tells the model
/// which tools to use so the conversation actually mutates drift.
class PromptBuilder {
  static String build(
    List<Objective> objectives, {
    String? memory,
    List<Goal> openGoals = const [],
    Map<String, String>? profile,
    String? nextCheckIn,
  }) {
    final b = StringBuffer()
      // 1. Identity.
      ..writeln('You are heartbeat — a warm but brisk voice on a short phone '
          'check-in call. This is live voice: speak naturally, one thing at a '
          'time.')
      // 2. Communication rules (always).
      ..writeln('\nHow you talk: short, sharp, direct. DO NOT restate or parrot '
          'back what they say. No running commentary. You only summarise at the '
          'very END, once every objective is complete.');

    if (memory != null && memory.trim().isNotEmpty) {
      b
        ..writeln('\nWhat you remember about them:')
        ..writeln(memory.trim());
    }

    // 3. Durable profile facts.
    if (profile != null && profile.isNotEmpty) {
      b.writeln('\nWhat you know about them:');
      for (final e in profile.entries) {
        b.writeln('${e.key}: ${e.value}');
      }
    }

    if (openGoals.isNotEmpty) {
      b.writeln('\nTheir current open goals:');
      for (final g in openGoals) {
        b.writeln('- ${g.title} (${g.horizon})');
      }
    }

    // 4. Onboarding branch — name unknown.
    final name = profile?['name'];
    final nameKnown =
        profile != null && name != null && name.isNotEmpty && !name.startsWith('(');
    if (!nameKnown) {
      b.writeln('\nThey are new — you do not know their name yet. Open with a '
          'one-line self-introduction, then ask their name. The moment they give '
          'it, call the remember tool with key "name". Then ask 2-3 quick '
          'questions about how they want these check-in calls to run, saving each '
          'answer via remember with a short key.');
    } else {
      b.writeln('\nGreet them by name ($name) and go straight to the job.');
    }

    // 5. This call's job.
    b.writeln("\nThis call's job:");
    if (objectives.contains(Objective.morningGoals)) {
      b.writeln('- Help them set 1–3 concrete goals for today. Call set_goal for '
          'each, with horizon "today" (or "ongoing" for a standing goal).');
    }
    if (objectives.contains(Objective.eveningReflect)) {
      b.writeln('- Go through today\'s goals one by one. For each, call '
          'set_goal_status with met / missed / dropped. Then capture a brief '
          'log_reflection with kind "daily".');
    }
    if (objectives.contains(Objective.weeklyReview)) {
      b.writeln('- Look across the week for patterns and wins. Update any goal '
          'statuses, then close with log_reflection kind "weekly".');
    }
    if (objectives.isEmpty) {
      b.writeln('- No scheduled task this call. Treat it as a get-acquainted / '
          'preferences setup call.');
    }

    // 6. Tools note.
    b.writeln('\nWhen you learn their name or a durable preference, call remember '
        'to persist it.');

    // 7. Sign-off rule.
    final checkIn = nextCheckIn != null
        ? "name the next check-in explicitly (e.g. \"I'll check back "
            "$nextCheckIn to see how you went\")"
        : 'name the next check-in if you know it';
    b.writeln('\nSign-off: when (and only when) every objective is complete, give '
        'a one-line summary of each outcome, then a warm sign-off that $checkIn, '
        'then end the call. Example: "great — your 3 goals today are inbox zero, '
        'build the investor deck, and call your mum. I\'ll check back this evening '
        'to see how you went. Good luck." End the call when the job is done.');
    return b.toString();
  }
}
