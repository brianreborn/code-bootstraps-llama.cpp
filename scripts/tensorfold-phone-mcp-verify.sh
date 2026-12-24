#!/bin/sh
# Verify fork MCP: local://python bootstrap, new chat, model tool call, approve, UTC result.
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
PKG=${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}
TOOL=${MCP_VERIFY_TOOL:-get_current_time}
ADB="${ADB_PATH:-$(command -v adb 2>/dev/null || true)}"
serial="${ADBMCP_ALLOWED_DEVICES:-}"
PROMPT=${MCP_VERIFY_PROMPT:-'Use the MCP tool mcp_remote only. Arguments: {"timezone":"UTC"}. Reply with the tool result text only.'}

die() { echo "mcp-verify: FAIL — $*" >&2; exit 1; }
ok() { echo "mcp-verify: OK — $*"; }

[ -n "$ADB" ] || die "adb not found"
if [ -z "$serial" ]; then
  for line in $($ADB devices 2>/dev/null | sed -n '2,$p'); do
    set -- $line
    [ "$2" = device ] && { serial=$1; break; }
  done
fi
[ -n "$serial" ] || die "no device; set ADBMCP_ALLOWED_DEVICES"

flavor=$($ADB -s "$serial" shell dumpsys package "$PKG" 2>/dev/null | grep -i versionName | head -1) || true
echo "mcp-verify: device=$serial pkg=$PKG ($flavor)"

. "$ROOT/scripts/lib/tap-android-ui.sh"

# 0) Chaquopy path without UI (fast fail if engine missing).
if sh "$ROOT/scripts/tensorfold-local-mcp-probe.sh" 2>/dev/null; then
  ok "local_mcp broadcast probe"
else
  echo "mcp-verify: WARN broadcast probe failed — need githubDebug with LocalMcpProbe; continuing UI path…"
fi

# 1) Bootstrap local MCP (githubDebug / Chaquopy).
sh "$ROOT/scripts/tensorfold-phone-mcp-bootstrap.sh" --enable-tool "$TOOL"

# 2) Fresh chat (never tap far-left — that is Rooms).
$ADB -s "$serial" shell am start -n "$PKG/com.thinkoff.tensorfold.ChatActivity" >/dev/null 2>&1
sleep 6
tap_android_new_chat "$ADB" "$serial" || die "could not tap + New (open chat screen; dismiss Rooms only via Back on that screen)"
sleep 1

# 3) Composer + prompt + send.
tap_composer "$ADB" "$serial"
sleep 0.5
sh "$ROOT/scripts/adb-input-text.sh" "$PROMPT"
sleep 0.5
tap_android_send "$ADB" "$serial" || $ADB -s "$serial" shell input keyevent 66

$ADB -s "$serial" logcat -c 2>/dev/null || true
echo "mcp-verify: waiting for model + MCP approval (poll up to ~3 min wall clock)…"

approved=0
found_utc=0
i=0
while [ "$i" -lt 45 ]; do
  sleep 3
  i=$((i + 1))
  if [ "$approved" -eq 0 ]; then
    if tap_android_ui "$ADB" "$serial" "SEND ONCE" 2>/dev/null \
      || tap_android_ui "$ADB" "$serial" "Send once" 2>/dev/null; then
      ok "tapped Send once"
      approved=1
      sleep 3
    fi
  fi
  $ADB -s "$serial" shell uiautomator dump /sdcard/window_dump.xml >/dev/null 2>&1 || true
  dump=$($ADB -s "$serial" shell cat /sdcard/window_dump.xml 2>/dev/null || true)
  if printf '%s' "$dump" | grep -qE 'UTC[^0-9]*20[0-9]{2}-[0-9]{2}-[0-9]{2}|20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}'; then
    found_utc=1
    break
  fi
  if $ADB -s "$serial" logcat -d 2>/dev/null | grep -qiE 'MCP call blocked|bootstrap failed|MCP interrupted'; then
    die "logcat shows MCP failure — check Settings → MCP servers and Qwen4 model loaded"
  fi
done

[ "$approved" -eq 1 ] || die "MCP approval dialog never appeared (model may not have emitted mcp_remote — is Qwen4 loaded?)"
[ "$found_utc" -eq 1 ] || die "no UTC timestamp on screen after approve — tool path incomplete"

ok "local:// MCP end-to-end ($TOOL)"
exit 0