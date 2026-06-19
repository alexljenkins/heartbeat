import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../data/database.dart';
import '../ui/home_screen.dart';
import '../ui/in_call_screen.dart';
import 'ringer.dart';

/// Full-screen "incoming call" shown over the lock screen (MainActivity has
/// showWhenLocked/turnScreenOn). Answer starts the call; decline clears the ring.
class IncomingCallScreen extends StatelessWidget {
  const IncomingCallScreen({super.key, required this.alarmId});

  /// Null / sentinel for the test ring (no backing alarm row).
  final int? alarmId;

  Future<Alarm?> _loadAlarm(AppDatabase db) async {
    final id = alarmId;
    if (id == null || id < 0) return null;
    return db.alarmById(id);
  }

  Future<void> _decline(BuildContext context) async {
    final navigator = Navigator.of(context);
    await Ringer.cancelCall();
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    }
  }

  Future<void> _answer(BuildContext context, Alarm? alarm) async {
    final db = context.read<AppDatabase>();
    final navigator = Navigator.of(context);
    await Ringer.cancelCall();
    final objectives = alarm?.objectives ?? '';
    final sessionId = await db.into(db.callSessions).insert(
          CallSessionsCompanion(
            alarmId: Value(alarm?.id),
            objective: Value(objectives),
          ),
        );
    navigator.pushReplacement(
      MaterialPageRoute(
        builder: (_) => InCallScreen(
          callSessionId: sessionId,
          objectives: Objective.parseList(objectives),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: FutureBuilder<Alarm?>(
          future: _loadAlarm(db),
          builder: (context, snapshot) {
            final alarm = snapshot.data;
            final caller =
                (alarm?.label.isNotEmpty ?? false) ? alarm!.label : 'heartbeat';
            final objectives = Objective.parseList(alarm?.objectives ?? '')
                .map((o) => o.label)
                .join(' · ');
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
              child: Column(
                children: [
                  const Spacer(),
                  Text('incoming call',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: scheme.onSurfaceVariant, letterSpacing: 2)),
                  const SizedBox(height: 16),
                  Text(caller,
                      style: Theme.of(context).textTheme.headlineLarge,
                      textAlign: TextAlign.center),
                  if (objectives.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(objectives,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                        textAlign: TextAlign.center),
                  ],
                  const Spacer(flex: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _CallButton(
                        icon: Icons.call_end,
                        color: scheme.error,
                        label: 'Decline',
                        onTap: () => _decline(context),
                      ),
                      _CallButton(
                        icon: Icons.call,
                        color: const Color(0xFF2E7D32),
                        label: 'Answer',
                        onTap: () => _answer(context, alarm),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Icon(icon, color: Colors.white, size: 32),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label),
      ],
    );
  }
}
