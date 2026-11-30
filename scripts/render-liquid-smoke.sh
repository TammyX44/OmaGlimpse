#!/bin/sh
# Render one liquid card with the real shader. Tries the default RHI offscreen
# (OpenGL on this machine), then says so if that cannot produce a PNG.
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
shell_dir=${OMARCHY_SHELL_DIR:-/usr/share/omarchy/shell}
stage=$(mktemp -d /tmp/omaglimpse-liquid-smoke.XXXXXX)
trap 'rm -rf "$stage"' EXIT HUP INT TERM
mkdir -p "$stage/runtime"
chmod 700 "$stage/runtime"
ln -s "$shell_dir/Commons" "$stage/Commons"
ln -s "$shell_dir/Ui" "$stage/Ui"
for dir in components settings lib scripts; do ln -s "$repo/$dir" "$stage/$dir"; done
cp "$repo/tests/liquid-smoke.qml" "$stage/shell.qml"
out=${SMOKE_OUT:-/tmp/liquid-smoke.png}
rm -f "$out"
status=0
XDG_RUNTIME_DIR="$stage/runtime" \
  QT_QPA_PLATFORM=${QT_QPA_PLATFORM:-offscreen} QT_QPA_PLATFORMTHEME=basic \
  QT_QUICK_BACKEND=opengl \
  QSG_RHI_BACKEND=${QSG_RHI_BACKEND:-opengl} \
  LIBGL_ALWAYS_SOFTWARE=${LIBGL_ALWAYS_SOFTWARE:-1} \
  QT_LOGGING_RULES=${QT_LOGGING_RULES:-qt.rhi.general=true} \
  GLASS_WALLPAPER=${GLASS_WALLPAPER:-/home/tammy/omaglimpse-video/gen/wall-1-1080.png} \
  SMOKE_OUT="$out" \
  timeout 40s qs --no-color -p "$stage/shell.qml" > "$stage/log" 2>&1 || status=$?
echo "exit=$status"
grep -E 'SMOKE_|error|Error|failed|Failed|shader' "$stage/log" | head -40
if [ -f "$out" ]; then echo "png=$out"; python3 -c "
from PIL import Image
im=Image.open('$out')
print('size', im.size, 'extrema', im.convert('RGB').getextrema())
"; else echo "no png"; fi
