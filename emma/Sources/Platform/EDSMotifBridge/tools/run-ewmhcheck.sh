#!/bin/sh
# Run ewmhcheck against a dtwm binary in a private Xephyr, then resize the
# Xephyr screen with xrandr and verify the WM follows (_NET_DESKTOP_GEOMETRY).
#
# Usage: tools/run-ewmhcheck.sh <dtwm-binary> [ewmhcheck-binary]
set -u
WM=${1:?usage: run-ewmhcheck.sh <dtwm-binary> [ewmhcheck]}
CHECK=${2:-$(dirname "$0")/../../../../.build/debug/ewmhcheck}
SCREEN=${XEPHYR_DISPLAY:-:7}
LOG=${TMPDIR:-/tmp}/ewmhcheck-wm.log

Xephyr "$SCREEN" -screen 1280x800 -resizeable -ac -br -noreset >/dev/null 2>&1 &
XPID=$!
sleep 1
DISPLAY=$SCREEN "$WM" >"$LOG" 2>&1 &
WMPID=$!
sleep 1.5
DISPLAY=$SCREEN "$CHECK"
STATUS=$?
if command -v xrandr >/dev/null 2>&1 && DISPLAY=$SCREEN xrandr -s 1024x768 >/dev/null 2>&1; then
    sleep 0.5
    GEOMETRY=$(DISPLAY=$SCREEN xprop -root _NET_DESKTOP_GEOMETRY | sed 's/.*= //')
    if [ "$GEOMETRY" = "1024, 768" ]; then
        echo "PASS screen resize followed (_NET_DESKTOP_GEOMETRY = $GEOMETRY)"
    else
        echo "FAIL screen resize not followed (_NET_DESKTOP_GEOMETRY = $GEOMETRY)"
        STATUS=1
    fi
else
    echo "SKIP screen resize: xrandr cannot resize this server"
fi
echo "wm alive: $(kill -0 "$WMPID" 2>/dev/null && echo yes || echo NO)"
echo "--- wm log ---"
grep -vE "^  (MinorCode|ResourceID|ErrorSerial|CurrentSerial|Occurrence)|marquee" "$LOG" | tail -15
kill "$WMPID" 2>/dev/null
sleep 0.5
kill "$XPID" 2>/dev/null
wait 2>/dev/null
exit $STATUS
