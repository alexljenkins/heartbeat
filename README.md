# heartbeat

An alarm app where each alarm, instead of buzzing, **rings you like an incoming phone call**. You
answer and a **live voice AI** runs a short conversation driven by objectives you picked for that
alarm — *plan the day / set goals / tick off tasks done / reflect on goals*. Tasks and goals persist
between calls; transcripts are saved and summarized into rolling memory so later calls have context.

Built with Flutter (Android target now, macOS later). Voice brain is the Gemini Live API, using your
own API key.

The full MVP plan lives in [`PLAN.md`](PLAN.md).

## Status

Pre-build. `PLAN.md` is the locked design; implementation follows the milestones in that file.

## Setup (once building)

- Flutter SDK + Android SDK/emulator.
- Drop your own Gemini API key in the app's settings screen (stored via `flutter_secure_storage`).

## License

Source-available under the **PolyForm Small Business License 1.0.0** — see [`LICENSE.md`](LICENSE.md).

Free to use for any individual or business under **100 employees** and **under $1,000,000 USD** in
total annual revenue. Above either threshold, a commercial license is required. This is
source-available, not OSI "open source".
