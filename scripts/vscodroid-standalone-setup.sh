#!/bin/sh
# Temporary adb setup for a standalone VSCodroid test. Not an MCP tool surface.
#   sh scripts/vscodroid-standalone-setup.sh
# Env: ADB_PATH, ADBMCP_ALLOWED_DEVICES, VSCODROID_APK (optional sideload),
#      VSCODROID_REMOTE_DIR (default /sdcard/Documents/vscodroid-standalone)
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
android_local_dev_load
android_local_dev_note_device

PKG=com.vscodroid
SRC="$ROOT/config/vscodroid-standalone"
REMOTE=${VSCODROID_REMOTE_DIR:-/sdcard/Documents/vscodroid-standalone}
ADB="${ADB_PATH:-adb}"
serial="${ADBMCP_ALLOWED_DEVICES:-}"

die() { echo "vscodroid-setup: FAIL — $*" >&2; exit 1; }
note() { echo "vscodroid-setup: $*"; }

[ -n "$serial" ] || die "no device; set ADBMCP_ALLOWED_DEVICES"
[ -d "$SRC" ] || die "missing $SRC"
"$ADB" -s "$serial" get-state 2>/dev/null | grep -q '^device$' || die "device $serial not ready"

if ! "$ADB" -s "$serial" shell pm path "$PKG" 2>/dev/null | grep -q '^package:'; then
  APK=${VSCODROID_APK:-}
  [ -n "$APK" ] && [ -f "$APK" ] || die "VSCodroid is not installed; install from Play or set VSCODROID_APK"
  note "installing $APK"
  "$ADB" -s "$serial" install -r -t "$APK" || die "adb install failed"
fi

ver=$("$ADB" -s "$serial" shell dumpsys package "$PKG" | sed -n 's/.*versionName=//p' | head -1 | tr -d '\r')
note "package $PKG $ver"

"$ADB" -s "$serial" shell mkdir -p "$REMOTE/.vscode" || die "mkdir $REMOTE"
"$ADB" -s "$serial" push "$SRC/hello.py" "$REMOTE/hello.py" >/dev/null
"$ADB" -s "$serial" push "$SRC/mcp_echo.py" "$REMOTE/mcp_echo.py" >/dev/null
"$ADB" -s "$serial" push "$SRC/README.md" "$REMOTE/README.md" >/dev/null
"$ADB" -s "$serial" push "$SRC/.vscode/mcp.json" "$REMOTE/.vscode/mcp.json" >/dev/null
"$ADB" -s "$serial" shell "test -f $REMOTE/hello.py && test -f $REMOTE/mcp_echo.py && test -f $REMOTE/.vscode/mcp.json" \
  || die "push did not land at $REMOTE"
note "pushed standalone project to $REMOTE"

"$ADB" -s "$serial" shell am start -n "$PKG/.SplashActivity" >/dev/null
note "launched VSCodroid"
note "File → Open Folder → On the device → Documents/vscodroid-standalone"
note "then: python3 hello.py ; MCP: List Servers → standalone → echo / ping"
