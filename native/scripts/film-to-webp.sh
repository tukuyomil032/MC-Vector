#!/usr/bin/env bash
# Makes a looping WebP with round corners from a part of a film, for the READMEs and the guides.
#
#   native/scripts/film-to-webp.sh <film.mp4> <out.webp> <start> <end> [width]
#
# Times are in seconds. The last frame stays for two seconds. Needs ffmpeg and img2webp (`brew install ffmpeg webp`).
set -euo pipefail

if [[ $# -lt 4 ]]; then
  sed -n '2,6p' "$0" >&2
  exit 1
fi
for tool in ffmpeg ffprobe img2webp; do
  command -v "$tool" >/dev/null || { echo "$tool is missing: brew install ffmpeg webp" >&2; exit 1; }
done

film="$1" out="$2" from="$3" to="$4" width="${5:-1000}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

IFS=, read -r film_width film_height < <(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$film")
height=$((width * film_height / film_width / 2 * 2))
radius=$((width * 16 / 1000))

ffmpeg -v error -y -f lavfi -i "color=white:s=${width}x${height}" -frames:v 1 \
  -vf "format=gray,geq=lum='255*clip($radius+0.5-hypot(max(max($radius-X-0.5,X+0.5-(W-$radius)),0),max(max($radius-Y-0.5,Y+0.5-(H-$radius)),0)),0,1)'" \
  "$work/mask.png"
ffmpeg -v error -y -ss "$from" -to "$to" -i "$film" -loop 1 -i "$work/mask.png" \
  -filter_complex "[0]fps=20,scale=${width}:${height}:flags=lanczos,format=rgb24[v];[1]format=gray[m];[v][m]alphamerge=shortest=1" \
  "$work/%04d.png"

frames=("$work"/0*.png)
count=${#frames[@]}
# A lower quality leaves traces of earlier frames on dark windows.
img2webp -loop 0 -lossy -q 92 -m 4 -d 50 "${frames[@]:0:count-1}" -d 2000 "${frames[count-1]}" -o "$out" >/dev/null
echo "$out: $count frames, $(($(wc -c <"$out") / 1024)) KB"
