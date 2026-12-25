#!/bin/sh
# List tools from every MCP server in the phone suite catalog (built-in stdio + phone HTTP URLs).
# Start HTTP servers from the app: Settings → MCP servers → Phone MCP servers (needs Set up NewTermux).
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
android_local_dev_load
PKG="${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}"
ADB="${ADB_PATH:-adb}"
serial="${ADBMCP_ALLOWED_DEVICES:-}"

die() { echo "mcp-suite-probe: $*" >&2; exit 1; }
ok() { echo "mcp-suite-probe: OK — $*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help)
      echo "usage: tensorfold-phone-mcp-suite-probe.sh"
      exit 0 ;;
    *) die "unknown: $1" ;;
  esac
done

[ -n "$serial" ] || die "no device; use .local/android-dev.env"

$ADB -s "$serial" reverse --remove tcp:8765 2>/dev/null || true
$ADB -s "$serial" shell am force-stop "$PKG" 2>/dev/null || true
$ADB -s "$serial" shell am start -a com.thinkoff.tensorfold.MCP_SUITE_PROBE -n "$PKG/com.thinkoff.tensorfold.ChatActivity" >/dev/null 2>&1
sleep 8
json=$($ADB -s "$serial" exec-out run-as "$PKG" cat cache/mcp-suite-probe.json 2>/dev/null) || die "no mcp-suite-probe.json (install githubDebug with MCP_SUITE_PROBE)"
printf '%s\n' "$json" | head -c 6000
echo ""
if command -v jq >/dev/null 2>&1; then
  echo "$json" | jq -e '.ok == true and .savedCount >= 6 and .builtinLocalOk == true and .builtinNewTermuxOk == true' >/dev/null \
    || die "suite catalog or built-in tool exposure failed"
  echo "$json" | jq -r '.servers[] | "\(.display // .url): \(.toolCount // 0) tools \(if .ok then "OK" else .error end)"'
else
  echo "$json" | grep -q '"ok":true' || die "suite probe ok=false"
fi
ok "MCP suite catalog exposed"