#!/bin/sh
# usage: render.sh <outdir> <widths> <heights> [alert]   renders the sweep PNGs 2x larger for the judges
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
out=$1; widths=$2; heights=$3; alert=${4:-0}
raw=$(mktemp -d /tmp/omaglimpse-climb-raw.XXXXXX)
trap 'rm -rf "$raw"' EXIT HUP INT TERM
SWEEP_OUT="$raw" SWEEP_WIDTHS="$widths" SWEEP_HEIGHTS="$heights" SWEEP_ALERT="$alert" \
  sh "$repo/tests/run-resize-sweep.sh" --strict >/dev/null
mkdir -p "$out"
for f in "$raw"/*.png; do
  b=$(basename "$f")
  [ "$alert" = 0 ] || b="alert-$b"
  ffmpeg -v error -y -i "$f" -vf "scale=iw*2:ih*2:flags=lanczos" "$out/$b"
done
