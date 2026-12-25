#!/bin/sh
# Register on-device MCP in tensorfold githubDebug (Chaquopy local_mcp — no adb reverse).
#
#   sh scripts/tensorfold-phone-mcp-bootstrap.sh
#   sh scripts/tensorfold-phone-mcp-bootstrap.sh --enable-tool get_current_time
#   sh scripts/tensorfold-phone-mcp-bootstrap.sh --server newtermux --enable-tool execute
#
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
android_local_dev_load
PKG="${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}"
serial="${ADBMCP_ALLOWED_DEVICES:-}"
ENABLE_TOOL=""
SERVER="python"
ADB="${ADB_PATH:-adb}"

die() { echo "phone-mcp: $*" >&2; exit 1; }
note() { echo "phone-mcp: $*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --enable-tool) ENABLE_TOOL=$2; shift 2 ;;
    --server) SERVER=$2; shift 2 ;;
    -h|--help)
      echo "usage: tensorfold-phone-mcp-bootstrap.sh [--server python|newtermux] [--enable-tool NAME]"
      exit 0 ;;
    *) die "unknown: $1" ;;
  esac
done

[ -n "$serial" ] || die "no device; use .local/android-dev.env"

BOOT=$(mktemp)
trap 'rm -f "$BOOT"' EXIT
case "$SERVER" in
  python) SCRIPT=local_mcp.py ;;
  newtermux) SCRIPT=newtermux_mcp.py ;;
  *) die "server must be python or newtermux" ;;
esac
if [ -n "$ENABLE_TOOL" ]; then
  printf '{"mcpServers":{"%s":{"command":"python","args":["%s"]}},"enableTool":"%s"}\n' "$SERVER" "$SCRIPT" "$ENABLE_TOOL" >"$BOOT"
else
  printf '{"mcpServers":{"%s":{"command":"python","args":["%s"]}}}\n' "$SERVER" "$SCRIPT" >"$BOOT"
fi

$ADB -s "$serial" shell "run-as $PKG sh -c 'cat > files/mcp-bootstrap.json'" <"$BOOT" \
  || die "run-as failed (install githubDebug APK)"

note "pushed mcp-bootstrap.json (command python, args $SCRIPT) — cold-start the app"
$ADB -s "$serial" shell am force-stop "$PKG"
$ADB -s "$serial" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 \
  || $ADB -s "$serial" shell am start -n "$PKG/com.thinkoff.tensorfold.ChatActivity" >/dev/null 2>&1 || true
note "host zword/adbmcp stay on the PC; on-phone MCP runs in-process via Python."