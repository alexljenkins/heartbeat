import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// One alarm. [weekdays] is a bitmask (bit 0 = Monday … bit 6 = Sunday); 0 = one-shot.
/// [objectives] is a comma-separated list of [Objective.key]s — see config.dart.
class Alarms extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get label => text().withDefault(const Constant(''))();
  IntColumn get hour => integer()();
  IntColumn get minute => integer()();
  IntColumn get weekdays => integer().withDefault(const Constant(0))();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  TextColumn get objectives => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt =>
      dateTime().withDefault(currentDateAndTime)();
}

/// A goal the user voiced. [horizon] is today (a goal for the day, set in the
/// morning, judged in the evening) | ongoing (a standing goal). [status] is
/// active | met | missed | dropped.
class Goals extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get horizon => text().withDefault(const Constant('today'))();
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get createdAt =>
      dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt =>
      dateTime().withDefault(currentDateAndTime)();
}

/// One answered (or attempted) call. Transcript + outcome fill in post-call (M3/M5).
class CallSessions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get alarmId =>
      integer().nullable().references(Alarms, #id)();
  TextColumn get objective => text().withDefault(const Constant(''))();
  DateTimeColumn get startedAt =>
      dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get endedAt => dateTime().nullable()();
  TextColumn get transcript => text().nullable()();
  TextColumn get outcome => text().nullable()();
}

/// A reflection logged on an evening or weekly call. [kind] is daily | weekly.
class Reflections extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => text().withDefault(const Constant('daily'))();
  TextColumn get content => text()();
  IntColumn get callSessionId =>
      integer().nullable().references(CallSessions, #id)();
  DateTimeColumn get createdAt =>
      dateTime().withDefault(currentDateAndTime)();
}

/// Rolling memory (M5). [scope] is recent (verbatim-ish) | longterm (folded blob).
class MemorySummaries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get scope => text().withDefault(const Constant('recent'))();
  TextColumn get content => text()();
  DateTimeColumn get coversThrough => dateTime().nullable()();
  DateTimeColumn get createdAt =>
      dateTime().withDefault(currentDateAndTime)();
}

@DriftDatabase(
  tables: [Alarms, Goals, CallSessions, Reflections, MemorySummaries],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'heartbeat'));

  @override
  int get schemaVersion => 1;

  // --- Alarms ---

  Stream<List<Alarm>> watchAlarms() => (select(alarms)
        ..orderBy([
          (a) => OrderingTerm(expression: a.hour),
          (a) => OrderingTerm(expression: a.minute),
        ]))
      .watch();

  Future<List<Alarm>> enabledAlarms() =>
      (select(alarms)..where((a) => a.enabled.equals(true))).get();

  Future<Alarm?> alarmById(int id) =>
      (select(alarms)..where((a) => a.id.equals(id))).getSingleOrNull();

  Future<int> insertAlarm(AlarmsCompanion alarm) => into(alarms).insert(alarm);

  Future<bool> updateAlarm(Alarm alarm) => update(alarms).replace(alarm);

  Future<void> setAlarmEnabled(int id, bool enabled) =>
      (update(alarms)..where((a) => a.id.equals(id)))
          .write(AlarmsCompanion(enabled: Value(enabled)));

  Future<void> deleteAlarm(int id) =>
      (delete(alarms)..where((a) => a.id.equals(id))).go();

  /// Seeds two standardized alarms (morning goals + evening reflection),
  /// disabled by default. Caller gates this to run only once.
  Future<void> seedDefaultAlarms() async {
    const monToFri = 31; // bits 0..4 = Mon..Fri = (1<<5)-1 = 0x1F
    await into(alarms).insert(const AlarmsCompanion(
      label: Value('Morning goals'),
      hour: Value(8),
      minute: Value(50),
      weekdays: Value(monToFri),
      enabled: Value(false),
      objectives: Value('morning_goals'),
    ));
    await into(alarms).insert(const AlarmsCompanion(
      label: Value('Evening reflection'),
      hour: Value(17),
      minute: Value(0),
      weekdays: Value(monToFri),
      enabled: Value(false),
      objectives: Value('evening_reflect'),
    ));
  }

  // --- Goals ---

  Stream<List<Goal>> watchOngoingGoals() => (select(goals)
        ..where((g) => g.horizon.equals('ongoing') & g.status.equals('active')))
      .watch();

  /// All goals, newest first — for the goals review screen.
  Stream<List<Goal>> watchGoals() => (select(goals)
        ..orderBy([(g) => OrderingTerm.desc(g.createdAt)]))
      .watch();

  /// Active goals (today + ongoing), newest first — injected into call prompts
  /// and matched against by set_goal_status.
  Future<List<Goal>> activeGoals() => (select(goals)
        ..where((g) => g.status.equals('active'))
        ..orderBy([(g) => OrderingTerm.desc(g.createdAt)]))
      .get();

  Future<List<Goal>> goalsSince(DateTime since) =>
      (select(goals)..where((g) => g.createdAt.isBiggerOrEqualValue(since)))
          .get();

  Future<int> insertGoal(GoalsCompanion goal) => into(goals).insert(goal);

  Future<void> setGoalStatus(int id, String status) =>
      (update(goals)..where((g) => g.id.equals(id))).write(
        GoalsCompanion(status: Value(status), updatedAt: Value(DateTime.now())),
      );

  Future<void> deleteGoal(int id) =>
      (delete(goals)..where((g) => g.id.equals(id))).go();

  Future<CallSession?> callSessionById(int id) =>
      (select(callSessions)..where((c) => c.id.equals(id))).getSingleOrNull();

  // --- Memory (M5: tiered recent + folded long-term) ---

  Future<int> insertMemorySummary(MemorySummariesCompanion m) =>
      into(memorySummaries).insert(m);

  Future<List<MemorySummary>> recentSummaries({int limit = 100}) =>
      (select(memorySummaries)
            ..where((m) => m.scope.equals('recent'))
            ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
            ..limit(limit))
          .get();

  Future<MemorySummary?> latestLongTermSummary() => (select(memorySummaries)
        ..where((m) => m.scope.equals('longterm'))
        ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
        ..limit(1))
      .getSingleOrNull();

  Future<void> deleteMemorySummary(int id) =>
      (delete(memorySummaries)..where((m) => m.id.equals(id))).go();

  // --- Reflections ---

  Future<int> insertReflection(ReflectionsCompanion reflection) =>
      into(reflections).insert(reflection);

  Future<List<Reflection>> recentReflections({int limit = 14}) =>
      (select(reflections)
            ..orderBy([(r) => OrderingTerm.desc(r.createdAt)])
            ..limit(limit))
          .get();

  Stream<List<Reflection>> watchRecentReflections({int limit = 30}) =>
      (select(reflections)
            ..orderBy([(r) => OrderingTerm.desc(r.createdAt)])
            ..limit(limit))
          .watch();
}
