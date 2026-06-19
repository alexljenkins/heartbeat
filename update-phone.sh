#!/usr/bin/env bash
#
# update-phone.sh — build heartbeat and install it on your Android phone over
# USB or WiFi adb, so you can update at will. Unlike convinced-game there's no
# backend to bake in: your Gemini API key lives in the app (Settings → paste it),
# stored in secure storage, and `adb install -r` keeps it across updates.
#
#   ./update-phone.sh                 # use an already-connected phone (USB or wifi)
#   ./update-phone.sh 192.168.1.42    # connect to that phone over wifi, remember it
#   ./update-phone.sh 192.168.1.42:5555   # explicit port
#   ./update-phone.sh --release       # release APK (smaller; uses debug signing)
#
# First-time WiFi setup (Android): enable Wireless debugging on the phone (same
# network). Android 11+ may need a one-time pairing: `adb pair <ip>:<pairport>`
# (code shown on the phone). Older devices: plug in USB once and run
# `adb tcpip 5555`, then unplug and use `./update-phone.sh <ip>`.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$REPO_DIR"
export PATH="$PATH:/snap/bin"

ADB="${ANDROID_HOME:-$HOME/android}/platform-tools/adb"
[ -x "$ADB" ] || ADB="adb"
IP_CACHE="$REPO_DIR/.phone-ip"
DEFAULT_PORT=5555
BUILD_MODE=debug
PHONE_ADDR=""

for arg in "$@"; do
  case "$arg" in
    --release) BUILD_MODE=release ;;
    --debug)   BUILD_MODE=debug ;;
    *)
      if [[ "$arg" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+(:[0-9]+)?$ ]]; then
        PHONE_ADDR="$arg"
      else
        echo "✗ Unrecognized arg: $arg" >&2; exit 1
      fi
      ;;
  esac
done

# 1. Ensure a device. Explicit IP wins, else a remembered one, else any attached.
if ! "$ADB" get-state >/dev/null 2>&1; then
  addr="$PHONE_ADDR"
  [ -z "$addr" ] && [ -f "$IP_CACHE" ] && addr="$(cat "$IP_CACHE")"
  if [ -n "$addr" ]; then
    [[ "$addr" == *:* ]] || addr="$addr:$DEFAULT_PORT"
    echo "→ Connecting to $addr over wifi…"
    "$ADB" connect "$addr" >/dev/null 2>&1 || true
  fi
fi

if ! "$ADB" get-state >/dev/null 2>&1; then
  cat >&2 <<EOF
✗ No phone connected.
  USB:  plug in, enable USB debugging, re-run.
  WiFi: enable Wireless debugging (same network), then  ./update-phone.sh <phone-ip>
        (Android 11+ may need a one-time  adb pair <ip>:<pairport>  first).
EOF
  exit 1
fi

# Remember a wifi address for next time ("update at will").
[ -n "$PHONE_ADDR" ] && printf '%s\n' "$PHONE_ADDR" > "$IP_CACHE"

DEVICE="$("$ADB" devices | awk 'NR>1 && $2=="device"{print $1; exit}')"
echo "→ Device: ${DEVICE:-unknown}"

# 2. Build (android/gradle.properties already caps the heap + disables the daemon,
#    so this won't OOM next to a browser).
echo "→ Building $BUILD_MODE APK…"
flutter build apk "--$BUILD_MODE"
APK="$REPO_DIR/build/app/outputs/flutter-apk/app-$BUILD_MODE.apk"
[ -f "$APK" ] || { echo "✗ No APK at $APK" >&2; exit 1; }

# 3. Install. -r keeps app data so your saved Gemini key + alarms survive updates.
echo "→ Installing $(du -h "$APK" | cut -f1) on ${DEVICE:-device}…"
"$ADB" ${DEVICE:+-s "$DEVICE"} install -r "$APK"
echo "✓ Installed. Open heartbeat → Settings → paste your Gemini key → Test call now."
