import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../alarms/alarm_scheduler.dart';
import '../config.dart';
import '../data/database.dart';

const _weekdayShort = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

class AlarmEditScreen extends StatefulWidget {
  const AlarmEditScreen({super.key, this.alarm});

  /// Null = creating a new alarm.
  final Alarm? alarm;

  @override
  State<AlarmEditScreen> createState() => _AlarmEditScreenState();
}

class _AlarmEditScreenState extends State<AlarmEditScreen> {
  late TimeOfDay _time;
  late int _weekdays;
  late Set<Objective> _objectives;
  late TextEditingController _labelCtrl;

  AppDatabase get _db => context.read<AppDatabase>();

  @override
  void initState() {
    super.initState();
    final a = widget.alarm;
    _time = a != null
        ? TimeOfDay(hour: a.hour, minute: a.minute)
        : const TimeOfDay(hour: 7, minute: 0);
    _weekdays = a?.weekdays ?? 0;
    _objectives = a != null
        ? Objective.parseList(a.objectives).toSet()
        : {Objective.morningGoals};
    _labelCtrl = TextEditingController(text: a?.label ?? '');
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  void _toggleDay(int i) {
    setState(() => _weekdays ^= (1 << i));
  }

  Future<void> _save() async {
    final companion = AlarmsCompanion(
      label: Value(_labelCtrl.text.trim()),
      hour: Value(_time.hour),
      minute: Value(_time.minute),
      weekdays: Value(_weekdays),
      enabled: const Value(true),
      objectives: Value(Objective.encodeList(_objectives.toList())),
    );

    int id;
    if (widget.alarm == null) {
      id = await _db.insertAlarm(companion);
    } else {
      id = widget.alarm!.id;
      await (_db.update(_db.alarms)..where((a) => a.id.equals(id)))
          .write(companion);
      await AlarmScheduler.cancel(id);
    }
    final saved = await _db.alarmById(id);
    if (saved != null && saved.enabled) {
      await AlarmScheduler.schedule(saved);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final id = widget.alarm!.id;
    await AlarmScheduler.cancel(id);
    await _db.deleteAlarm(id);
    if (mounted) Navigator.of(context).pop();
  }

  Widget _dayToggle(int i) {
    final cs = Theme.of(context).colorScheme;
    final selected = _weekdays & (1 << i) != 0;
    return InkWell(
      onTap: () => _toggleDay(i),
      customBorder: const CircleBorder(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected ? cs.primary : Colors.transparent,
          border: selected ? null : Border.all(color: cs.outline),
        ),
        alignment: Alignment.center,
        child: Text(
          _weekdayShort[i],
          style: TextStyle(
            color: selected ? cs.onPrimary : cs.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.alarm != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit alarm' : 'New alarm'),
        actions: [
          if (editing)
            IconButton(
                icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: TextButton(
              onPressed: _pickTime,
              child: Text(
                _time.format(context),
                style: Theme.of(context).textTheme.displayMedium,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Repeat', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 7; i++) _dayToggle(i),
            ],
          ),
          Text(
            _weekdays == 0 ? 'Once' : 'Weekly on selected days',
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12),
          ),
          const SizedBox(height: 24),
          Text('What this call is for',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final o in Objective.values)
                FilterChip(
                  label: Text(o.label),
                  selected: _objectives.contains(o),
                  onSelected: (sel) => setState(() {
                    sel ? _objectives.add(o) : _objectives.remove(o);
                  }),
                ),
            ],
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _labelCtrl,
            decoration: const InputDecoration(
              labelText: 'Caller name (optional)',
              border: OutlineInputBorder(),
              hintText: 'e.g. Morning check-in',
            ),
          ),
          const SizedBox(height: 32),
          FilledButton(
            onPressed: _objectives.isEmpty ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
