import 'dart:convert';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../config.dart';

/// A function call the model wants the app to run.
class LiveFunctionCall {
  LiveFunctionCall(this.id, this.name, this.args);
  final String? id;
  final String name;
  final Map<String, dynamic> args;
}

/// Thin client over the Gemini Live BidiGenerateContent WebSocket. Owns the
/// socket + framing only; audio capture/playback and turn state live elsewhere.
/// One top-level JSON field per message (setup / realtimeInput / toolResponse
/// out; setupComplete / serverContent / toolCall / goAway in).
class GeminiLiveClient {
  GeminiLiveClient({
    required this.apiKey,
    required this.model,
    required this.voice,
    required this.systemInstruction,
    this.tools = const [],
  });

  final String apiKey;
  final String model;
  final String voice;
  final String systemInstruction;
  final List<Map<String, dynamic>> tools;

  WebSocketChannel? _channel;

  /// Session-resumption handle from the server; used to resume across reconnects.
  String? resumeHandle;

  // Callbacks wired by the controller.
  void Function()? onReady;
  void Function(Uint8List pcm24k)? onAudio;
  void Function(String text)? onOutputTranscript;
  void Function(String text)? onInputTranscript;
  void Function(List<LiveFunctionCall> calls)? onToolCall;
  void Function()? onInterrupted;
  void Function()? onTurnComplete;
  void Function(Object error)? onError;
  void Function()? onClose;

  Future<void> openSocket() async {
    final uri = Uri.parse('$kGeminiLiveWsBase?key=$apiKey');
    final channel = WebSocketChannel.connect(uri);
    _channel = channel;
    await channel.ready;
    channel.stream.listen(
      _onMessage,
      onError: (Object e) => onError?.call(e),
      onDone: () => onClose?.call(),
      cancelOnError: true,
    );
  }

  void sendSetup({String? resumeHandle}) {
    if (_channel == null) return;
    _send({
      'setup': {
        'model': 'models/$model',
        'generationConfig': {
          'responseModalities': ['AUDIO'],
          'speechConfig': {
            'voiceConfig': {
              'prebuiltVoiceConfig': {'voiceName': voice},
            },
          },
          'thinkingConfig': {'thinkingBudget': 0},
        },
        'systemInstruction': {
          'parts': [
            {'text': systemInstruction},
          ],
        },
        if (tools.isNotEmpty) 'tools': tools,
        'realtimeInputConfig': {
          'automaticActivityDetection': {
            'silenceDurationMs': kVadSilenceMs,
            'prefixPaddingMs': kVadPrefixMs,
          },
        },
        if (resumeHandle != null)
          'sessionResumption': {'handle': resumeHandle}
        else
          'sessionResumption': <String, dynamic>{},
        'contextWindowCompression': {
          'slidingWindow': {'targetTokens': kContextTargetTokens},
        },
        'inputAudioTranscription': <String, dynamic>{},
        'outputAudioTranscription': <String, dynamic>{},
      },
    });
  }

  void sendAudio(Uint8List pcm16k) {
    _send({
      'realtimeInput': {
        'audio': {
          'mimeType': 'audio/pcm;rate=$kInputSampleRate',
          'data': base64Encode(pcm16k),
        },
      },
    });
  }

  /// Each entry: {id, name, response: {...}}.
  void sendToolResponse(List<Map<String, dynamic>> responses) {
    _send({
      'toolResponse': {'functionResponses': responses},
    });
  }

  Future<void> close() async {
    await _channel?.sink.close();
    _channel = null;
  }

  void _send(Map<String, dynamic> message) {
    _channel?.sink.add(jsonEncode(message));
  }

  void _onMessage(dynamic data) {
    final text = data is String ? data : utf8.decode(data as List<int>);
    final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(text) as Map<String, dynamic>;
    } catch (e) {
      onError?.call(e);
      return;
    }
    if (msg.containsKey('setupComplete')) {
      onReady?.call();
    }
    final sru = msg['sessionResumptionUpdate'] as Map<String, dynamic>?;
    if (sru != null && sru['resumable'] == true) {
      resumeHandle = sru['newHandle'] as String?;
    }
    if (msg['serverContent'] != null) {
      _handleServerContent(msg['serverContent'] as Map<String, dynamic>);
    }
    if (msg['toolCall'] != null) {
      _handleToolCall(msg['toolCall'] as Map<String, dynamic>);
    }
    if (msg.containsKey('goAway')) {
      onClose?.call();
    }
  }

  void _handleServerContent(Map<String, dynamic> sc) {
    if (sc['interrupted'] == true) onInterrupted?.call();

    final modelTurn = sc['modelTurn'] as Map<String, dynamic>?;
    if (modelTurn != null) {
      final parts = modelTurn['parts'] as List<dynamic>? ?? const [];
      for (final part in parts) {
        final p = part as Map<String, dynamic>;
        final inline = p['inlineData'] as Map<String, dynamic>?;
        final data = inline?['data'] as String?;
        if (data != null) onAudio?.call(base64Decode(data));
      }
    }

    final out = sc['outputTranscription'] as Map<String, dynamic>?;
    final outText = out?['text'] as String?;
    if (outText != null && outText.isNotEmpty) onOutputTranscript?.call(outText);

    final inp = sc['inputTranscription'] as Map<String, dynamic>?;
    final inText = inp?['text'] as String?;
    if (inText != null && inText.isNotEmpty) onInputTranscript?.call(inText);

    if (sc['turnComplete'] == true) onTurnComplete?.call();
  }

  void _handleToolCall(Map<String, dynamic> tc) {
    final raw = tc['functionCalls'] as List<dynamic>? ?? const [];
    final calls = [
      for (final c in raw)
        LiveFunctionCall(
          (c as Map<String, dynamic>)['id'] as String?,
          c['name'] as String,
          (c['args'] as Map<String, dynamic>?) ?? const {},
        ),
    ];
    if (calls.isNotEmpty) onToolCall?.call(calls);
  }
}
