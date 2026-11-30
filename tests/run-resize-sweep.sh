#!/bin/sh
# Lay every card out across a grid of sizes and check what a user would see.
# usage: run-resize-sweep.sh [--strict]
#   SWEEP_CARDS=a,b  SWEEP_WIDTHS=120,200  SWEEP_HEIGHTS=56,80  SWEEP_OUT=/dir (PNG per case)
#   SWEEP_LOG=/path  keeps the full log. --strict fails when any case has a problem.
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
shell_dir=${OMARCHY_SHELL_DIR:-/usr/share/omarchy/shell}
stage=$(mktemp -d /tmp/omaglimpse-sweep.XXXXXX)
trap 'rm -rf "$stage"' EXIT HUP INT TERM
mkdir -p "$stage/runtime"
chmod 700 "$stage/runtime"
ln -s "$shell_dir/Commons" "$stage/Commons"
ln -s "$shell_dir/Ui" "$stage/Ui"
for dir in components settings lib scripts; do ln -s "$repo/$dir" "$stage/$dir"; done
# A copy of the widgets with only the MPRIS discovery binding opened up, so the
# media card can be given a fixture player (as tests/media-resizing does).
cp -r "$repo/widgets" "$stage/widgets"
sed -i 's/^  readonly property var players: /  property var players: /' "$stage/widgets/MediaWidget.qml"
cp "$repo/tests/resize-sweep.qml" "$stage/shell.qml"
status=0
XDG_RUNTIME_DIR="$stage/runtime" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic QT_QUICK_BACKEND=software \
  timeout "${SWEEP_TIMEOUT:-600}s" qs --no-color -p "$stage/shell.qml" > "$stage/result.log" 2>&1 || status=$?
[ -n "${SWEEP_LOG:-}" ] && cp "$stage/result.log" "$SWEEP_LOG"
grep -E 'SWEEP_TOTAL|Binding loop|ReferenceError|TypeError|Unable to assign|FAIL!' "$stage/result.log" | sort | uniq -c | head -40
[ "$status" = 0 ] || exit 1
grep -q 'SWEEP_TOTAL' "$stage/result.log" || exit 1
if grep -qE 'Binding loop|ReferenceError|TypeError|Unable to assign' "$stage/result.log"; then exit 1; fi
if [ "${1:-}" = "--strict" ] && grep -q '"problems":\["' "$stage/result.log"; then exit 1; fi
exit 0
