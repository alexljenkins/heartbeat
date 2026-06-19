import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Owns the full-screen "incoming call" notification. Lives in BOTH the app
/// isolate and the @pragma('vm:entry-point') alarm isolate, so it re-inits the
/// plugin + channel on demand (static state isn't shared across isolates).
class Ringer {
  Ringer._();

  static const String channelId = 'heartbeat_calls';
  static const String channelName = 'Incoming calls';
  static const int callNotificationId = 1001;

  static const int _flagInsistent = 4; // Notification.FLAG_INSISTENT — loops ring

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _inited = false;

  /// Idempotent per isolate. [onResponse] only matters in the app isolate
  /// (tap/answer/decline routing); the alarm isolate passes null.
  static Future<void> ensureInitialized({
    DidReceiveNotificationResponseCallback? onResponse,
  }) async {
    if (_inited) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _plugin.initialize(
      settings: const InitializationSettings(android: android),
      onDidReceiveNotificationResponse: onResponse,
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.createNotificationChannel(
      const AndroidNotificationChannel(
        channelId,
        channelName,
        description: 'Rings like an incoming call',
        importance: Importance.max,
        playSound: true,
      ),
    );
    _inited = true;
  }

  /// Fire the full-screen ring. Insistent flag loops the sound until answered.
  static Future<void> showIncomingCall({
    required int alarmId,
    String title = 'heartbeat',
    String body = 'Incoming call…',
  }) async {
    final details = AndroidNotificationDetails(
      channelId,
      channelName,
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.call,
      fullScreenIntent: true,
      ongoing: true,
      autoCancel: false,
      playSound: true,
      visibility: NotificationVisibility.public,
      additionalFlags: Int32List.fromList(<int>[_flagInsistent]),
      actions: const <AndroidNotificationAction>[
        AndroidNotificationAction('answer', 'Answer',
            showsUserInterface: true, cancelNotification: true),
        AndroidNotificationAction('decline', 'Decline',
            cancelNotification: true),
      ],
    );
    await _plugin.show(
      id: callNotificationId,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(android: details),
      payload: 'call:$alarmId',
    );
  }

  /// Best-effort runtime grants (notifications, exact alarms, full-screen intent).
  static Future<void> requestPermissions() async {
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.requestNotificationsPermission();
    await androidImpl?.requestExactAlarmsPermission();
    await androidImpl?.requestFullScreenIntentPermission();
  }

  static Future<void> cancelCall() => _plugin.cancel(id: callNotificationId);

  static Future<NotificationAppLaunchDetails?> appLaunchDetails() =>
      _plugin.getNotificationAppLaunchDetails();

  /// Parses a `call:N` payload to its alarm id; null otherwise.
  static int? parseAlarmId(String? payload) {
    if (payload == null || !payload.startsWith('call:')) return null;
    return int.tryParse(payload.substring(5));
  }
}

/// Background isolate tap handler (action buttons when app not foregrounded).
/// Must be top-level + vm:entry-point. Decline just clears the ring; answer is
/// handled on the next app launch via the launch payload.
@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse response) {
  if (response.actionId == 'decline') {
    Ringer.cancelCall();
  }
}
