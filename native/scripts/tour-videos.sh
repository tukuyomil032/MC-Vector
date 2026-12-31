#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Records the loops of the welcome tour from the debug app and writes them to
# native/Resources/Tour/<scene>-<locale>.mp4. Only the app's own windows are recorded.
#
# Usage: native/scripts/tour-videos.sh [--locale en|ja] [--no-build] [--whats-new <version>] [<scene>...]
# --whats-new records the new features of a version into native/.build/whats-new/<version> instead.
# TOUR_PRESET=ultrafast encodes quickly, for a look at a scene that is still being worked on.
# Requires: ffmpeg, java and jq (the server scene), Screen Recording permission for the terminal running this script.
set -euo pipefail

NATIVE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
# Shared helpers consume ROOT_DIR.
# shellcheck disable=SC2034
ROOT_DIR="$(cd "$NATIVE_DIR/.." && pwd -P)"
BUILD_DIR="$NATIVE_DIR/.build"
# shellcheck source=native/scripts/lib/log.sh
source "$NATIVE_DIR/scripts/lib/log.sh"

LOCALES=(ja en)
NO_BUILD=0
WHATS_NEW=""
SCENES=()
while [ $# -gt 0 ]; do
  case "$1" in
    --locale) LOCALES=("${2:-}"); shift ;;
    --no-build) NO_BUILD=1 ;;
    --whats-new)
      WHATS_NEW="${2:-}"
      [[ "$WHATS_NEW" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { log_fail "--whats-new needs a version such as 1.0.0"; exit 2; }
      shift ;;
    -h|--help) sed -n '3,12p' "$0"; exit 0 ;;
    -*) log_fail "Unknown option: $1"; exit 2 ;;
    *) SCENES+=("$1") ;;
  esac
  shift
done
if [ "${#SCENES[@]}" -eq 0 ]; then
  SCENES=(server plugins files editor backups assistant)
  [ -z "$WHATS_NEW" ] || SCENES=(assistant apple-intelligence files editor liquid-glass toolbar)
fi
command -v ffmpeg >/dev/null || { log_fail "ffmpeg is not installed"; exit 1; }

setup_build_env
export MCVECTOR_BACKGROUND="${MCVECTOR_BACKGROUND:-1}"
FIXTURE="release"
APP="$BUILD_DIR/app/MC-Vector Native.app"
EXE="$APP/Contents/MacOS/MCVector"
RAW_DIR="$BUILD_DIR/tour-videos"
OUT_DIR="$NATIVE_DIR/Resources/Tour"
FILM=TOURFILM
if [ -n "$WHATS_NEW" ]; then
  FILM=NEWFILM
  RAW_DIR="$BUILD_DIR/whats-new/$WHATS_NEW/raw"
  OUT_DIR="$BUILD_DIR/whats-new/$WHATS_NEW"
fi
RECORDER="$BUILD_DIR/tools/tour-record"
mkdir -p "$RAW_DIR" "$OUT_DIR" "$BUILD_DIR/tools" "$BUILD_DIR/logs"

# shellcheck source=native/scripts/lib/fixture.sh
source "$NATIVE_DIR/scripts/lib/fixture.sh"
# shellcheck source=native/scripts/lib/paper.sh
source "$NATIVE_DIR/scripts/lib/paper.sh"
init_fixture_run
[ "$NO_BUILD" -eq 1 ] || "$NATIVE_DIR/build.sh"
use_background_app
if [ "$NATIVE_DIR/scripts/lib/tour-record.swift" -nt "$RECORDER" ]; then
  run_logged "tour-record" swiftc -O -module-cache-path "$BUILD_DIR/cache/module-cache" \
    -o "$RECORDER" "$NATIVE_DIR/scripts/lib/tour-record.swift"
fi
write_stand_in_java

# The assistant as it comes, whatever the settings on this Mac are. launch_fixture reads it.
# shellcheck disable=SC2034
FIXTURE_ARGS=(
  -assistant.approvalDetail standard -assistant.placementDefault panel -assistant.markStyle gradient
  -assistant.showsWorkingCard YES
)

# Seconds of the end that melt into the beginning, so that the loop has no seam.
BLEND=0.5
# The recording is sRGB. A video that does not say so is shown with the curve of television, too light.
COLORS="color_primaries=bt709:color_trc=iec61966-2-1:colorspace=bt709"

# encode <raw> <out> <begin> <length> <waits to leave out: from-to,from-to or none>
encode() {
  local raw="$1" out="$2" begin="$3" recorded="$4" waits="$5" length="$4" keep=1 wait
  if [ "$waits" != none ]; then
    for wait in ${waits//,/ }; do
      keep+="*not(between(t,${wait%-*},${wait#*-}))"
      length="$(awk "BEGIN { print $length - (${wait#*-} - ${wait%-*}) }")"
    done
  fi
  # The clip begins BLEND seconds in, and its last BLEND seconds turn into its first ones.
  ffmpeg -y -v error -i "$raw" -filter_complex "
    [0:v]fps=60,trim=start=$begin:duration=$recorded,setpts=PTS-STARTPTS,select='$keep',setpts=N/(60*TB),
      scale=1520:940:flags=lanczos,split[a][b];
    [a]trim=start=$BLEND,setpts=PTS-STARTPTS[main];
    [b]trim=duration=$BLEND,setpts=PTS-STARTPTS[head];
    [main][head]xfade=transition=fade:duration=$BLEND:offset=$(awk "BEGIN { print $length - 2 * $BLEND }"),format=yuv420p,
      setparams=${COLORS}[v]" \
    -map "[v]" -an -c:v libx265 -preset "${TOUR_PRESET:-slow}" -crf "${TOUR_CRF:-22}" -tag:v hvc1 -movflags +faststart \
    -x265-params log-level=error "$out"
  if [ "$(ffprobe -v error -select_streams v -show_entries stream=color_transfer -of csv=p=0 "$out")" != "iec61966-2-1" ]; then
    log_fail "$out does not say that its colors are sRGB"
    return 1
  fi
  log_ok "$out ($(du -k "$out" | cut -f1) KB, $length of $recorded s)"
}

if [[ " ${SCENES[*]} " == *" server "* ]]; then
  # Java 21 is what this Paper asks for. Newer ones fill the console with warnings that name
  # folders of this Mac.
  TOUR_JAVA="$(/usr/libexec/java_home -v 21)/bin/java"
  "$TOUR_JAVA" -version 2>&1 | rg -q 'version "21' || { log_fail "Java 21 is not installed"; exit 1; }
  prepare_paper_server
fi

# Everything is recorded first: encoding at the same time would make the app drop frames.
ENCODES=()
APP_ARGS=("${FIXTURE_ARGS[@]}")
for LOCALE in "${LOCALES[@]}"; do
  # What macOS draws, such as Quick Look, follows the Mac's language, not the app's.
  FIXTURE_ARGS=("${APP_ARGS[@]}" -AppleLanguages "($LOCALE)")
  for scene in "${SCENES[@]}"; do
    id="$FILM-$scene"
    data_dir="$RUN_DIR/fixtures/$FIXTURE-$LOCALE"
    log_file="$RUN_DIR/logs/$id-$LOCALE.log"
    raw="$RAW_DIR/$scene-$LOCALE.mov"
    out="$OUT_DIR/$scene-$LOCALE.mp4"
    prepare_fixture "$data_dir"
    [ "$scene" != server ] || install_paper_server "$data_dir/servers/server-1"
    : > "$log_file"
    launch_fixture "$id" "$data_dir" "$log_file" 30 && [ -n "$pid" ] || { log_fail "$id did not start"; exit 1; }
    times="$("$RECORDER" "$pid" "$log_file" "$raw")" || times=""
    # The Minecraft server the app started would outlive it.
    children="$(pgrep -P "$pid" || true)"
    # shellcheck disable=SC2086
    kill "$pid" $children 2>/dev/null || true
    for _ in $(seq 1 80); do
      # shellcheck disable=SC2086
      kill -0 "$pid" $children 2>/dev/null || break
      sleep 0.1
    done
    if rg '^\[tour\] FAIL' "$log_file" || [ -z "$times" ]; then log_fail "$id did not play through: see $log_file"; exit 1; fi
    ENCODES+=("$raw|$out|${times// /|}")
  done
done

# Two at a time: each already uses several cores.
for job in "${ENCODES[@]}"; do
  IFS='|' read -r raw out begin length waits <<< "$job"
  while [ "$(jobs -rp | wc -l)" -ge 2 ]; do sleep 0.2; done
  encode "$raw" "$out" "$begin" "$length" "$waits" &
done
wait
