#!/usr/bin/env bash
# AssetTag compound preflight for mobile debug.
# Usage: emulator-preflight.sh [usb|emulator]
# Starts the pinned emulator when needed, waits for adb, then reverses the
# local API ports so DEBUG fallback https://localhost:7135/ reaches this machine.
set -uo pipefail

MODE="${1:-emulator}"
case "$MODE" in
  usb|emulator) ;;
  *)
    echo "[AssetTag $(date '+%H:%M:%S')] ERROR: invalid mode '$MODE' (expected usb|emulator)." >&2
    exit 1
    ;;
esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
LOG_FILE="$ROOT/.vscode/emulator.log"
DEVICE_FILE="$ROOT/.vscode/.adb-device"
LOCAL_ENV="$ROOT/.vscode/assettag.local.env"

if [ -f "$LOCAL_ENV" ]; then
  set -a
  # shellcheck disable=SC1090
  . "$LOCAL_ENV"
  set +a
fi

export PATH="${HOME}/Android/Sdk/platform-tools:${PATH}"
EXPECTED_EMU="${ASSETTAG_EMULATOR:-emulator-5554}"
AVD_NAME="${ASSETTAG_AVD:-Pixel_7_API35}"
EXPECTED_USB="${ASSETTAG_DEVICE:-}"

if [ -n "${ASSETTAG_ADB_WAIT_SECONDS+x}" ]; then
  WAIT_SECONDS="$ASSETTAG_ADB_WAIT_SECONDS"
elif [ "$MODE" = "emulator" ]; then
  WAIT_SECONDS=180
else
  WAIT_SECONDS=60
fi

log() {
  local line="[AssetTag $(date '+%H:%M:%S')] $*"
  echo "$line"
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] [preflight:$MODE] $*" >>"$LOG_FILE" 2>/dev/null || true
}

fail() {
  log "ERROR: $*"
  log "Preflight FAILED (mode=$MODE). Fix the problem above, then run the launch again. Full log: $LOG_FILE"
  exit 1
}

list_devices() {
  adb devices 2>/dev/null | awk 'NR>1 && NF>=2 {print $1"\t"$2}'
}

pinned_emulator_state() {
  adb devices 2>/dev/null | awk -v pin="$EXPECTED_EMU" 'NR>1 && $1==pin {print $2; exit}'
}

other_emulators() {
  adb devices 2>/dev/null | awk -v pin="$EXPECTED_EMU" 'NR>1 && $1 ~ /^emulator-/ && $1!=pin {print $1}'
}

other_ready_emulators() {
  adb devices 2>/dev/null | awk -v pin="$EXPECTED_EMU" 'NR>1 && $1 ~ /^emulator-/ && $1!=pin && $2=="device" {print $1}'
}

ready_serials() {
  local kind="$1" serial state
  while IFS=$'\t' read -r serial state; do
    [ "$state" = "device" ] || continue
    case "$kind:$serial" in
      emulator:emulator-*) echo "$serial" ;;
      usb:emulator-*) ;;
      usb:*) echo "$serial" ;;
    esac
  done < <(list_devices)
}

if ! command -v adb >/dev/null 2>&1; then
  fail "adb not found. Expected it under ~/Android/Sdk/platform-tools."
fi

adb start-server >/dev/null 2>&1 || log "WARNING: 'adb start-server' failed; continuing anyway."

log "=== Preflight started (mode=$MODE) ==="

if [ "$MODE" = "emulator" ]; then
  PIN_STATE="$(pinned_emulator_state)"
  OTHERS="$(other_emulators | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
  OTHERS_READY="$(other_ready_emulators | tr '\n' ' ' | sed 's/[[:space:]]*$//')"

  if [ -n "$OTHERS_READY" ] && [ "$PIN_STATE" != "device" ]; then
    fail "Ready emulator(s) connected ($OTHERS_READY) but launch pin $EXPECTED_EMU is '${PIN_STATE:-missing}'. Stop the extras ('adb -s <serial> emu kill') or update launch.json device + ASSETTAG_EMULATOR together."
  fi
  if [ -n "$OTHERS" ] && [ -z "$PIN_STATE" ]; then
    fail "Other emulator(s) connected ($OTHERS) but launch pin $EXPECTED_EMU is missing. Stop them ('adb -s <serial> emu kill') so $EXPECTED_EMU can start, or update launch.json device + ASSETTAG_EMULATOR together."
  fi

  case "$PIN_STATE" in
    device)
      log "Pinned emulator $EXPECTED_EMU is already 'device' - will not start another instance."
      ;;
    offline)
      log "Pinned emulator $EXPECTED_EMU is offline (likely still booting) - will not start another instance."
      ;;
    "")
      EMU="$HOME/Android/Sdk/emulator/emulator"
      if [ ! -x "$EMU" ]; then
        fail "Emulator binary not found at $EMU. Install Android Emulator via SDK Manager."
      fi
      if ! "$EMU" -list-avds 2>/dev/null | grep -qx "$AVD_NAME"; then
        log "Available AVDs:"
        "$EMU" -list-avds 2>/dev/null | while IFS= read -r line; do log "  $line"; done
        fail "AVD '$AVD_NAME' not found. Create it in Android Studio Device Manager, or set ASSETTAG_AVD in .vscode/assettag.local.env."
      fi
      log "Pinned emulator $EXPECTED_EMU not listed - starting $AVD_NAME in its own session (first boot can take several minutes)..."
      # The emulator installs its own SIGHUP handler, so nohup still quits when this
      # task terminal ends. setsid keeps it running for the debug session.
      setsid "$EMU" -avd "$AVD_NAME" -no-snapshot-save >>"$LOG_FILE" 2>&1 < /dev/null &
      EMU_PID=$!
      sleep 2
      if ! kill -0 "$EMU_PID" 2>/dev/null; then
        log "Emulator process exited immediately. Last log lines:"
        tail -n 30 "$LOG_FILE" 2>/dev/null | while IFS= read -r line; do log "  $line"; done
        fail "Failed to start AVD $AVD_NAME (process died). See $LOG_FILE."
      fi
      log "Emulator process started (pid $EMU_PID). Waiting for $EXPECTED_EMU to become 'device'..."
      ;;
    *)
      fail "Pinned emulator $EXPECTED_EMU is in unexpected adb state '$PIN_STATE'. Kill it and re-run."
      ;;
  esac
fi

SELECTED=""
elapsed=0
while :; do
  if [ "$MODE" = "emulator" ]; then
    state="$(pinned_emulator_state)"
    if [ "$state" = "device" ]; then
      boot="$(adb -s "$EXPECTED_EMU" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
      if [ "$boot" = "1" ]; then
        SELECTED="$EXPECTED_EMU"
        break
      fi
      log "Emulator $EXPECTED_EMU is connected and still booting (${elapsed}s/${WAIT_SECONDS}s)..."
    else
      log "Waiting for $EXPECTED_EMU (${elapsed}s/${WAIT_SECONDS}s, state=${state:-missing})..."
    fi
  else
    mapfile -t USB < <(ready_serials usb)
    mapfile -t EMU_READY < <(ready_serials emulator)
    if [ "${#EMU_READY[@]}" -gt 0 ] && [ -n "${EMU_READY[0]:-}" ]; then
      fail "Emulator(s) are ready (${EMU_READY[*]}) while using USB mode. Stop them, or use 'Launch AssetTag + MobileApp Emulator'."
    fi
    if [ "${#USB[@]}" -gt 1 ]; then
      fail "More than one USB phone is connected (${USB[*]}). Disconnect all but one."
    fi
    if [ "${#USB[@]}" -eq 1 ] && [ -n "${USB[0]:-}" ]; then
      if [ -n "$EXPECTED_USB" ] && [ "${USB[0]}" != "$EXPECTED_USB" ]; then
        log "Connected USB device ${USB[0]} does not match ASSETTAG_DEVICE=$EXPECTED_USB."
      else
        SELECTED="${USB[0]}"
        break
      fi
    else
      log "Waiting for one USB phone (${elapsed}s/${WAIT_SECONDS}s). Unlock it and allow USB debugging..."
    fi
  fi

  if [ "$elapsed" -ge "$WAIT_SECONDS" ]; then
    break
  fi
  sleep 5
  elapsed=$((elapsed + 5))
done

if [ -z "$SELECTED" ]; then
  log "adb devices:"
  adb devices -l 2>&1 | while IFS= read -r line; do log "  $line"; done
  if [ "$MODE" = "emulator" ]; then
    fail "Emulator $EXPECTED_EMU was not ready after ${WAIT_SECONDS}s. Confirm AVD $AVD_NAME exists, wait for boot, or set ASSETTAG_ADB_WAIT_SECONDS in .vscode/assettag.local.env."
  fi
  fail "No single USB phone was ready after ${WAIT_SECONDS}s. Connect one phone, or use the emulator launch."
fi

MODEL="$(adb -s "$SELECTED" shell getprop ro.product.model 2>/dev/null | tr -d '\r' || true)"
[ -n "$MODEL" ] && log "Device model: $MODEL"

for port in 7135 5226; do
  if adb -s "$SELECTED" reverse "tcp:${port}" "tcp:${port}" >/dev/null; then
    log "adb reverse OK: device localhost:${port} -> host localhost:${port} for $SELECTED"
  else
    fail "adb reverse tcp:${port} failed for $SELECTED. The app cannot reach the local API at https://localhost:7135/."
  fi
done

adb -s "$SELECTED" reverse --list 2>/dev/null | while IFS= read -r line; do
  [ -n "$line" ] && log "reverse --list: $line"
done

echo "$SELECTED" >"$DEVICE_FILE"

export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$ANDROID_HOME}"
if [ -z "${JAVA_HOME:-}" ] || [ ! -x "${JAVA_HOME}/bin/java" ]; then
  if [ -x "$HOME/.local/jdks/jdk-17.0.21.1+2/bin/java" ]; then
    export JAVA_HOME="$HOME/.local/jdks/jdk-17.0.21.1+2"
  elif [ -x /usr/lib/jvm/java-17-openjdk-amd64/bin/java ]; then
    export JAVA_HOME="/usr/lib/jvm/java-17-openjdk-amd64"
  fi
fi
export PATH="${JAVA_HOME:+$JAVA_HOME/bin:}$ANDROID_HOME/platform-tools:$PATH"
export DOTNET_ROOT="${DOTNET_ROOT:-$HOME/.local/share/dotnetup/dotnet}"
export PATH="$DOTNET_ROOT:$PATH"

APP_ID="helmutcodesolutions.assettag.mobileapp"
log "Deploying MobileApp to $SELECTED..."
adb -s "$SELECTED" shell am force-stop "$APP_ID" >/dev/null 2>&1 || true

RUN_LOG="$(mktemp)"
if ! dotnet build "$ROOT/MobileApp/MobileApp.csproj" \
  -f net10.0-android \
  -c Debug \
  -t:Run \
  -p:AdbTarget="-s $SELECTED" \
  -p:AndroidSdkDirectory="$ANDROID_HOME" \
  ${JAVA_HOME:+-p:JavaSdkDirectory="$JAVA_HOME"} \
  >"$RUN_LOG" 2>&1; then
  log "MobileApp deploy failed. Last build lines:"
  tail -n 40 "$RUN_LOG" | while IFS= read -r line; do log "  $line"; done
  cat "$RUN_LOG" >>"$LOG_FILE" 2>/dev/null || true
  rm -f "$RUN_LOG"
  fail "Could not deploy MobileApp to $SELECTED."
fi
tail -n 20 "$RUN_LOG" | while IFS= read -r line; do log "  $line"; done
cat "$RUN_LOG" >>"$LOG_FILE" 2>/dev/null || true
rm -f "$RUN_LOG"

APP_PID=""
for _ in $(seq 1 30); do
  APP_PID="$(adb -s "$SELECTED" shell pidof -s "$APP_ID" 2>/dev/null | tr -d '\r' || true)"
  [ -n "$APP_PID" ] && break
  sleep 1
done

if [ -z "$APP_PID" ]; then
  log "Deploy finished but $APP_ID is not running. Starting the launcher activity..."
  adb -s "$SELECTED" shell monkey -p "$APP_ID" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
  sleep 2
  APP_PID="$(adb -s "$SELECTED" shell pidof -s "$APP_ID" 2>/dev/null | tr -d '\r' || true)"
fi

if [ -z "$APP_PID" ]; then
  fail "MobileApp was deployed to $SELECTED but did not start."
fi

log "MobileApp is running on $SELECTED (pid $APP_PID)."
log "=== Preflight OK - device $SELECTED is ready. ==="
