#!/usr/bin/env bash
# Poll lab31 report on device. Logs to stderr file; prints DONE/FAILED/PROGRESS to stdout.
set -eu
S="${ADBMCP_ALLOWED_DEVICES:?set ADBMCP_ALLOWED_DEVICES}"
PKG="${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}"
ADB="${ADB_PATH:-adb}"
last_lines=0
stall=0
while :; do
  body=$($ADB -s "$S" exec-out run-as "$PKG" cat files/lab31-beta31.txt 2>/dev/null || true)
  lines=$(printf '%s\n' "$body" | wc -l)
  if printf '%s' "$body" | grep -q 'Finished pass=beta31'; then
    echo "DONE: beta31 finished"
    printf '%s\n' "$body" | tail -15
    exit 0
  fi
  phase=$(printf '%s\n' "$body" | grep -E '^BEGIN |^FAIL ' | tail -1 | head -c 140)
  if [ "$lines" = "$last_lines" ]; then stall=$((stall + 1)); else
    stall=0
    echo "PROGRESS: lines=$lines ${phase:-(no BEGIN yet)}"
    last_lines=$lines
  fi
  if [ "$stall" -ge 24 ]; then
    echo "FAILED: stalled 12m at lines=$lines"
    printf '%s\n' "$body" | tail -8
    exit 1
  fi
  sleep 30
done