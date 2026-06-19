import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';

import '../config.dart';

/// Low-latency playback of the model's 24 kHz PCM16 down-stream. flutter_pcm_sound
/// pulls via a feed callback when its buffer runs low; we hold pending audio in a
/// Dart queue so barge-in can [flush] it instantly (the plugin has no native
/// clear, but its buffer stays small via the feed threshold so it drains fast).
class AudioPlayback {
  final Queue<Uint8List> _queue = Queue<Uint8List>();
  bool _setup = false;
  bool _feeding = false;
  bool _resetting = false;

  Future<void> setup() async {
    if (_setup) return;
    await FlutterPcmSound.setup(
      sampleRate: kOutputSampleRate,
      channelCount: 1,
    );
    FlutterPcmSound.setFeedThreshold(kOutputSampleRate ~/ 10); // ~100ms
    FlutterPcmSound.setFeedCallback(_onFeed);
    _setup = true;
  }

  /// Enqueue a server audio chunk; kick playback if idle.
  void feed(Uint8List pcm24k) {
    if (pcm24k.isEmpty || _resetting) return;
    _queue.add(pcm24k);
    if (!_feeding) _pump();
  }

  /// Barge-in: drop queued audio AND hard-stop what's already in the native
  /// buffer. flutter_pcm_sound has no clear, so release()+setup() is the only way
  /// to actually silence the model mid-utterance. Runs in the post-interrupt gap
  /// before the user's turn, so it never cuts wanted audio.
  Future<void> flush() async {
    _queue.clear();
    if (!_setup || _resetting) return;
    _resetting = true;
    try {
      FlutterPcmSound.setFeedCallback(null);
      await FlutterPcmSound.release();
      await FlutterPcmSound.setup(
        sampleRate: kOutputSampleRate,
        channelCount: 1,
      );
      FlutterPcmSound.setFeedThreshold(kOutputSampleRate ~/ 10);
      FlutterPcmSound.setFeedCallback(_onFeed);
      _feeding = false;
    } finally {
      _resetting = false;
    }
  }

  void _onFeed(int remainingFrames) => _pump();

  void _pump() {
    if (_queue.isEmpty) {
      _feeding = false;
      return;
    }
    _feeding = true;
    final chunk = _queue.removeFirst();
    FlutterPcmSound.feed(PcmArrayInt16(bytes: ByteData.sublistView(chunk)));
  }

  Future<void> dispose() async {
    _queue.clear();
    if (_setup) {
      FlutterPcmSound.setFeedCallback(null);
      await FlutterPcmSound.release();
      _setup = false;
    }
  }
}
