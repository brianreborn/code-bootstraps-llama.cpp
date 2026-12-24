#!/bin/sh
# Register on-device MCP in tensorfold githubDebug (Chaquopy local_mcp — no adb reverse).
#
#   sh scripts/tensorfold-phone-mcp-bootstrap.sh
#   sh scripts/tensorfold-phone-mcp-bootstrap.sh --enable-tool get_current_time
#
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
PKG=${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}
serial="${ADBMCP_ALLOWED_DEVICES:-}"
ENABLE_TOOL=""
ADB="${ADB_PATH:-$(command -v adb 2>/dev/null || true)}"

die() { echo "phone-mcp: $*" >&2; exit 1; }
note() { echo "phone-mcp: $*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --enable-tool) ENABLE_TOOL=$2; shift 2 ;;
    -h|--help)
      echo "usage: tensorfold-phone-mcp-bootstrap.sh [--enable-tool NAME]"
      exit 0 ;;
    *) die "unknown: $1" ;;
  esac
done

[ -n "$ADB" ] || die "adb not found"
if [ -z "$serial" ]; then
  for line in $($ADB devices 2>/dev/null | sed -n '2,$p'); do
    set -- $line
    [ "$2" = device ] && { serial=$1; break; }
  done
fi
[ -n "$serial" ] || die "no device; set ADBMCP_ALLOWED_DEVICES"

BOOT=$(mktemp)
trap 'rm -f "$BOOT"' EXIT
if [ -n "$ENABLE_TOOL" ]; then
  printf '[{"url":"local://python","token":"","enableTool":"%s"}]\n' "$ENABLE_TOOL" >"$BOOT"
else
  printf '[{"url":"local://python","token":""}]\n' >"$BOOT"
fi

$ADB -s "$serial" shell "run-as $PKG sh -c 'cat > files/mcp-bootstrap.json'" <"$BOOT" \
  || die "run-as failed (install githubDebug APK)"

note "pushed mcp-bootstrap.json (local://python / Chaquopy) — cold-start the app"
$ADB -s "$serial" shell am force-stop "$PKG"
$ADB -s "$serial" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 \
  || $ADB -s "$serial" shell am start -n "$PKG/com.thinkoff.tensorfold.ChatActivity" >/dev/null 2>&1 || true
note "host zword/adbmcp stay on the PC; on-phone MCP runs in-process via Python."