import 'package:drift/drift.dart';

import '../config.dart';
import '../data/database.dart';
import '../memory/memory_store.dart';
import '../voice/gemini_live_client.dart';

/// Function-calling tools that persist call outcomes to drift. Declarations are
/// sent in the Live setup (gated by the alarm's objectives); execution runs the
/// matching DAO and returns a result the model sees, so the convo reflects real
/// state. Refined scope: goals (horizon + status) and reflections — no tasks.
class ToolKit {
  static const Map<String, dynamic> _setGoal = {
    'name': 'set_goal',
    'description': 'Record a goal the person commits to out loud.',
    'parameters': {
      'type': 'object',
      'properties': {
        'title': {'type': 'string', 'description': 'The goal, in their words'},
        'horizon': {
          'type': 'string',
          'enum': ['today', 'ongoing'],
          'description': 'today = a goal for today; ongoing = a standing goal',
        },
      },
      'required': ['title'],
    },
  };

  static const Map<String, dynamic> _setGoalStatus = {
    'name': 'set_goal_status',
    'description': 'Update how an existing goal went.',
    'parameters': {
      'type': 'object',
      'properties': {
        'title': {
          'type': 'string',
          'description': 'Title of an existing open goal to update',
        },
        'status': {
          'type': 'string',
          'enum': ['met', 'missed', 'dropped'],
        },
      },
      'required': ['title', 'status'],
    },
  };

  static const Map<String, dynamic> _logReflection = {
    'name': 'log_reflection',
    'description': 'Save a short reflection from this call.',
    'parameters': {
      'type': 'object',
      'properties': {
        'kind': {
          'type': 'string',
          'enum': ['daily', 'weekly'],
        },
        'content': {
          'type': 'string',
          'description': 'A concise summary of the reflection',
        },
      },
      'required': ['content'],
    },
  };

  static const Map<String, dynamic> _remember = {
    'name': 'remember',
    'description':
        'Save or update a durable fact about the person (their name, or how '
            'they want these calls to run) so future calls remember it.',
    'parameters': {
      'type': 'object',
      'properties': {
        'key': {
          'type': 'string',
          'description': 'e.g. "name", or a short preference key',
        },
        'value': {'type': 'string'},
      },
      'required': ['key', 'value'],
    },
  };

  static const Map<String, Map<String, dynamic>> _all = {
    'set_goal': _setGoal,
    'set_goal_status': _setGoalStatus,
    'log_reflection': _logReflection,
    'remember': _remember,
  };

  static Set<String> _enabledNames(List<Objective> objectives) {
    final names = <String>{};
    for (final o in objectives) {
      switch (o) {
        case Objective.morningGoals:
          names.add('set_goal');
        case Objective.eveningReflect:
          names
            ..add('set_goal_status')
            ..add('log_reflection');
        case Objective.weeklyReview:
          names
            ..add('set_goal_status')
            ..add('log_reflection');
      }
    }
    return names;
  }

  /// Live `tools` block: always includes `remember`, plus the objective-gated
  /// subset. Never empty.
  static List<Map<String, dynamic>> declarationsFor(List<Objective> objectives) {
    final decls = [
      _remember,
      for (final name in _enabledNames(objectives)) _all[name]!,
    ];
    return [
      {'functionDeclarations': decls},
    ];
  }

  static Future<Map<String, dynamic>> execute(
    AppDatabase db,
    MemoryService memory,
    LiveFunctionCall call,
  ) async {
    switch (call.name) {
      case 'remember':
        final key = (call.args['key'] as String?)?.trim() ?? '';
        final value = (call.args['value'] as String?)?.trim() ?? '';
        if (key.isEmpty || value.isEmpty) return {'error': 'missing key/value'};
        await memory.remember(key, value);
        return {'ok': true, 'saved': key};

      case 'set_goal':
        final title = (call.args['title'] as String?)?.trim() ?? '';
        if (title.isEmpty) return {'error': 'missing title'};
        final horizon =
            (call.args['horizon'] as String?) == 'ongoing' ? 'ongoing' : 'today';
        await db.insertGoal(
          GoalsCompanion(title: Value(title), horizon: Value(horizon)),
        );
        return {'ok': true, 'saved': title, 'horizon': horizon};

      case 'set_goal_status':
        final title = (call.args['title'] as String?)?.trim() ?? '';
        final status = (call.args['status'] as String?) ?? '';
        if (!const {'met', 'missed', 'dropped'}.contains(status)) {
          return {'error': 'invalid status'};
        }
        final match = await _findGoal(db, title);
        if (match == null) return {'ok': false, 'reason': 'no matching goal'};
        await db.setGoalStatus(match.id, status);
        return {'ok': true, 'goal': match.title, 'status': status};

      case 'log_reflection':
        final content = (call.args['content'] as String?)?.trim() ?? '';
        if (content.isEmpty) return {'error': 'missing content'};
        final kind =
            (call.args['kind'] as String?) == 'weekly' ? 'weekly' : 'daily';
        await db.insertReflection(
          ReflectionsCompanion(kind: Value(kind), content: Value(content)),
        );
        return {'ok': true, 'kind': kind};

      default:
        return {'error': 'unknown tool ${call.name}'};
    }
  }

  /// Match a model-supplied title to an open goal: exact (case-insensitive) then
  /// containment. Returns null on a genuine miss so the caller reports "no
  /// matching goal" rather than silently mutating an unrelated goal.
  static Future<Goal?> _findGoal(AppDatabase db, String title) async {
    final t = title.trim().toLowerCase();
    if (t.isEmpty) return null;
    final goals = await db.activeGoals();
    for (final g in goals) {
      if (g.title.toLowerCase() == t) return g;
    }
    for (final g in goals) {
      final gt = g.title.toLowerCase();
      if (gt.contains(t) || t.contains(gt)) return g;
    }
    return null;
  }
}
