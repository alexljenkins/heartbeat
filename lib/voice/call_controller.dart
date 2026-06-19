import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../config.dart';
import '../data/database.dart';
import '../objectives/prompt_builder.dart';
import 'audio_capture.dart';
import 'audio_playback.dart';
import 'gemini_live_client.dart';

enum CallState { connecting, listening, speaking, error, ended }

enum Speaker { user, model }

class TranscriptLine {
  TranscriptLine(this.speaker, this.text);
  final Speaker speaker;
  final String text;
}

/// Drives one live call: connects the socket, pumps mic up / audio down, tracks
/// turn state + transcript, and persists the transcript on hang up. A tool
/// handler (M4) can be injected to execute function calls against drift.
class CallController extends ChangeNotifier {
  CallController({
    required this.db,
    required this.callSessionId,
    required this.objectives,
    required this.apiKey,
    required this.model,
    required this.voice,
    this.memory,
    this.openGoals = const [],
    this.profile,
    this.nextCheckIn,
    this.tools = const [],
    this.toolHandler,
  });

  final AppDatabase db;
  final int callSessionId;
  final List<Objective> objectives;
  final String apiKey;
  final String model;
  final String voice;
  final String? memory;
  final List<Goal> openGoals;
  final Map<String, String>? profile;
  final String? nextCheckIn;
  final List<Map<String, dynamic>> tools;
  final Future<Map<String, dynamic>> Function(LiveFunctionCall call)? toolHandler;

  final AudioCapture _capture = AudioCapture();
  final AudioPlayback _playback = AudioPlayback();
  GeminiLiveClient? _client;

  CallState state = CallState.connecting;
  String? error;
  bool muted = false;
  final List<TranscriptLine> transcript = [];

  final StringBuffer _userBuf = StringBuffer();
  final StringBuffer _modelBuf = StringBuffer();
  bool _closed = false;
  bool _disposed = false;
  bool _reconnecting = false;
  int _reconnects = 0;
  static const int _maxReconnects = 5;

  Future<void> start() async {
    try {
      if (!await _capture.hasPermission()) {
        _fail('Microphone permission denied');
        return;
      }
      final client = GeminiLiveClient(
        apiKey: apiKey,
        model: model,
        voice: voice,
        systemInstruction: PromptBuilder.build(
          objectives,
          memory: memory,
          openGoals: openGoals,
          profile: profile,
          nextCheckIn: nextCheckIn,
        ),
        tools: tools,
      );
      _client = client;
      _wire(client);
      // Kick the WebSocket handshake first so it overlaps local setup.
      final connectFuture = client.openSocket();
      await _playback.setup();
      // Keep the screen on for the call so the foreground Activity (and thus mic
      // capture) survives — MVP stand-in for a microphone foreground service.
      await WakelockPlus.enable();
      await connectFuture;
      client.sendSetup();
      // Capture is always last so no audio precedes setup.
      await _capture.start((chunk) {
        if (!muted) client.sendAudio(chunk);
      });
    } catch (e) {
      _fail('$e');
    }
  }

  void _wire(GeminiLiveClient client) {
    client.onReady = () {
      _reconnects = 0; // healthy turn — don't let a long good call exhaust the cap
      _set(CallState.listening);
    };
    client.onAudio = (pcm) {
      _playback.feed(pcm);
      if (state != CallState.speaking) _set(CallState.speaking);
    };
    client.onInterrupted = () async {
      await _playback.flush();
      _flushModelLine();
      _set(CallState.listening);
    };
    client.onTurnComplete = () {
      _flushModelLine();
      _set(CallState.listening);
    };
    client.onInputTranscript = _userBuf.write;
    client.onOutputTranscript = (t) {
      _flushUserLine();
      _modelBuf.write(t);
    };
    client.onToolCall = _handleToolCall;
    client.onError = (e) => _handleConnectionLost('$e');
    client.onClose = () => _handleConnectionLost(null);
  }

  Future<void> _handleConnectionLost(String? error) async {
    if (_closed || _disposed || _reconnecting) return;
    final handle = _client?.resumeHandle;
    // Never established a resumable session (e.g. failed before setupComplete) -> real failure.
    if (handle == null || _reconnects >= _maxReconnects) {
      _fail(error ?? 'Call disconnected');
      return;
    }
    _reconnecting = true;
    _reconnects++;
    _set(CallState.connecting);
    try {
      await _client!.openSocket();
      _client!.sendSetup(resumeHandle: handle);
      // Leave the state on connecting; onReady flips to listening once the
      // resumed session actually returns setupComplete.
    } catch (e) {
      _fail('$e');
    } finally {
      _reconnecting = false;
    }
  }

  Future<void> _handleToolCall(List<LiveFunctionCall> calls) async {
    final responses = <Map<String, dynamic>>[];
    for (final c in calls) {
      Map<String, dynamic> result;
      try {
        result = toolHandler != null ? await toolHandler!(c) : {'ok': true};
      } catch (e) {
        result = {'error': '$e'};
      }
      responses.add({
        if (c.id != null) 'id': c.id,
        'name': c.name,
        'response': result,
      });
    }
    _client?.sendToolResponse(responses);
  }

  void toggleMute() {
    muted = !muted;
    if (!_disposed) notifyListeners();
  }

  Future<void> hangUp() async {
    if (_closed) return;
    _closed = true;
    _flushUserLine();
    _flushModelLine();
    await _capture.stop();
    await _client?.close();
    await _playback.dispose();
    await WakelockPlus.disable();
    await _persistTranscript();
    _set(CallState.ended);
  }

  Future<void> _persistTranscript() async {
    final text = transcript
        .map((l) =>
            '${l.speaker == Speaker.user ? 'You' : 'heartbeat'}: ${l.text}')
        .join('\n');
    await (db.update(db.callSessions)
          ..where((c) => c.id.equals(callSessionId)))
        .write(CallSessionsCompanion(
      endedAt: Value(DateTime.now()),
      transcript: Value(text),
    ));
  }

  void _flushUserLine() {
    final t = _userBuf.toString().trim();
    _userBuf.clear();
    if (t.isNotEmpty) {
      transcript.add(TranscriptLine(Speaker.user, t));
      if (!_disposed) notifyListeners();
    }
  }

  void _flushModelLine() {
    final t = _modelBuf.toString().trim();
    _modelBuf.clear();
    if (t.isNotEmpty) {
      transcript.add(TranscriptLine(Speaker.model, t));
      if (!_disposed) notifyListeners();
    }
  }

  void _set(CallState s) {
    if (_disposed || state == CallState.ended) return;
    state = s;
    notifyListeners();
  }

  void _fail(String message) {
    error = message;
    _set(CallState.error);
  }

  @override
  void dispose() {
    _disposed = true; // stop any in-flight teardown from notifying post-dispose
    hangUp();
    super.dispose();
  }
}
