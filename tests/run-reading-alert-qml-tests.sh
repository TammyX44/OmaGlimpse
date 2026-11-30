#!/bin/sh
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
shell_dir=${OMARCHY_SHELL_DIR:-/usr/share/omarchy/shell}
stage=$(mktemp -d /tmp/omaglimpse-alert-tests.XXXXXX)
trap 'rm -rf "$stage"' EXIT HUP INT TERM
ln -s "$shell_dir/Commons" "$stage/Commons"
ln -s "$shell_dir/Ui" "$stage/Ui"
for entry in "$repo"/*.qml; do ln -s "$entry" "$stage/${entry##*/}"; done
for dir in widgets components settings lib scripts; do ln -s "$repo/$dir" "$stage/$dir"; done
cp "$repo/tests/reading-alert-ui.qml" "$stage/shell.qml"
cp "$repo/tests/reading-alert-config.json" "$stage/config.json"
status=0
QML_XHR_ALLOW_FILE_READ=1 ALERT_TEST_CONFIG="$stage/config.json" \
  QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME=basic QT_QUICK_BACKEND=software \
  timeout 60s qs --no-color -p "$stage/shell.qml" > "$stage/result.log" 2>&1 || status=$?
# The offscreen theme singleton has no colours here; that noise is not ours.
rg -v "Unable to assign|of undefined" "$stage/result.log" > "$stage/filtered.log" || true
tail -n 70 "$stage/filtered.log"
if [ "$status" != 0 ] || ! rg -q 'ALERT_UI_TOTAL 8 passed, 0 failed' "$stage/result.log" \
    || rg -q 'FAIL!|ReferenceError|TypeError|Failed to load configuration|Binding loop' "$stage/filtered.log"; then exit 1; fi
