#!/bin/sh
# Holdout: other sizes (160x80, 300x160, 560x330) and the alert rim on. Never view these renders while climbing.
set -eu
repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$repo"
out=$(mktemp -d /tmp/omaglimpse-climb-hold.XXXXXX)
trap 'rm -rf "$out"' EXIT HUP INT TERM
sh tests/climb/render.sh "$out" 160,300,560 80,160,330
sh tests/climb/render.sh "$out" 300 160 2
python3 "${JUDGE:-/home/tammy/.claude-extra/skills/hill-climb/scripts/judge.py}" \
  --rubric tests/climb/rubric.md --candidate "$out" --panel "${PANEL:-claude,codex}" --rounds "${ROUNDS:-2}" \
  --notes /tmp/omaglimpse-holdout-notes.md
