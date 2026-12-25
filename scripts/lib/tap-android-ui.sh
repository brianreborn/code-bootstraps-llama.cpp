#!/bin/sh
# Tap a control by UI Automator dump (substring match on text= or content-desc=).
# Usage: . scripts/lib/tap-android-ui.sh
#   tap_android_ui "$ADB" "$serial" "Allow once"
tap_android_ui() {
  adb=$1 serial=$2 label=$3
  [ -n "$adb" ] && [ -n "$serial" ] && [ -n "$label" ] || return 1
  $adb -s "$serial" shell uiautomator dump /sdcard/window_dump.xml >/dev/null 2>&1
  dump=$($adb -s "$serial" shell cat /sdcard/window_dump.xml 2>/dev/null)
  [ -n "$dump" ] || return 1
  node=$(printf '%s' "$dump" | tr '\n' ' ' | sed 's/></>\n</g' | grep -F "$label" | head -1)
  [ -n "$node" ] || return 1
  coords=$(printf '%s' "$node" | sed -n 's/.*bounds="\[\([0-9][0-9]*\),\([0-9][0-9]*\)\]\[\([0-9][0-9]*\),\([0-9][0-9]*\)\]".*/\1 \2 \3 \4/p' | head -1)
  [ -n "$coords" ] || return 1
  set -- $coords
  x=$(( ($1 + $3) / 2 ))
  y=$(( ($2 + $4) / 2 ))
  $adb -s "$serial" shell input tap "$x" "$y"
  return 0
}

_ui_dump() {
  adb=$1 serial=$2
  $adb -s "$serial" shell uiautomator dump /sdcard/window_dump.xml >/dev/null 2>&1
  $adb -s "$serial" shell cat /sdcard/window_dump.xml 2>/dev/null
}

tap_android_new_chat() {
  adb=$1 serial=$2
  dump=$(_ui_dump "$adb" "$serial")
  if printf '%s' "$dump" | grep -q 'LocalFrontier Rooms'; then
    tap_android_ui "$adb" "$serial" "Back" || $adb -s "$serial" shell input keyevent 4
    sleep 1
    dump=$(_ui_dump "$adb" "$serial")
  fi
  if printf '%s' "$dump" | grep -F '+ New' >/dev/null; then
    tap_android_ui "$adb" "$serial" 'content-desc="New chat"' && return 0
    tap_android_ui "$adb" "$serial" 'text="+ New"' && return 0
    tap_android_ui "$adb" "$serial" "New chat" && return 0
    tap_android_ui "$adb" "$serial" "+ New" && return 0
  fi
  return 1
}

tap_android_send() {
  adb=$1 serial=$2
  $adb -s "$serial" shell uiautomator dump /sdcard/window_dump.xml >/dev/null 2>&1
  dump=$($adb -s "$serial" shell cat /sdcard/window_dump.xml 2>/dev/null)
  [ -n "$dump" ] || return 1
  node=$(printf '%s' "$dump" | tr '\n' ' ' | sed 's/></>\n</g' \
    | grep 'text="↑"' | grep 'clickable="true"' | grep 'enabled="true"' | tail -1)
  [ -n "$node" ] || node=$(printf '%s' "$dump" | tr '\n' ' ' | sed 's/></>\n</g' \
    | grep 'text="↑"' | grep 'clickable="true"' | tail -1)
  [ -n "$node" ] || return 1
  coords=$(printf '%s' "$node" | sed -n 's/.*bounds="\[\([0-9][0-9]*\),\([0-9][0-9]*\)\]\[\([0-9][0-9]*\),\([0-9][0-9]*\)\]".*/\1 \2 \3 \4/p' | head -1)
  [ -n "$coords" ] || return 1
  set -- $coords
  x=$(( ($1 + $3) / 2 ))
  y=$(( ($2 + $4) / 2 ))
  $adb -s "$serial" shell input tap "$x" "$y"
  return 0
}

tap_composer() {
  adb=$1 serial=$2
  # Message hint on Qwen chat (varies slightly by build).
  tap_android_ui "$adb" "$serial" "Message" && return 0
  tap_android_ui "$adb" "$serial" "Type a message" && return 0
  h=$($adb -s "$serial" shell wm size 2>/dev/null | sed -n 's/.*: \([0-9]*\)x\([0-9]*\).*/\2/p' | head -1)
  [ -z "$h" ] && h=2340
  $adb -s "$serial" shell input tap 400 $(( h * 9 / 10 ))
}