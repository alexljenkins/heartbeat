# heartbeat

An alarm app where each alarm, instead of buzzing, **rings you like an incoming phone call**. You
answer and a **live voice AI** runs a short conversation driven by objectives you picked for that
alarm — *plan the day / set goals / tick off tasks done / reflect on goals*. Tasks and goals persist
between calls; transcripts are saved and summarized into rolling memory so later calls have context.

Built with Flutter (Android target now, macOS later). Voice brain is the Gemini Live API, using your
own API key.

The full MVP plan lives in [`PLAN.md`](PLAN.md).

## Status

MVP implemented (milestones 1–5 of [`PLAN.md`](PLAN.md)): scheduled alarms that ring full-screen
like a call, a live Gemini-voice conversation on answer, function-tools that persist goals &
reflections to a local `drift` DB, and tiered rolling memory injected into later calls. `flutter
analyze` is clean and `flutter build apk --debug` succeeds.

**Objectives** follow the refined taxonomy: morning *set goals for the day* → evening *reflect on
how they went*, plus a Monday *weekly review*. The live-voice round-trip requires your own Gemini
API key and is best verified on a physical Android device.

## Setup

- Flutter SDK + Android SDK (Java 17). Android `compileSdk`/`targetSdk` 36, `minSdk` 26.
- Drop your own **Gemini API key** in the app's Settings screen (stored via `flutter_secure_storage`).
- Build: `flutter build apk --debug`. Run: `flutter install` (or `flutter run`) on a device/emulator,
  then use **Test call now** on the home screen to exercise the ring → answer flow.

### Low-memory note

The Flutter template ships an 8 GB Gradle heap and the Android 35+ emulator forces a 4 GB guest;
on a tight machine that combination OOMs. This repo caps the Gradle heap and disables the lingering
daemon in [`android/gradle.properties`](android/gradle.properties). Run heavy builds with the
emulator off, and prefer a physical device for the full-screen-intent / exact-alarm behaviour
(emulators emulate those poorly).

## License

Source-available under the **PolyForm Small Business License 1.0.0** — see [`LICENSE.md`](LICENSE.md).

Free to use for any individual or business under **100 employees** and **under $1,000,000 USD** in
total annual revenue. Above either threshold, a commercial license is required. This is
source-available, not OSI "open source".
