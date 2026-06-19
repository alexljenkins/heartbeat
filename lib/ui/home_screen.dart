import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../alarms/alarm_scheduler.dart';
import '../config.dart';
import '../data/database.dart';
import '../settings/settings_screen.dart';
import 'alarm_edit_screen.dart';
import 'goals_screen.dart';

const _weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _two(int n) => n.toString().padLeft(2, '0');

String repeatLabel(int mask) {
  if (mask == 0) return 'Once';
  final days = [
    for (var i = 0; i < 7; i++)
      if (mask & (1 << i) != 0) _weekdayNames[i],
  ];
  if (days.length == 7) return 'Every day';
  return days.join(' ');
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('heartbeat'),
        actions: [
          IconButton(
            tooltip: 'Goals & reflections',
            icon: const Icon(Icons.flag_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const GoalsScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Test call now',
            icon: const Icon(Icons.phone_in_talk),
            onPressed: () async {
              await AlarmScheduler.scheduleTestCall();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Ringing in 3s — lock your screen to test'),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: StreamBuilder<List<Alarm>>(
        stream: db.watchAlarms(),
        builder: (context, snapshot) {
          final alarms = snapshot.data ?? const <Alarm>[];
          if (alarms.isEmpty) return const _EmptyState();
          return ListView.separated(
            itemCount: alarms.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) => _AlarmTile(alarm: alarms[i]),
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const AlarmEditScreen()),
        ),
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.phone_in_talk,
                size: 56, color: muted.withValues(alpha: 0.4)),
            const SizedBox(height: 16),
            Text(
              'No alarms yet.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              "When one's set, it rings you like a call.",
              style: TextStyle(color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlarmTile extends StatelessWidget {
  const _AlarmTile({required this.alarm});

  final Alarm alarm;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final objectives = Objective.parseList(alarm.objectives)
        .map((o) => o.label)
        .join(', ');
    return ListTile(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => AlarmEditScreen(alarm: alarm)),
      ),
      title: Text(
        '${_two(alarm.hour)}:${_two(alarm.minute)}',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      subtitle: Text(
        [
          repeatLabel(alarm.weekdays),
          if (objectives.isNotEmpty) objectives,
        ].join(' · '),
      ),
      trailing: Switch(
        value: alarm.enabled,
        onChanged: (v) async {
          await db.setAlarmEnabled(alarm.id, v);
          if (v) {
            final fresh = await db.alarmById(alarm.id);
            if (fresh != null) await AlarmScheduler.schedule(fresh);
          } else {
            await AlarmScheduler.cancel(alarm.id);
          }
        },
      ),
    );
  }
}
