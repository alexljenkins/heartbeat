# Voice-latency backlog — deferred ideas

Internal backlog for **heartbeat** (Flutter/Android, live voice call over Gemini Live API,
model `gemini-2.5-flash-native-audio-preview-12-2025`). Captures latency ideas **not** implemented
yet. Pick up later. Grouped by tier.

---

## Done (context only)

Already shipped — listed so the deferred items below make sense:

- **Tier 0 — thinking off + parallel startup + VAD tune**
  - `thinkingBudget: 0` (disable model thinking).
  - Parallelize call startup; overlap the WS handshake with local setup.
  - VAD: `silenceDurationMs: 600`, `prefixPaddingMs: 300`.
- **Session resumption + auto-reconnect**
  - `sessionResumption` + `contextWindowCompression` (sliding window).
  - Capture `sessionResumptionUpdate.newHandle`.
  - Reconnect on unexpected drop.

---

## Tier 1 — small, mostly safe

### Pin mic chunk cadence
- **Files:** `lib/voice/audio_capture.dart`
- **Change:** in `RecordConfig`
  ```dart
  streamBufferSize: 3200, // ~100ms @ 16kHz mono PCM16 (32000 B/s)
  autoGain: false,        // AGC swallows speech onset
  ```
- **Impact:** removes hidden device-variable ~80-160ms input buffering; steadier turn detection.
- **Risk / why deferred:** `streamBufferSize` below device `getMinBufferSize()` is clamped up — the
  100ms target may not hold on some hardware. Log actual `chunk.length` on a real low-end device.
- **Effort:** trivial.

---

## Tier 2 — needs real-device testing

### voiceCommunication audio source (engage hardware AEC)
- **Files:** `lib/voice/audio_capture.dart`
- **Change:**
  ```dart
  androidConfig: AndroidRecordConfig(
    audioSource: AndroidAudioSource.voiceCommunication,
  ),
  // keep echoCancel: true
  ```
- **Impact:** makes hardware AEC actually engage for barge-in. Default `MIC` source often makes AEC
  a no-op.
- **Risk / why deferred:** device-dependent behavior; must validate on real hardware.
- **Effort:** trivial-small.

### Bound buffered playback audio
- **Files:** `lib/voice/audio_playback.dart`
- **Problem today:** every server chunk is pumped straight into `flutter_pcm_sound`'s **unbounded**
  native queue. A barge-in can leave **seconds** of model audio playing over the user (and `flush()`
  does `release() + setup()` just to clear it).
- **Change:** hold server chunks in the Dart `_queue`; feed native only ~2x the feed threshold
  ahead, driven by the existing `_onFeed(remainingFrames)` low-water callback. Caps in-flight native
  audio to ~100-200ms.
  - **KEEP** the existing `release() + setup()` `flush()` — it is the ONLY API that clears native
    audio (the plugin has no clear/stop).
  - **Do NOT** lower `setFeedThreshold` (low-water mark, not a startup gate; lowering causes
    underruns).
- **Impact:** barge-in stops the model near-instantly instead of letting seconds of buffered audio
  play through.
- **Risk / why deferred:** underrun on low-RAM target; test on hardware.
- **Effort:** small-medium.

### Plugin fork for PERFORMANCE_MODE_LOW_LATENCY (AAudio/Oboe)
- **Files:** fork of `flutter_pcm_sound` (3.3.3 builds a plain `AudioTrack`: `MODE_STREAM`,
  `mMinBufferSize`, no low-latency mode).
- **Change:** add
  ```java
  .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
  ```
- **Impact:** ~50-150ms off first-audio warmup on devices that honor it (best-effort, often ignored).
- **Risk / why deferred:** maintaining a plugin fork; best-effort gain.
- **Effort:** medium + ongoing maintenance.

### Pre-warm socket at Answer
- **Files:** `lib/call/incoming_call_screen.dart`
- **Change:** in `_answer`, kick `client.openSocket()` (no `await`) and pass a `prewarmedClient` into
  `InCallScreen` so the handshake overlaps the route push + first build. Reuses the existing
  `openSocket()` / `sendSetup()` split.
  - **MUST** dispose the orphan socket if the user backs out before `start()` (billing).
- **Impact:** ~150-400ms — but NOT additive to Tier-0 parallel-startup beyond what the route
  transition exceeds the local reads.
- **Risk / why deferred:** orphan-socket billing leak if back-out path is missed; marginal stacking
  with Tier 0.
- **Effort:** medium.

### Network / transport diagnosis
- **Files:** none (diagnosis first). Likely transport config + manifest/service.
- **Investigate:**
  - which region `generativelanguage.googleapis.com` resolves to + RTT on cellular;
  - verify `TCP_NODELAY` on the underlying socket (small 100ms frames are exactly what Nagle delays
    ~40ms);
  - confirm the call runs in a foreground service with `FOREGROUND_SERVICE_MICROPHONE` + audio focus
    (without it Android can throttle mic/playback threads, esp. on low-RAM devices).
- **Impact:** potentially the largest **flat per-turn tax** of anything here.
- **Risk / why deferred:** needs on-device/on-network measurement before any change.
- **Effort:** cheap to diagnose, potentially large payoff.

---

## DO NOT DO (record so nobody regresses)

- **Don't lower `setFeedThreshold`** — low-water mark, not a startup gate → underruns, no win.
- **Don't move base64/jsonEncode off the UI isolate** — a ~3.2KB chunk / 100ms is tens of
  microseconds; an isolate hop ADDS latency.
- **Don't trim the ~1-2KB system instruction** — not on the first-audio critical path; risks losing
  onboarding/sign-off behavior.
- **Don't use the "cheap clear" barge-in flush** — native queue is unbounded → model talks over the
  user for seconds. Keep `release() + setup()`.
- **Don't drop `silenceDurationMs` below 500ms** or add `END_SENSITIVITY_HIGH` for a reflective app —
  fragments audio / talks over deliberate pauses.
- **Swap to `gemini-3.1-flash-live-preview` = GATED EXPERIMENT, not a default** — lower latency but
  loses affective/warm voice + proactive audio, possibly a different voice set, and uses
  `thinkingLevel` (not `thinkingBudget`) so it CONFLICTS with the Tier-0 thinking-off change. Must
  re-test `set_goal` / `remember` tool-calling.
