import 'dart:async';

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
  if (mask == 31) return 'Weekdays'; // Mon-Fri (bits 0..4)
  if (mask == 96) return 'Weekends'; // Sat+Sun (bits 5..6)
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
          return Column(
            children: [
              _CountdownBanner(alarms: alarms),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: alarms.length,
                  itemBuilder: (_, i) => _AlarmTile(alarm: alarms[i]),
                ),
              ),
            ],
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
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final objectives = Objective.parseList(alarm.objectives)
        .map((o) => o.label)
        .join(', ');
    final hasLabel = alarm.label.trim().isNotEmpty;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => AlarmEditScreen(alarm: alarm)),
        ),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '${_two(alarm.hour)}:${_two(alarm.minute)}',
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w300,
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasLabel) ...[
                      Text(
                        alarm.label,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      repeatLabel(alarm.weekdays),
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                    ),
                    if (objectives.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        objectives,
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Switch(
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
            ],
          ),
        ),
      ),
    );
  }
}

class _CountdownBanner extends StatefulWidget {
  const _CountdownBanner({required this.alarms});

  final List<Alarm> alarms;

  @override
  State<_CountdownBanner> createState() => _CountdownBannerState();
}

class _CountdownBannerState extends State<_CountdownBanner> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  DateTime? _nextTarget() {
    DateTime? target;
    for (final alarm in widget.alarms) {
      if (!alarm.enabled) continue;
      final next = AlarmScheduler.nextOccurrence(alarm);
      if (target == null || next.isBefore(target)) target = next;
    }
    return target;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final target = _nextTarget();

    Widget content;
    if (target == null) {
      content = Text(
        'No upcoming calls',
        style: theme.textTheme.titleLarge?.copyWith(color: muted),
      );
    } else {
      var remaining = target.difference(DateTime.now());
      if (remaining.isNegative) remaining = Duration.zero;
      final hours = remaining.inHours;
      final minutes = remaining.inMinutes % 60;
      final seconds = remaining.inSeconds % 60;
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RichText(
            text: TextSpan(
              style: theme.textTheme.displayMedium?.copyWith(
                fontWeight: FontWeight.w300,
                color: theme.colorScheme.onSurface,
              ),
              children: [
                TextSpan(text: '${hours}h '),
                TextSpan(text: '${_two(minutes)}m'),
                TextSpan(
                  text: ' ${_two(seconds)}s',
                  style: theme.textTheme.titleMedium?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'until your next call',
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        ],
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      alignment: Alignment.center,
      child: content,
    );
  }
}
