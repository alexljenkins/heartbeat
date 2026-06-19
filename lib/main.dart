import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:provider/provider.dart';

import 'alarms/alarm_scheduler.dart';
import 'app.dart';
import 'call/ringer.dart';
import 'data/database.dart';
import 'memory/memory_store.dart';
import 'settings/secrets.dart';

/// Lets the notification-response handler navigate from outside the widget tree.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AndroidAlarmManager.initialize();

  final db = AppDatabase();

  // First run only: seed the durable profile, and if we did, also lay down the
  // two standard (disabled) default alarms. Profile presence is the run-once guard.
  if (await MemoryService(db, '').seedProfileIfMissing()) {
    await db.seedDefaultAlarms();
  }

  await Ringer.ensureInitialized(onResponse: _onNotificationResponse);
  await Ringer.requestPermissions();

  // Cold-launched by the full-screen ring? Route straight into the call.
  final launch = await Ringer.appLaunchDetails();
  final launchedFromCall = launch?.didNotificationLaunchApp ?? false;
  final initialCallAlarmId = launchedFromCall
      ? Ringer.parseAlarmId(launch!.notificationResponse?.payload)
      : null;

  // Re-arm all enabled alarms (also the reboot path, via RebootBroadcastReceiver).
  await AlarmScheduler.rescheduleAll(db);

  runApp(
    MultiProvider(
      providers: [
        Provider<AppDatabase>.value(value: db),
        Provider<Secrets>(create: (_) => const Secrets()),
      ],
      child: HeartbeatApp(
        navigatorKey: navigatorKey,
        initialCallAlarmId: launchedFromCall ? (initialCallAlarmId ?? -1) : null,
      ),
    ),
  );
}

/// Foreground tap / action-button handler (app isolate).
void _onNotificationResponse(NotificationResponse response) {
  final alarmId = Ringer.parseAlarmId(response.payload) ?? -1;
  Ringer.cancelCall();
  if (response.actionId == 'decline') return;
  navigatorKey.currentState?.pushNamed(
    HeartbeatApp.callRoute,
    arguments: alarmId,
  );
}
