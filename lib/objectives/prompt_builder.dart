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
  }) {
    final b = StringBuffer()
      ..writeln('You are heartbeat — a warm, concise voice on a short phone call.')
      ..writeln('This is a live voice call: speak naturally, keep turns short, ask '
          'one thing at a time, and let the person talk.');

    if (memory != null && memory.trim().isNotEmpty) {
      b
        ..writeln('\nWhat you remember about them:')
        ..writeln(memory.trim());
    }

    if (openGoals.isNotEmpty) {
      b.writeln('\nTheir current open goals:');
      for (final g in openGoals) {
        b.writeln('- ${g.title} (${g.horizon})');
      }
    }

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

    b.writeln('\nOpen by greeting them and getting to the job. End the call when '
        'the job is done.');
    return b.toString();
  }
}
