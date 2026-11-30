#!/bin/sh
# Offscreen renders of frosted vs liquid over the lake and light wallpapers.
# Uses the default OpenGL RHI (llvmpipe when LIBGL_ALWAYS_SOFTWARE=1) because
# QT_QUICK_BACKEND=software does not execute ShaderEffect.
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
shell_dir=${OMARCHY_SHELL_DIR:-/usr/share/omarchy/shell}
out=${PREVIEW_DIR:-/home/tammy/omaglimpse-video/verify/v4/glass/liquid}
mkdir -p "$out/dark" "$out/light"
render() {
  theme=$1 style=$2 mode=$3
  stage=$(mktemp -d /tmp/omaglimpse-liquid-preview.XXXXXX)
  mkdir -p "$stage/runtime"
  chmod 700 "$stage/runtime"
  ln -s "$shell_dir/Commons" "$stage/Commons"
  ln -s "$shell_dir/Ui" "$stage/Ui"
  for dir in components settings lib scripts widgets; do ln -s "$repo/$dir" "$stage/$dir"; done
  cp "$repo/tests/liquid-preview.qml" "$stage/shell.qml"
  dest="$out/$theme/${style}-${mode}.png"
  home=$HOME
  light=0
  wall=/home/tammy/omaglimpse-video/gen/wall-1-1080.png
  if [ "$theme" = light ]; then
    home=$(mktemp -d /tmp/omaglimpse-light-home.XXXXXX)
    mkdir -p "$home/.local/state/omarchy/current"
    cp -a /usr/share/omarchy/themes/catppuccin-latte "$home/.local/state/omarchy/current/theme"
    light=1
    wall=/home/tammy/omaglimpse-video/gen/wall-light-jp-1080.png
  fi
  status=0
  HOME="$home" XDG_RUNTIME_DIR="$stage/runtime" \
    QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=basic \
    QT_QUICK_BACKEND=opengl QSG_RHI_BACKEND=opengl LIBGL_ALWAYS_SOFTWARE=1 \
    GLASS_WALLPAPER="$wall" GLASS_STYLE="$style" GLASS_STRENGTH=70 \
    PREVIEW_MODE="$mode" PREVIEW_OUT="$dest" PREVIEW_LIGHT="$light" \
    timeout 50s qs --no-color -p "$stage/shell.qml" > "$stage/log" 2>&1 || status=$?
  grep -E 'PREVIEW_|Error|error|FAIL' "$stage/log" | head -20
  if [ "$status" != 0 ] || [ ! -f "$dest" ]; then
    echo "FAILED $theme $style $mode (exit $status)"
    tail -30 "$stage/log"
    rm -rf "$stage"
    return 1
  fi
  echo "ok $dest"
  rm -rf "$stage"
  if [ "$theme" = light ]; then rm -rf "$home"; fi
}
for theme in dark light; do
  for style in frosted liquid; do
    for mode in card200 card420 wall; do
      render "$theme" "$style" "$mode"
    done
  done
done
python3 - "$out" << 'PY'
import sys
from PIL import Image, ImageDraw, ImageFont
out = sys.argv[1]
def load(theme, style, mode):
    return Image.open(f"{out}/{theme}/{style}-{mode}.png").convert("RGB")
def crop_card(im, mode):
    # Cards sit on a 1920x1080 plate. Crop the region that holds them.
    if mode == "card200":
        return im.crop((760, 500, 1020, 660))
    if mode == "card420":
        return im.crop((620, 400, 1100, 720))
    return im.crop((20, 450, 1400, 700))
labels = []
rows = []
for theme, title in (("dark", "Lake, dark theme"), ("light", "Light wallpaper, Catppuccin Latte")):
    cells = []
    names = []
    for mode, caption in (("card200", "200x110"), ("card420", "420x260"), ("wall", "5-card wall")):
        for style in ("frosted", "liquid"):
            im = crop_card(load(theme, style, mode), mode)
            if mode == "wall":
                im = im.resize((im.width // 2, im.height // 2), Image.Resampling.LANCZOS)
            cells.append(im)
            names.append(f"{caption}  {style}")
    gap = 16
    label_h = 36
    width = sum(im.width for im in cells) + gap * (len(cells) + 1)
    height = label_h + max(im.height for im in cells) + 28
    row = Image.new("RGB", (width, height), (22, 24, 28) if theme == "dark" else (236, 232, 220))
    draw = ImageDraw.Draw(row)
    draw.text((gap, 8), title, fill=(240, 240, 240) if theme == "dark" else (40, 40, 48))
    x = gap
    for im, name in zip(cells, names):
        y = label_h
        row.paste(im, (x, y))
        draw.text((x, y + im.height + 4), name, fill=(210, 210, 210) if theme == "dark" else (40, 40, 48))
        x += im.width + gap
    rows.append(row)
sheet_w = max(r.width for r in rows)
sheet_h = sum(r.height for r in rows) + 12
sheet = Image.new("RGB", (sheet_w, sheet_h), (12, 12, 14))
y = 0
for r in rows:
    sheet.paste(r, (0, y))
    y += r.height + 6
dest = f"{out}/liquid-comparison.png"
sheet.save(dest)
print("comparison", dest, sheet.size)
PY
