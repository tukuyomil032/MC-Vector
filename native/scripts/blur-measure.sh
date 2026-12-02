#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Measures edge strength in a cropped video region. Lower scores usually mean
# the crop is blurrier. Requires Homebrew ffmpeg on macOS.
#
# Usage: native/scripts/blur-measure.sh video.mov x y w h [fps=60] [start=0] [duration=all]

set -euo pipefail

usage() {
  printf '%s\n' \
    'Usage: native/scripts/blur-measure.sh <video.mov> <x> <y> <w> <h> [fps=60] [start=0] [duration=all]' \
    '' \
    'Prints one CSV row per sampled frame to stdout:' \
    '  time,sharpness' \
    '' \
    'The time column is the original video time (seek-relative ffmpeg time plus' \
    'the requested start offset). A summary with the minimum, maximum, and time of' \
    'the minimum is written to stderr. Lower sharpness values indicate fewer edges.' \
    '' \
    'Requires ffmpeg (for example: brew install ffmpeg).'
}

fail() {
  printf 'error: %s\n' "$1" >&2
  exit 2
}

is_decimal() {
  [[ "$1" =~ ^([0-9]+([.][0-9]*)?|[.][0-9]+)$ ]]
}

is_positive_decimal() {
  is_decimal "$1" && awk -v value="$1" 'BEGIN { exit !(value > 0) }'
}

if [ "$#" -eq 1 ] && { [ "$1" = "-h" ] || [ "$1" = "--help" ]; }; then
  usage
  exit 0
fi

if [ "$#" -lt 5 ] || [ "$#" -gt 8 ]; then
  usage >&2
  exit 2
fi

video="$1"
x="$2"
y="$3"
width="$4"
height="$5"
fps="${6:-60}"
start="${7:-0}"
duration="${8:-all}"

if [ ! -f "$video" ]; then
  fail "video file not found: $video"
fi
if ! [[ "$x" =~ ^(0|[1-9][0-9]*)$ ]] || ! [[ "$y" =~ ^(0|[1-9][0-9]*)$ ]]; then
  fail "crop x and y must be non-negative integers"
fi
if ! [[ "$width" =~ ^[1-9][0-9]*$ ]] || ! [[ "$height" =~ ^[1-9][0-9]*$ ]]; then
  fail "crop w and h must be positive integers"
fi
if ! is_positive_decimal "$fps"; then
  fail "fps must be a positive decimal number"
fi
if ! is_decimal "$start"; then
  fail "start must be a non-negative decimal number"
fi
if [ "$duration" != "all" ] && ! is_positive_decimal "$duration"; then
  fail "duration must be a positive decimal number or all"
fi

ffmpeg_bin="${FFMPEG:-ffmpeg}"
if ! command -v "$ffmpeg_bin" >/dev/null 2>&1; then
  fail "ffmpeg not found; install it with Homebrew (brew install ffmpeg) or set FFMPEG"
fi

ffmpeg_args=(-hide_banner -loglevel error -ss "$start" -i "$video")
if [ "$duration" != "all" ]; then
  ffmpeg_args+=(-t "$duration")
fi

filter="fps=${fps},format=gray,crop=${width}:${height}:${x}:${y}:exact=1,edgedetect=mode=wires,signalstats,metadata=mode=print:key=lavfi.signalstats.YAVG:file=-"

"$ffmpeg_bin" "${ffmpeg_args[@]}" -vf "$filter" -an -f null - |
  awk -v start="$start" '
    BEGIN {
      print "time,sharpness"
    }
    /^frame:/ {
      frame_time = $0
      sub(/^.*pts_time:/, "", frame_time)
      sub(/[[:space:]].*$/, "", frame_time)
      if (frame_time !~ /^[0-9]+([.][0-9]*)?$/) {
        print "error: ffmpeg metadata did not contain a valid frame timestamp" > "/dev/stderr"
        bad_timestamp = 1
        exit 1
      }
      next
    }
    /^lavfi\.signalstats\.YAVG=/ {
      sharpness = $0
      sub(/^.*=/, "", sharpness)
      if (frame_time == "" || sharpness !~ /^[0-9]+([.][0-9]*)?$/) {
        print "error: ffmpeg metadata did not contain a valid sharpness value" > "/dev/stderr"
        bad_metadata = 1
        exit 1
      }
      time = frame_time + start
      printf "%.6f,%.6f\n", time, sharpness
      if (count == 0 || sharpness < min_value) {
        min_value = sharpness
        min_time = time
      }
      if (count == 0 || sharpness > max_value) {
        max_value = sharpness
      }
      count++
      frame_time = ""
    }
    END {
      if (bad_timestamp || bad_metadata) {
        exit 1
      }
      if (count == 0) {
        print "error: ffmpeg produced no sampled frames" > "/dev/stderr"
        exit 1
      }
      printf "summary: min sharpness=%.6f max sharpness=%.6f time of min=%.6fs\n", min_value, max_value, min_time > "/dev/stderr"
    }
  '
