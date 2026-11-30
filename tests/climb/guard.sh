#!/bin/sh
# Per-step guard: every node unit test, plus the strict resize sweep plain and with the alert rim on.
repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$repo" || exit 1
fail=0
for f in tests/*.test.cjs; do
  LIST_CARD_QML_TESTS=1 NETWORK_QML_TESTS=1 HISTORY_QML_TESTS=1 GAUGE_QML_TESTS=1 RING_QML_TESTS=1 \
    node "$f" > /tmp/climb-guard.log 2>&1 || { fail=$((fail + 1)); echo "FAIL $f"; grep -m5 -E "not ok|MISMATCH|FAIL!|_FAILED" /tmp/climb-guard.log | cut -c1-200; }
done
sh tests/run-resize-sweep.sh --strict > /tmp/climb-guard.log 2>&1 || { fail=$((fail + 1)); echo "FAIL sweep"; head -5 /tmp/climb-guard.log; }
SWEEP_ALERT=2 SWEEP_CARDS=systemMonitor,temperature,diskUsage,battery sh tests/run-resize-sweep.sh --strict > /tmp/climb-guard.log 2>&1 \
  || { fail=$((fail + 1)); echo "FAIL alert sweep"; head -5 /tmp/climb-guard.log; }
echo "guard fail=$fail"
[ "$fail" = 0 ]
