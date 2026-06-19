import 'dart:ui';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';

import '../call/ringer.dart';
import '../data/database.dart';
import 'alarm_scheduler.dart';

/// Runs in a SEPARATE isolate with no app state (AlarmManager fired it). Its only
/// jobs: re-init notifications + fire the full-screen ring, then reschedule the
/// next occurrence for repeats. The label lookup is best-effort and the ring goes
/// out exactly once regardless of DB state.
@pragma('vm:entry-point')
Future<void> alarmFireCallback(int alarmId) async {
  DartPluginRegistrant.ensureInitialized();
  await Ringer.ensureInitialized();

  AppDatabase? db;
  Alarm? alarm;
  try {
    db = AppDatabase();
    alarm = alarmId == AlarmScheduler.testAlarmId
        ? null
        : await db.alarmById(alarmId);
  } catch (_) {
    // ring with defaults below
  }

  final title =
      (alarm != null && alarm.label.isNotEmpty) ? alarm.label : 'heartbeat';
  await Ringer.showIncomingCall(alarmId: alarmId, title: title);

  try {
    if (db != null && alarm != null && alarm.enabled && alarm.weekdays != 0) {
      final next = AlarmScheduler.nextOccurrence(
        alarm,
        after: DateTime.now().add(const Duration(minutes: 1)),
      );
      await AndroidAlarmManager.oneShotAt(
        next,
        alarm.id,
        alarmFireCallback,
        alarmClock: true,
        exact: true,
        wakeup: true,
        rescheduleOnReboot: true,
      );
    } else if (db != null && alarm != null && alarm.weekdays == 0) {
      // One-shot fired: disable it so rescheduleAll() on the next app start (the
      // ring's own cold-launch included) doesn't re-arm it forever.
      await db.setAlarmEnabled(alarm.id, false);
    }
  } catch (_) {
    // reschedule is best-effort; the next app start re-arms everything
  } finally {
    await db?.close();
  }
}
