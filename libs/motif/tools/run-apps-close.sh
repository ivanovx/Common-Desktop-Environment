#!/bin/sh
# Start a dtwm binary in Xephyr, open real CDE apps, then press the frame X
# button on each and report whether the WM and the X server survive.
#
# Usage: tools/run-apps-close.sh <dtwm-binary> <wmclose-binary> [app ...]
set -u
WM=${1:?usage}
CLOSE=${2:?usage}
shift 2
APPS=${*:-"/usr/dt/bin/dtpad /usr/dt/bin/dtterm /usr/dt/bin/dtfile"}
SCREEN=${XEPHYR_DISPLAY:-:6}
LOG=${TMPDIR:-/tmp}/apps-close-wm.log

Xephyr "$SCREEN" -screen 1280x800 -ac -br -noreset >/tmp/apps-close-xephyr.log 2>&1 &
XPID=$!
sleep 1
DISPLAY=$SCREEN "$WM" >"$LOG" 2>&1 &
WMPID=$!
sleep 1.5
for app in $APPS; do
    DISPLAY=$SCREEN $app >/dev/null 2>&1 &
done
sleep 3
DISPLAY=$SCREEN "$CLOSE" 300
sleep 2
echo "wm alive: $(kill -0 "$WMPID" 2>/dev/null && echo yes || echo NO)"
echo "xserver alive: $(kill -0 "$XPID" 2>/dev/null && echo yes || echo NO)"
echo "--- xephyr log ---"; tail -15 /tmp/apps-close-xephyr.log
echo "--- wm log ---"; grep -vE "^  (MinorCode|ResourceID|ErrorSerial|CurrentSerial|Occurrence)" "$LOG" | tail -20
kill "$WMPID" 2>/dev/null
pkill -P $$ 2>/dev/null
sleep 0.5
kill "$XPID" 2>/dev/null
wait 2>/dev/null
