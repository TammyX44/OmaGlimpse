#!/bin/sh
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
shell_dir=${OMARCHY_SHELL_DIR:-/usr/share/omarchy/shell}
stage=$(mktemp -d /tmp/omaglimpse-workspace-controls.XXXXXX)
trap 'rm -rf "$stage"' EXIT HUP INT TERM
mkdir -p "$stage/runtime"
chmod 700 "$stage/runtime"
ln -s "$shell_dir/Commons" "$stage/Commons"
ln -s "$shell_dir/Ui" "$stage/Ui"
for entry in "$repo"/*.qml; do ln -s "$entry" "$stage/${entry##*/}"; done
for dir in widgets components settings lib scripts; do ln -s "$repo/$dir" "$stage/$dir"; done
cp "$repo/tests/workspace-controls-ui.qml" "$stage/shell.qml"
status=0
XDG_RUNTIME_DIR="$stage/runtime" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic QT_QUICK_BACKEND=software \
  timeout 40s qs --no-color -p "$stage/shell.qml" > "$stage/result.log" 2>&1 || status=$?
# The offscreen theme singleton has no colours here; that noise is not ours.
rg -v "Unable to assign|of undefined" "$stage/result.log" > "$stage/filtered.log" || true
tail -n 70 "$stage/filtered.log"
if [ "$status" != 0 ] || ! rg -q 'WORKSPACE_CONTROLS_TOTAL 7 passed, 0 failed' "$stage/result.log" \
    || rg -q 'FAIL!|ReferenceError|TypeError|Failed to load configuration|Binding loop' "$stage/filtered.log"; then exit 1; fi
