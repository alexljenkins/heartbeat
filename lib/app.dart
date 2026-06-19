import 'package:flutter/material.dart';

import 'call/incoming_call_screen.dart';
import 'ui/home_screen.dart';

class HeartbeatApp extends StatelessWidget {
  const HeartbeatApp({
    super.key,
    this.navigatorKey,
    this.initialCallAlarmId,
  });

  final GlobalKey<NavigatorState>? navigatorKey;

  /// Non-null when cold-launched by the full-screen ring → open straight into
  /// the incoming-call screen for this alarm id (−1 = test ring).
  final int? initialCallAlarmId;

  static const String callRoute = '/call';

  // "Quiet journal" identity (Alex's SURFACE pick): reflective/editorial, not
  // dialer-mimicry. Muted ink seed, low chrome, system light/dark.
  static const Color _ink = Color(0xFF6F5B45); // warm sepia ink

  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _ink,
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        elevation: 0,
        centerTitle: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'heartbeat',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: initialCallAlarmId != null
          ? IncomingCallScreen(alarmId: initialCallAlarmId)
          : const HomeScreen(),
      onGenerateRoute: (settings) {
        if (settings.name == callRoute) {
          final alarmId = settings.arguments as int?;
          return MaterialPageRoute(
            builder: (_) => IncomingCallScreen(alarmId: alarmId),
          );
        }
        return null;
      },
    );
  }
}
