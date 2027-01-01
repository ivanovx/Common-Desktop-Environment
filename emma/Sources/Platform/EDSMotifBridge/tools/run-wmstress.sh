#!/bin/sh
# Run a dtwm binary inside a private Xephyr server and stress it with wmstress.
#
# Usage: tools/run-wmstress.sh <dtwm-binary> [wmstress-binary] [windows] [rounds]
# Needs a host X display (WSLg provides :0) for Xephyr.
set -u
WM=${1:?usage: run-wmstress.sh <dtwm-binary> [wmstress] [windows] [rounds]}
STRESS=${2:-$(dirname "$0")/../../../../.build/debug/wmstress}
WINDOWS=${3:-6}
ROUNDS=${4:-3}
SCREEN=${XEPHYR_DISPLAY:-:5}
LOG=${TMPDIR:-/tmp}/wmstress-wm.log

Xephyr "$SCREEN" -screen 1280x800 -ac -br -noreset >/dev/null 2>&1 &
XPID=$!
sleep 1
DISPLAY=$SCREEN "$WM" >"$LOG" 2>&1 &
WMPID=$!
sleep 1.5

cpu_ms() {
    # utime + stime in clock ticks -> milliseconds
    awk -v hz="$(getconf CLK_TCK)" '{ printf "%d", ($14 + $15) * 1000 / hz }' "/proc/$1/stat" 2>/dev/null || echo -1
}
rss_kb() { awk '/VmRSS/ { print $2 }' "/proc/$1/status" 2>/dev/null || echo -1; }

START_CPU=$(cpu_ms "$WMPID")
DISPLAY=$SCREEN "$STRESS" "$WINDOWS" "$ROUNDS"
STATUS=$?
sleep 1
END_CPU=$(cpu_ms "$WMPID")
echo "wm alive: $(kill -0 "$WMPID" 2>/dev/null && echo yes || echo NO)"
echo "xserver alive: $(kill -0 "$XPID" 2>/dev/null && echo yes || echo NO)"
echo "wm cpu during test: $((END_CPU - START_CPU)) ms, rss: $(rss_kb "$WMPID") kB"
echo "--- wm log (last 25 lines) ---"
tail -25 "$LOG"
kill "$WMPID" 2>/dev/null
sleep 0.5
kill "$XPID" 2>/dev/null
wait 2>/dev/null
exit $STATUS
