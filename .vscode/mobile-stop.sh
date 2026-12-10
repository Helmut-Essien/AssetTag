#!/usr/bin/env bash
# postDebugTask for MobileApp USB / Emulator: force-stop the app and clear API reverse ports.
set -euo pipefail

export PATH="${HOME}/Android/Sdk/platform-tools:${PATH}"
APP_ID="helmutcodesolutions.assettag.mobileapp"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVICE_FILE="$ROOT/.vscode/.adb-device"
DEVICE=""

if [ -f "$DEVICE_FILE" ]; then
  DEVICE="$(tr -d '[:space:]' <"$DEVICE_FILE" || true)"
fi

stop_on() {
  local serial="$1"
  adb -s "$serial" shell am force-stop "$APP_ID" 2>/dev/null || true
  adb -s "$serial" reverse --remove tcp:7135 2>/dev/null || true
  adb -s "$serial" reverse --remove tcp:5226 2>/dev/null || true
  echo "Mobile app force-stopped on $serial; adb reverse removed."
}

if [ -n "$DEVICE" ]; then
  if adb -s "$DEVICE" get-state 2>/dev/null | grep -qx device; then
    stop_on "$DEVICE"
  else
    echo "WARNING: saved serial $DEVICE is not ready — skipped force-stop." >&2
  fi
else
  echo "No saved adb device — skipped app force-stop."
fi

rm -f "$DEVICE_FILE"
