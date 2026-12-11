#!/usr/bin/env bash
# Runs the debug-only toolbar stress scenario (STRESS-assistant-toolbar) several times and
# prints how each run ended: "ok" or "crashed after Ns".
#
#   native/scripts/stress.sh <label> <runs> [KEY=VALUE ...]
#   native/scripts/stress.sh plugins 6 STRESS_SCENARIO=plugins STRESS_FROM=files
#
# KEY=VALUE pairs reach the app as environment variables (STRESS_WIDTH, STRESS_PAUSE_MS,
# STRESS_SWITCH, STRESS_SCENARIO, STRESS_FROM, ...). The app is launched through
# LaunchServices (`open -n`), like the capture scripts: a process exec'd from a terminal
# stays in the background and waits for a click on its Dock icon. Each run's steps are in
# native/.build/stress/<label>-<n>.log. Build first with native/build.sh.
set -euo pipefail

NATIVE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="$NATIVE_DIR/.build/app/MC-Vector Native.app"
EXE="$APP/Contents/MacOS/MCVector"
OUT_DIR="$NATIVE_DIR/.build/stress"
DATA_DIR="$HOME/Library/Caches/com.tukuyomi032.mcvector.capture/fixtures/e2e-ja"
TIMEOUT="${STRESS_TIMEOUT:-90}"

if [ "$#" -lt 2 ]; then
  echo "usage: $0 <label> <runs> [KEY=VALUE ...]" >&2
  exit 2
fi
label="$1"
runs="$2"
shift 2
if [ ! -x "$EXE" ]; then
  echo "App not found: $APP (run native/build.sh)" >&2
  exit 1
fi
mkdir -p "$OUT_DIR"

env_args=(--env "MCVECTOR_DATA_DIR=$DATA_DIR" --env "MC_VECTOR_E2E=1")
for pair in "$@"; do
  env_args+=(--env "$pair")
done

results=""
for n in $(seq 1 "$runs"); do
  log="$OUT_DIR/$label-$n.log"
  : >"$log"
  # Only one stress run at a time.
  pkill -f "$EXE --capture-state STRESS-assistant-toolbar" 2>/dev/null || true
  open -n -F "$APP" "${env_args[@]}" --env "MCVECTOR_CAPTURE_SIGNAL=$log" \
    --args --capture-state STRESS-assistant-toolbar
  pid=""
  result="no-start"
  start=$SECONDS
  while [ $((SECONDS - start)) -lt "$TIMEOUT" ]; do
    [ -z "$pid" ] && pid="$(pgrep -n -f "$EXE --capture-state STRESS-assistant-toolbar" || true)"
    if rg -q '\[stress\] done' "$log" 2>/dev/null; then
      result="ok"
      break
    fi
    if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
      result="crashed after $((SECONDS - start))s"
      break
    fi
    sleep 0.5
  done
  [ "$result" = "no-start" ] && rg -q '\[stress\]' "$log" && result="timeout"
  [ -n "$pid" ] && kill "$pid" 2>/dev/null || true
  sleep 1
  results="$results $result,"
done
echo "$label:${results%,}"
