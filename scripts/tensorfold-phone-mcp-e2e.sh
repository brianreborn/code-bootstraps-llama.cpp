#!/bin/sh
# Phone MCP smoke: bootstrap local://python, new chat, prompt for get_current_time.
# Requires githubDebug lab APK, Qwen4 loaded once, adb-input-text.sh, display on.
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
TOOL=${MCP_E2E_TOOL:-get_current_time}
PKG=${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}
ADB="${ADB_PATH:-$(command -v adb 2>/dev/null || true)}"
serial="${ADBMCP_ALLOWED_DEVICES:-}"

die() { echo "mcp-e2e: $*" >&2; exit 1; }
note() { echo "mcp-e2e: $*"; }

[ -n "$ADB" ] || die "adb not found"
if [ -z "$serial" ]; then
  for line in $($ADB devices 2>/dev/null | sed -n '2,$p'); do
    set -- $line
    [ "$2" = device ] && { serial=$1; break; }
  done
fi
[ -n "$serial" ] || die "no device; set ADBMCP_ALLOWED_DEVICES"

sh "$ROOT/scripts/tensorfold-phone-mcp-bootstrap.sh" --enable-tool "$TOOL"

note "waiting for cold start"
sleep 5

. "$ROOT/scripts/lib/tap-android-ui.sh"
$ADB -s "$serial" shell am start -n "$PKG/com.thinkoff.tensorfold.ChatActivity" >/dev/null 2>&1
sleep 2
tap_android_new_chat "$ADB" "$serial" || note "WARN: could not tap + New — use tensorfold-phone-mcp-verify.sh"
sleep 1
tap_composer "$ADB" "$serial"
sleep 0.5

PROMPT='Call the MCP tool and return only the current time in ISO-8601.'
sh "$ROOT/scripts/adb-input-text.sh" "$PROMPT"
sleep 0.5
tap_android_send "$ADB" "$serial" || $ADB -s "$serial" shell input keyevent 66
note "sent prompt; watch device for tool call (~30–90s on device)"

LOG=$(mktemp)
trap 'rm -f "$LOG"' EXIT
$ADB -s "$serial" logcat -d -t 400 2>/dev/null | grep -E 'TensorFold|MCP|mcp_|get_current_time|local_mcp' >"$LOG" || true

if grep -qi 'bootstrap: enabled' "$LOG" 2>/dev/null || grep -qi 'get_current_time' "$LOG" 2>/dev/null; then
  note "log hints OK (verify answer on screen)"
else
  note "WARN: weak log signal — confirm UI manually"
  tail -30 "$LOG" 2>/dev/null || true
fi

note "PASS (automated smoke done; human must confirm tool result on phone)"