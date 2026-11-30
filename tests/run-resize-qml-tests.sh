#!/bin/sh
# Resize handles. The overlay is loaded hidden (it never maps a surface) and the
# test window is a small toplevel, so this needs a running Wayland session.
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
shell_dir=${OMARCHY_SHELL_DIR:-/usr/share/omarchy/shell}
stage=$(mktemp -d /tmp/omaglimpse-resize-tests.XXXXXX)
trap 'rm -rf "$stage"' EXIT HUP INT TERM
mkdir -p "$stage/runtime"
chmod 700 "$stage/runtime"
ln -s "$shell_dir/Commons" "$stage/Commons"
ln -s "$shell_dir/Ui" "$stage/Ui"
for entry in "$repo"/*.qml; do ln -s "$entry" "$stage/${entry##*/}"; done
for dir in widgets components settings lib scripts; do ln -s "$repo/$dir" "$stage/$dir"; done
cp "$repo/tests/resize-ui-smoke.qml" "$stage/shell.qml"
cp "$repo/tests/resize-config.json" "$stage/config.json"
status=0
RESIZE_TEST_CONFIG="$stage/config.json" \
  QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME=basic QT_QUICK_BACKEND=software \
  timeout 40s qs --no-color -p "$stage/shell.qml" > "$stage/result.log" 2>&1 || status=$?
cp "$stage/result.log" "${RESIZE_TEST_LOG:-/dev/null}" 2>/dev/null || true
tail -n 70 "$stage/result.log"
if [ "$status" != 0 ] || ! rg -q 'RESIZE_UI_TOTAL 10 passed, 0 failed' "$stage/result.log" \
    || rg -q 'FAIL!|ReferenceError|TypeError|Failed to load configuration|Binding loop' "$stage/result.log"; then exit 1; fi
