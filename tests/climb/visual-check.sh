#!/bin/sh
# Score: median judge score (0-10) over 14 renders (7 cards x 200x110 and 420x260). Last stdout line is the number.
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$repo"
out=$(mktemp -d /tmp/omaglimpse-climb-vis.XXXXXX)
trap 'rm -rf "$out"' EXIT HUP INT TERM
sh tests/climb/render.sh "$out" 200,420 110,260
python3 "${JUDGE:-/home/tammy/.claude-extra/skills/hill-climb/scripts/judge.py}" \
  --rubric tests/climb/rubric.md --candidate "$out" --panel "${PANEL:-claude,codex}" --rounds "${ROUNDS:-2}"
