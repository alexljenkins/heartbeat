import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';

import '../config.dart';

/// Mic → raw PCM16 mono @ 16 kHz stream, the format the Live API expects up.
/// Echo-cancel + noise-suppress on so the model doesn't hear its own playback.
class AudioCapture {
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _sub;

  Future<bool> hasPermission() => _recorder.hasPermission();

  Future<void> start(void Function(Uint8List chunk) onChunk) async {
    final stream = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: kInputSampleRate,
        numChannels: 1,
        echoCancel: true,
        noiseSuppress: true,
        autoGain: true,
      ),
    );
    _sub = stream.listen(onChunk);
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    if (await _recorder.isRecording()) await _recorder.stop();
  }

  Future<void> dispose() async {
    await stop();
    await _recorder.dispose();
  }
}
