#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Writes single UI parts of the Native app to PNG files (release art, docs). Each part is the
# app's own view with real data: the fixture server, the assistant's real session and approval
# previews, and (for the chat parts) a saved conversation. The debug app draws the parts and
# quits; parts drawn in a window are captured here with `screencapture -o -l`, because the
# terminal has the Screen Recording grant and the app does not.
#
# Usage: native/scripts/parts.sh [--locale en|ja] [--fixture e2e] [--thread <uuid>|latest]
#                                [--no-build] [--all | --list | <id>...]
# With no <id>, pick parts from a list (gum). With no --locale, pick the language.
# Output: native/.build/parts/<locale>/<id>.png and parts.json (size, scale, method).
# Requires: gum (for the pickers), Screen Recording permission for this terminal.
set -euo pipefail

NATIVE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
# Shared helpers consume ROOT_DIR.
# shellcheck disable=SC2034
ROOT_DIR="$(cd "$NATIVE_DIR/.." && pwd -P)"
BUILD_DIR="$NATIVE_DIR/.build"

# shellcheck source=native/scripts/lib/log.sh
source "$NATIVE_DIR/scripts/lib/log.sh"

usage() {
  cat <<'EOF'
Usage: native/scripts/parts.sh [options] [<id>...]

Writes UI parts of the debug app to native/.build/parts/<locale>/<id>.png.
With no <id>, choose parts from a list; with no --locale, choose the language.

Options:
  --locale <en|ja>      UI language
  --fixture <name>      Server data from native/scripts/fixtures/<name> (default: e2e;
                        "release" looks like a server in use)
  --thread <uuid|latest>  Saved conversation of server-1 for the chat parts
                        (default: latest, the newest one)
  --no-build            Do not run native/build.sh first
  --all                 Write every part
  --list                Print the parts and exit
  MCVECTOR_BACKGROUND=0 lets the app come to the front (dragged parts always do)
  -h, --help            Show this help and exit
EOF
}

FIXTURE="e2e"
LOCALE=""
THREAD="latest"
NO_BUILD=0
LIST_ONLY=0
ALL=0
IDS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --locale) LOCALE="${2:-}"; shift ;;
    --fixture) FIXTURE="${2:-}"; shift ;;
    --thread) THREAD="${2:-}"; shift ;;
    --no-build) NO_BUILD=1 ;;
    --list) LIST_ONLY=1 ;;
    --all) ALL=1 ;;
    -h|--help) usage; exit 0 ;;
    -*) log_fail "Unknown option: $1"; usage >&2; exit 2 ;;
    *) IDS+=("$1") ;;
  esac
  shift
done
if [ ! -f "$NATIVE_DIR/scripts/fixtures/$FIXTURE/servers.json" ]; then
  log_fail "Unknown fixture: $FIXTURE"
  exit 2
fi

has_gum() { command -v gum >/dev/null 2>&1 && [ -t 0 ]; }

if [ -z "$LOCALE" ]; then
  if [ "$LIST_ONLY" -eq 1 ]; then
    LOCALE="en"
  elif has_gum; then
    LOCALE="$(gum choose --header "UI language" en ja)"
  else
    LOCALE="en"
  fi
fi
case "$LOCALE" in en|ja) ;; *) log_fail "Unsupported locale: $LOCALE"; exit 2 ;; esac

setup_build_env
# The app stays behind the one in use, except to drag a toolbar switch: that needs the real mouse.
if [ -z "${MCVECTOR_BACKGROUND:-}" ]; then
  MCVECTOR_BACKGROUND=1
  case " ${IDS[*]-} " in *-drag-*) MCVECTOR_BACKGROUND=0 ;; esac
  if [ "$ALL" -eq 1 ]; then MCVECTOR_BACKGROUND=0; fi
fi
export MCVECTOR_BACKGROUND
APP="$BUILD_DIR/app/MC-Vector Native.app"
EXE="$APP/Contents/MacOS/MCVector"
OUT_DIR="$BUILD_DIR/parts/$LOCALE"
ensure_inside_build "$OUT_DIR"
mkdir -p "$OUT_DIR" "$BUILD_DIR/logs"

# shellcheck source=native/scripts/lib/fixture.sh
source "$NATIVE_DIR/scripts/lib/fixture.sh"
init_fixture_run

if [ "$NO_BUILD" -eq 0 ]; then
  "$NATIVE_DIR/build.sh"
fi
if [ ! -x "$EXE" ]; then
  log_fail "App not found: $APP (run native/build.sh)"
  exit 1
fi
use_background_app
write_stand_in_java

DATA_DIR="$RUN_DIR/fixtures/$FIXTURE-$LOCALE"
LOG_FILE="$RUN_DIR/logs/parts.log"

# Launches the app with fixture data and the given arguments; output lines land in LOG_FILE.
launch_parts() {
  prepare_fixture "$DATA_DIR"
  : > "$LOG_FILE"
  local open_flags=(-n -F)
  if [ "$MCVECTOR_BACKGROUND" = 1 ]; then open_flags+=(-g --env MCVECTOR_BACKGROUND=1); fi
  open "${open_flags[@]}" "$APP" --env "MCVECTOR_DATA_DIR=$DATA_DIR" --env "MCVECTOR_CAPTURE_SIGNAL=$LOG_FILE" \
    --env "MC_VECTOR_E2E=1" --env "MCVECTOR_DEBUG_JAVA=$STAND_IN_JAVA" \
    --env "PARTS_SETTLE_MS=${PARTS_SETTLE_MS:-}" --args "$@" 2>>"$LOG_FILE"
}

# Waits for "[parts] done", capturing every window the app reports on the way.
wait_for_parts() {
  local deadline=$((SECONDS + ${PARTS_TIMEOUT:-300})) wid file
  while [ "$SECONDS" -lt "$deadline" ]; do
    while IFS=' ' read -r _ _ wid file; do
      [ -f "$file" ] || screencapture -o -x -l "$wid" "$file"
    done < <(rg '^\[parts\] window: ' "$LOG_FILE" || true)
    # Parts with overlays (a dragged switch's lens) are a screen region: x,y,w,h.
    while IFS=' ' read -r _ _ rect file; do
      [ -f "$file" ] || screencapture -x -R "$rect" "$file"
    done < <(rg '^\[parts\] region: ' "$LOG_FILE" || true)
    rg -q '^\[parts\] done' "$LOG_FILE" && return 0
    sleep 0.2
  done
  return 1
}

launch_parts --list-parts
if ! wait_for_parts; then
  log_fail "The app did not list its parts (see $LOG_FILE)"
  exit 1
fi
PARTS=()
while IFS= read -r line; do PARTS+=("$line"); done < <(rg -o --replace '$1' '^\[parts\] part: (.*)$' "$LOG_FILE")

if [ "$LIST_ONLY" -eq 1 ]; then
  printf '%s\n' "${PARTS[@]}" | column -t -s $'\t'
  exit 0
fi

if [ "$ALL" -eq 1 ]; then
  for line in "${PARTS[@]}"; do IDS+=("${line%%$'\t'*}"); done
fi
if [ "${#IDS[@]}" -eq 0 ]; then
  if ! has_gum; then
    log_fail "No parts given (and gum is not available to pick them)"
    usage >&2
    exit 2
  fi
  choices=()
  for line in "${PARTS[@]}"; do
    IFS=$'\t' read -r id group title _ <<<"$line"
    choices+=("$id  ·  $group  ·  $title")
  done
  selected="$(gum choose --no-limit --height 24 --header "Parts to write (space selects, enter confirms)" "${choices[@]}")" || exit 1
  while IFS= read -r choice; do
    [ -n "$choice" ] && IDS+=("${choice%%  ·  *}")
  done <<<"$selected"
  if [ "${#IDS[@]}" -eq 0 ]; then
    log_info "Nothing selected"
    exit 0
  fi
fi

thread_args=()
if [ "$THREAD" = "latest" ]; then
  thread_dir="$HOME/Library/Application Support/com.tukuyomi032.mcvector.debug/assistant/server-1"
  if [ -d "$thread_dir" ]; then
    latest="$(fd -t f -e json -E '*.thread.json' . "$thread_dir" -x stat -f '%m %N' | sort -rn | head -1 | cut -d' ' -f2-)"
    [ -n "$latest" ] && thread_args=(--parts-thread "$(basename "$latest" .json)")
  fi
elif [ -n "$THREAD" ]; then
  thread_args=(--parts-thread "$THREAD")
fi

start="$(timer_start)"
log_step 1 1 "Write ${#IDS[@]} part(s) ($LOCALE)"
# wait_for_parts skips a file that exists, so an older picture would stay.
for id in "${IDS[@]}"; do rm -f "$OUT_DIR/$id.png"; done
ids_csv="$(IFS=,; printf '%s' "${IDS[*]}")"
launch_parts --render-parts "$ids_csv" --parts-out "$OUT_DIR" ${thread_args[@]+"${thread_args[@]}"}
if ! wait_for_parts; then
  log_fail "Timed out (see $LOG_FILE)"
  exit 1
fi
stop_fixture_servers

failed=0
for id in "${IDS[@]}"; do
  if rg -q "^\[parts\] wrote: $id\$" "$LOG_FILE"; then
    log_ok "$OUT_DIR/$id.png"
  else
    log_fail "$(rg -o "^\[parts\] failed: $id: .*" "$LOG_FILE" || echo "$id: not written")"
    failed=1
  fi
done
[ "$failed" -eq 0 ] || exit 1
log_summary "Parts saved" "Folder: $OUT_DIR" "Count: ${#IDS[@]}" "Time: $(timer_elapsed "$start")s"
