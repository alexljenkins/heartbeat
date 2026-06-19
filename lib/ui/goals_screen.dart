import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';

/// Read/verify what the calls persisted: goals (by status) and reflections.
class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Goals & reflections'),
          bottom: const TabBar(
            tabs: [Tab(text: 'Goals'), Tab(text: 'Reflections')],
          ),
        ),
        body: TabBarView(
          children: [_GoalsTab(db: db), _ReflectionsTab(db: db)],
        ),
      ),
    );
  }
}

class _GoalsTab extends StatelessWidget {
  const _GoalsTab({required this.db});
  final AppDatabase db;

  Color _statusColor(BuildContext context, String status) {
    final scheme = Theme.of(context).colorScheme;
    return switch (status) {
      'met' => const Color(0xFF2E7D32),
      'missed' => scheme.error,
      'dropped' => scheme.onSurfaceVariant,
      _ => scheme.primary,
    };
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Goal>>(
      stream: db.watchGoals(),
      builder: (context, snapshot) {
        final goals = snapshot.data ?? const <Goal>[];
        if (goals.isEmpty) {
          return const _Empty('No goals yet — they get set on a call.');
        }
        return ListView.separated(
          itemCount: goals.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final g = goals[i];
            return ListTile(
              title: Text(g.title),
              subtitle: Text('${g.horizon} · ${g.status}'),
              leading: Icon(Icons.circle,
                  size: 12, color: _statusColor(context, g.status)),
              trailing: PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'delete') {
                    db.deleteGoal(g.id);
                  } else {
                    db.setGoalStatus(g.id, v);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'active', child: Text('Mark active')),
                  PopupMenuItem(value: 'met', child: Text('Mark met')),
                  PopupMenuItem(value: 'missed', child: Text('Mark missed')),
                  PopupMenuItem(value: 'dropped', child: Text('Drop')),
                  PopupMenuDivider(),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _ReflectionsTab extends StatelessWidget {
  const _ReflectionsTab({required this.db});
  final AppDatabase db;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Reflection>>(
      stream: db.watchRecentReflections(),
      builder: (context, snapshot) {
        final items = snapshot.data ?? const <Reflection>[];
        if (items.isEmpty) {
          return const _Empty('No reflections yet — they come from calls.');
        }
        return ListView.separated(
          itemCount: items.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final r = items[i];
            final d = r.createdAt;
            final date =
                '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
            return ListTile(
              title: Text(r.content),
              subtitle: Text('${r.kind} · $date'),
            );
          },
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.message);
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(message,
            textAlign: TextAlign.center,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ),
    );
  }
}
