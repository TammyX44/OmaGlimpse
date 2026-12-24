#!/bin/sh
# Every test: node (including the env-gated QML suites), the QML runners, the
# Python tests and strict resize sweeps (plain, and with the alert rim on). Prints failures and ALL-DONE fail=N.
repo=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$repo" || exit 1
log=$(mktemp -d /tmp/omaglimpse-all.XXXXXX)
trap 'rm -rf "$log"' EXIT HUP INT TERM
fail=0
for f in tests/*.test.cjs; do
  LIST_CARD_QML_TESTS=1 NETWORK_QML_TESTS=1 HISTORY_QML_TESTS=1 GAUGE_QML_TESTS=1 RING_QML_TESTS=1 \
    node "$f" > "$log/n.log" 2>&1 || { fail=$((fail + 1)); echo "FAIL $f"; grep -m5 -E "not ok|MISMATCH|FAIL!|_FAILED" "$log/n.log" | cut -c1-200; }
done
for s in tests/run-*.sh tests/sampling-run-qml-tests.sh; do
  case "$s" in tests/run-all.sh|tests/run-resize-sweep.sh) continue ;; esac
  sh "$s" > "$log/q.log" 2>&1 || { fail=$((fail + 1)); echo "FAIL $s"; grep -E "FAIL|TOTAL|Binding|Error" "$log/q.log" | head -5; }
done
python3 -m unittest discover -s tests -p 'test_*.py' > "$log/p.log" 2>&1 \
  || { fail=$((fail + 1)); echo "FAIL python"; grep -E "^(FAIL|ERROR):" "$log/p.log" | head; }
SWEEP_CARDS=${SWEEP_CARDS:-systemMonitor,battery,media,topProcesses,networkSpeed,diskUsage,temperature} \
  sh tests/run-resize-sweep.sh --strict > "$log/s.log" 2>&1 || { fail=$((fail + 1)); echo "FAIL sweep"; cat "$log/s.log" | head; }
# The same cards with the sustained-reading rim on: it must cover exactly the card.
SWEEP_ALERT=2 SWEEP_CARDS=systemMonitor,temperature,diskUsage,battery \
  sh tests/run-resize-sweep.sh --strict > "$log/a.log" 2>&1 || { fail=$((fail + 1)); echo "FAIL alert sweep"; head "$log/a.log"; }
# Christmas decorations: no text may touch the garland or its ornament.
SWEEP_CHRISTMAS=1 SWEEP_WIDTHS=120,200,240,400,1300 SWEEP_HEIGHTS=56,110,150,280 \
  sh tests/run-resize-sweep.sh --strict > "$log/c.log" 2>&1 || { fail=$((fail + 1)); echo "FAIL christmas sweep"; head "$log/c.log"; }
echo "ALL-DONE fail=$fail"
[ "$fail" = 0 ]
