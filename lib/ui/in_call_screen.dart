import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../alarms/alarm_scheduler.dart';
import '../config.dart';
import '../data/database.dart';
import '../memory/memory_store.dart';
import '../objectives/tools.dart';
import '../settings/secrets.dart';
import '../settings/settings_screen.dart';
import '../voice/call_controller.dart';

/// The live-voice call. Loads the user's key/voice, opens the Live socket via
/// [CallController], and shows status + a running transcript + mute / hang up.
class InCallScreen extends StatefulWidget {
  const InCallScreen({
    super.key,
    required this.callSessionId,
    required this.objectives,
  });

  final int callSessionId;
  final List<Objective> objectives;

  @override
  State<InCallScreen> createState() => _InCallScreenState();
}

class _InCallScreenState extends State<InCallScreen> {
  CallController? _controller;
  MemoryService? _memory;
  bool _loading = true;
  bool _missingKey = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final secrets = context.read<Secrets>();
    final db = context.read<AppDatabase>();
    final apiKey = await secrets.apiKey();
    if (apiKey == null || apiKey.isEmpty) {
      if (mounted) {
        setState(() {
          _missingKey = true;
          _loading = false;
        });
      }
      return;
    }
    // Independent secrets reads — gather concurrently (same type, destructure).
    final [model, voice] = await Future.wait([secrets.model(), secrets.voice()]);
    final memory = MemoryService(db, apiKey); // uses the text model by default
    _memory = memory;
    // Independent local reads — kick off together, then await as one batch.
    final openGoalsF = db.activeGoals();
    final profileF = memory.loadProfile();
    final memoryContextF = memory.buildContext();
    final nextCheckInF = _computeNextCheckIn(db);
    await Future.wait([openGoalsF, profileF, memoryContextF, nextCheckInF]);
    final openGoals = await openGoalsF;
    final profile = await profileF;
    final memoryContext = await memoryContextF;
    final nextCheckIn = await nextCheckInF;
    final controller = CallController(
      db: db,
      callSessionId: widget.callSessionId,
      objectives: widget.objectives,
      apiKey: apiKey,
      model: model ?? kGeminiLiveModel,
      voice: voice ?? kDefaultVoice,
      memory: memoryContext,
      openGoals: openGoals,
      profile: profile,
      nextCheckIn: nextCheckIn,
      tools: ToolKit.declarationsFor(widget.objectives),
      toolHandler: (call) => ToolKit.execute(db, memory, call),
    )..addListener(_onChange);
    // Assign the field BEFORE start() so dispose() can always tear it down. If
    // the screen unmounted during the awaits above, kill the controller now —
    // otherwise start() would open an orphaned socket + mic with no UI.
    _controller = controller;
    if (!mounted) {
      controller.dispose();
      return;
    }
    setState(() => _loading = false);
    await controller.start();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  /// Soonest enabled alarm strictly in the future, excluding the one backing
  /// this call (if any), formatted human-friendly for speech — or null.
  Future<String?> _computeNextCheckIn(AppDatabase db) async {
    final session = await db.callSessionById(widget.callSessionId);
    final currentAlarmId = session?.alarmId;
    final now = DateTime.now();
    DateTime? soonest;
    for (final a in await db.enabledAlarms()) {
      if (currentAlarmId != null && a.id == currentAlarmId) continue;
      final next = AlarmScheduler.nextOccurrence(a, after: now);
      if (!next.isAfter(now)) continue;
      if (soonest == null || next.isBefore(soonest)) soonest = next;
    }
    if (soonest == null || !mounted) return null;
    return _formatForSpeech(soonest, now);
  }

  String _formatForSpeech(DateTime when, DateTime now) {
    final time = TimeOfDay.fromDateTime(when).format(context);
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(when.year, when.month, when.day);
    final daysAhead = day.difference(today).inDays;
    final String dayWord;
    if (daysAhead == 0) {
      dayWord = 'today';
    } else if (daysAhead == 1) {
      dayWord = 'tomorrow';
    } else {
      const names = [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      dayWord = names[when.weekday - 1];
    }
    return '$dayWord at $time';
  }

  Future<void> _hangUp() async {
    final memory = _memory;
    await _controller?.hangUp();
    // Fire-and-forget: summarize the just-saved transcript into rolling memory.
    memory?.ingestCall(widget.callSessionId, widget.objectives);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _controller?.removeListener(_onChange);
    _controller?.dispose();
    super.dispose();
  }

  String _statusLabel(CallState s) => switch (s) {
        CallState.connecting => 'Connecting…',
        CallState.listening => 'Listening…',
        CallState.speaking => 'Speaking…',
        CallState.error => 'Problem',
        CallState.ended => 'Call ended',
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _missingKey
                  ? _MissingKey(onHangUp: _hangUp)
                  : _buildCall(context, scheme),
        ),
      ),
    );
  }

  Widget _buildCall(BuildContext context, ColorScheme scheme) {
    final c = _controller!;
    return Column(
      children: [
        const SizedBox(height: 8),
        Text(_statusLabel(c.state),
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: scheme.onSurfaceVariant, letterSpacing: 1)),
        if (c.state == CallState.error && c.error != null) ...[
          const SizedBox(height: 8),
          Text(c.error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.error)),
        ],
        const SizedBox(height: 16),
        Expanded(child: _Transcript(lines: c.transcript)),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton.filledTonal(
              isSelected: c.muted,
              onPressed: c.toggleMute,
              icon: Icon(c.muted ? Icons.mic_off : Icons.mic),
            ),
            FloatingActionButton(
              heroTag: 'hangup',
              backgroundColor: scheme.error,
              onPressed: _hangUp,
              child: const Icon(Icons.call_end, color: Colors.white),
            ),
            const SizedBox(width: 48),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _Transcript extends StatelessWidget {
  const _Transcript({required this.lines});

  final List<TranscriptLine> lines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (lines.isEmpty) {
      return Center(
        child: Icon(Icons.graphic_eq, size: 64, color: scheme.primary),
      );
    }
    return ListView.builder(
      reverse: true,
      itemCount: lines.length,
      itemBuilder: (_, i) {
        final line = lines[lines.length - 1 - i];
        final isUser = line.speaker == Speaker.user;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment:
                isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Text(isUser ? 'You' : 'heartbeat',
                  style: TextStyle(
                      fontSize: 11, color: scheme.onSurfaceVariant)),
              Text(line.text),
            ],
          ),
        );
      },
    );
  }
}

class _MissingKey extends StatelessWidget {
  const _MissingKey({required this.onHangUp});

  final VoidCallback onHangUp;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.key_off, size: 48),
          const SizedBox(height: 16),
          const Text('Add your Gemini API key in Settings to take calls.',
              textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
            child: const Text('Open settings'),
          ),
          TextButton(onPressed: onHangUp, child: const Text('Hang up')),
        ],
      ),
    );
  }
}
