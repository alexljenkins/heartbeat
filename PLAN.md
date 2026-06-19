# MVP: `heartbeat` — voice-call planning alarm

## Context

Turn the core of `ideas/ai-daily-planning-caller` (your own IDEA.md, **not** the AI-researched
expansions/monetization) into a working MVP in a **new public repo** at `~/repos/heartbeat`.

The product: an alarm app where each alarm, instead of just buzzing, **rings you like an incoming
phone call**. You answer and a **live voice AI** runs a short conversation driven by objectives you
picked for that alarm — *plan the day / set goals / tick off tasks done / reflect on goals*. Tasks
and goals persist between calls; transcripts are saved and summarized into rolling memory so later
calls have context.

Decisions locked with you:
- **Scope = Lean core.** No Google Calendar. No on-device LLM (none exists for live voice).
- **Platform = Flutter** (Android target now, macOS later — your call over my native-Android rec).
- **License = PolyForm Small Business 1.0.0** (free under 100 people + ~$1M revenue; commercial
  license required above). Source-available, not OSI-"open source" — matches "free for small, paid
  for big".

Repo name: `heartbeat` (live at https://github.com/alexljenkins/heartbeat).

## Architecture

| Concern | Choice |
|---|---|
| Language/UI | Dart + Flutter, Material 3 |
| State | lightweight `provider` + `ChangeNotifier` services (no heavy framework) |
| DB | `drift` (SQLite, type-safe, cross-platform → macOS-ready) |
| Exact alarms | `android_alarm_manager_plus` (AlarmManager, fires when app killed) |
| "Call" ring | `flutter_local_notifications` with `fullScreenIntent: true` + looping ringtone |
| Mic capture | `record` → raw PCM16 @ 16 kHz stream |
| Voice playback | `flutter_pcm_sound` → raw PCM16 @ 24 kHz, low-latency feed callback |
| Voice brain | Gemini **Live API**, thin client over `web_socket_channel` |
| Secrets | `flutter_secure_storage` (user's own Gemini API key) |

**Gemini Live API**: `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key=…`
- Native-audio model in a constant (e.g. `gemini-2.5-flash-native-audio-preview-12-2025`; model
  IDs move — single source of truth).
- `BidiGenerateContentSetup`: model + `system_instruction` (objective + memory + open tasks/goals)
  + `generation_config{ response_modalities:["AUDIO"], speech_config:voice }` + `tools`.
- Up: `realtime_input` audio chunks (base64 PCM16 16k). Down: 24k PCM16 → `flutter_pcm_sound`.
- **Function-calling tools** are how objectives persist: `add_task`, `complete_task`, `set_goal`,
  `log_reflection` — app executes against `drift`, returns results so the convo reflects real state.

## File layout (new repo `~/repos/heartbeat`)
```
LICENSE.md                      # PolyForm Small Business 1.0.0 (canonical text)
README.md                       # what it is, license summary, setup (own API key), build
.gitignore                      # flutter default
lib/
  main.dart  app.dart
  data/        database.dart  daos/…           # drift: alarms, tasks, goals, call_sessions, memory_summaries
  alarms/      alarm_scheduler.dart  alarm_callback.dart   # schedule, reschedule-on-fire, reschedule-on-boot
  call/        incoming_call_screen.dart  ringer.dart      # full-screen answer/decline + ring loop
  voice/       gemini_live_client.dart  audio_capture.dart  audio_playback.dart  tools.dart
  objectives/  objectives.dart  prompt_builder.dart        # objective -> opening script + system prompt + enabled tools
  memory/      memory_store.dart  summarizer.dart          # tiered: recent verbatim + folded long-term blob
  settings/    settings_screen.dart  secrets.dart          # API key, voice/model pick
  ui/          home_screen.dart  alarm_edit_screen.dart  in_call_screen.dart  tasks_screen.dart
android/app/src/main/AndroidManifest.xml                   # permissions + FSI activity attrs (below)
```

**AndroidManifest essentials**: `USE_EXACT_ALARM`, `SCHEDULE_EXACT_ALARM`, `USE_FULL_SCREEN_INTENT`,
`POST_NOTIFICATIONS`, `RECORD_AUDIO`, `WAKE_LOCK`, `FOREGROUND_SERVICE`,
`FOREGROUND_SERVICE_MICROPHONE`, `RECEIVE_BOOT_COMPLETED`, `INTERNET`; FlutterActivity gets
`showWhenLocked`/`turnScreenOn`; `android_alarm_manager_plus` receivers + `rescheduleOnReboot`.

## Key gotchas (validated)
- Alarm callback runs in a **separate isolate** — no app state. Its only job: fire the FSI
  notification (the ring). Answering launches the app to the call screen with the alarm id.
- Weekday repeats: use `oneShotAt` and **reschedule the next occurrence on each fire** (periodic
  min-15-min + can be delayed/skipped is wrong for "7am Mon/Wed/Fri").
- Alarms cleared on reboot → `RECEIVE_BOOT_COMPLETED` + reschedule all enabled alarms on boot.
- Android 14+: `SCHEDULE_EXACT_ALARM` denied by default → declare `USE_EXACT_ALARM` (alarm-app
  category, auto-granted) and request at runtime as fallback. FSI needs `canUseFullScreenIntent()`
  check + settings deep-link fallback.

## Build order (milestones)
1. **Scaffold + repo + license**: `flutter create`, repo init at `~/repos/heartbeat`, PolyForm
   LICENSE.md, README, manifest permissions/FSI attrs, drift schema, settings screen (API key).
   → compiles, empty shell runs.
2. **Alarms + full-screen "call"**: alarm list + edit (time, weekday repeat, objective multi-select),
   scheduling + reschedule-on-fire + on-boot, FSI ring → incoming-call screen (answer/decline),
   "Test call now" debug trigger. → call screen rings on lock screen even when killed.
3. **Gemini Live voice core**: thin WS client (setup + AUDIO + voice), mic PCM up / `flutter_pcm_sound`
   down, barge-in/turn handling, in-call UI (status, mute, hang up), transcript capture.
   → answering = real live voice conversation.
4. **Objectives + tools + persistence**: objective→prompt/opening/enabled-tools map; function-calling
   tools wired to drift; tasks/goals screens. → objectives drive the convo and persist across calls.
5. **Tiered memory**: post-call save + Gemini summarize; recent verbatim + folded long-term; inject
   into next call's system prompt. → calls reference prior days.
6. **Verify + push**: build apk, run on the installed emulator, exercise the test-call flow; commit;
   `gh repo create heartbeat --public --source=. --push`.

## Verification
- `flutter analyze` clean; `flutter build apk --debug` succeeds (Flutter SDK installed during step 1;
  Android SDK + emulator already present locally).
- Launch installed Android emulator, `flutter install`, hit **"Test call now"** → confirm FSI
  call screen over lock screen, mic-permission flow, answer→in-call UI, alarm fires when app killed.
- **Live-voice E2E needs a real Gemini API key.** I can verify build + emulator + alarm→call flow
  without one. Full voice round-trip I'll either run with a key you drop in, or hand you the exact
  steps to run on your own device. (Will confirm which when I get there — not blocking the build.)

## Notes
- Implementation may fan out parallel sub-agents for independent leaf modules (license/README,
  alarm plumbing, voice client, drift layer), but I own the shared models/schema and integration so
  the app stays coherent.
- `idea-validation` repo is left untouched (its research folder is being filled by another process).

## Build status (2026-06-19)
- **Implemented:** milestones 1–5. `flutter analyze` clean, `flutter build apk --debug` green, unit
  tests pass. Objectives follow the 2026-06-18 refinement (morning goals → evening reflect + Monday
  weekly review; no tasks table) rather than the older 4-objective list above.
- **Verified at runtime?** Build + analyze + tests only. Live-voice E2E needs a real Gemini key and is
  best run on a physical Android device. Emulator FSI/exact-alarm behaviour is unreliable by design.
- **Adversarial review fixed:** barge-in hard-stop, one-shot self-disable, DST-safe scheduling,
  goal-match no-op on miss, dispose/notify guard, init/dispose socket+mic leak.

## Deferred (with trigger)
- **Microphone foreground service** — *trigger: before screen-off / phone-to-ear calls or any Play
  submission.* MVP keeps the call Activity foreground via a wakelock so mic capture survives; a real
  `foregroundServiceType=microphone` service is the production path (forge CRUCIBLE intent). FGS perms
  removed until the service exists.
