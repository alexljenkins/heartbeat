import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';

import '../data/database.dart';
import 'alarm_callback.dart';

/// Schedules alarms via AlarmManager. Weekday repeats use oneShotAt + reschedule
/// on each fire (NOT periodic — periodic is min-15-min and droppable, wrong for
/// "7am Mon/Wed/Fri"). alarmClock:true bypasses Doze so the ring isn't deferred.
class AlarmScheduler {
  AlarmScheduler._();

  /// Sentinel id for the "Test call now" debug trigger.
  static const int testAlarmId = 999999;

  /// Next fire time strictly after [after] (default now) for [alarm].
  /// weekdays == 0 => one-shot at the next future hh:mm. Otherwise the next day
  /// whose bit (bit0=Mon … bit6=Sun) is set.
  static DateTime nextOccurrence(Alarm alarm, {DateTime? after}) {
    final from = after ?? DateTime.now();
    for (var i = 0; i <= 7; i++) {
      // day + i (not Duration(days:)) so the wall-clock hh:mm is preserved across
      // DST transitions — DateTime normalizes the day overflow.
      final candidate = DateTime(
        from.year,
        from.month,
        from.day + i,
        alarm.hour,
        alarm.minute,
      );
      if (!candidate.isAfter(from)) continue;
      if (alarm.weekdays == 0) return candidate; // one-shot
      final bit = 1 << (candidate.weekday - 1); // DateTime: Mon=1..Sun=7
      if (alarm.weekdays & bit != 0) return candidate;
    }
    return DateTime(
        from.year, from.month, from.day + 1, alarm.hour, alarm.minute);
  }

  static Future<void> schedule(Alarm alarm) async {
    final at = nextOccurrence(alarm);
    await AndroidAlarmManager.oneShotAt(
      at,
      alarm.id,
      alarmFireCallback,
      alarmClock: true,
      exact: true,
      wakeup: true,
      rescheduleOnReboot: true,
    );
  }

  static Future<void> cancel(int id) => AndroidAlarmManager.cancel(id);

  /// Re-arm every enabled alarm. Call on app start (also covers reboot, where the
  /// RebootBroadcastReceiver relaunches us and AlarmManager has been cleared).
  static Future<void> rescheduleAll(AppDatabase db) async {
    for (final alarm in await db.enabledAlarms()) {
      await schedule(alarm);
    }
  }

  /// Ring in [seconds] through the real isolate→FSI path, so it can be tested
  /// with the app backgrounded or killed.
  static Future<void> scheduleTestCall({int seconds = 3}) {
    return AndroidAlarmManager.oneShotAt(
      DateTime.now().add(Duration(seconds: seconds)),
      testAlarmId,
      alarmFireCallback,
      alarmClock: true,
      exact: true,
      wakeup: true,
    );
  }
}
