#!/bin/sh
# Bake components/shaders/liquid.frag into a Qt 6 .qsb pack.
#
# qsb is not installed on this machine and system packages must not be
# installed for it. The binary used here comes from a user-local PySide6
# wheel, whose Qt Shader Tools build matches the desktop's Qt 6.12 line:
#
#   python3 -m venv "$HOME/omaglimpse-video/work/qsb-venv"
#   "$HOME/omaglimpse-video/work/qsb-venv/bin/pip" install 'PySide6==6.12.0'
#   QSB="$HOME/omaglimpse-video/work/qsb-venv/lib/python3.15/site-packages/PySide6/qsb"
#
# The live Quickshell process (Quickshell 0.3.2, Qt 6.12.1) maps
# libQt6OpenGL and NVIDIA EGL, not libvulkan. OpenGL consumes the GLSL
# variants. SPIR-V is still baked because `--qt6` always emits it and a
# Vulkan RHI would use it. `--qt6` is exactly:
#   --glsl "100 es,120,150" --hlsl 50 --msl 12
# which also stores SPIR-V (the baker's intermediate and the Vulkan target).
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
qsb=${QSB:-"$HOME/omaglimpse-video/work/qsb-venv/lib/python3.15/site-packages/PySide6/qsb"}
if [ ! -x "$qsb" ]; then
  echo "qsb not found at $qsb" >&2
  echo "Create the venv described in the header of this script." >&2
  exit 1
fi
src="$repo/components/shaders/liquid.frag"
out="$repo/components/shaders/liquid.frag.qsb"
"$qsb" --qt6 -o "$out" "$src"
"$qsb" -d "$out" | head -40
echo "baked $out"
