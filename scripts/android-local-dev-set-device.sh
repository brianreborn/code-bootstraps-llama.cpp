#!/bin/sh
# Save the current adb serial to .local/android-dev.env (scripts pick it up automatically).
set -eu
ROOT=$(unset CDPATH; cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/scripts/lib/android-local-dev.env.sh"
android_local_dev_load

serial="${1:-${ADBMCP_ALLOWED_DEVICES:-}}"
if [ -z "$serial" ]; then
  echo "android-local-dev-set-device: no device in state 'device'; run adb connect … first" >&2
  exit 1
fi

mkdir -p "$ROOT/.local"
_out="$ROOT/.local/android-dev.env"
{
  echo "# Written by scripts/android-local-dev-set-device.sh — loaded automatically by MCP/adb scripts"
  [ -n "${ADB_PATH:-}" ] && echo "ADB_PATH=$ADB_PATH"
  echo "ADBMCP_ALLOWED_DEVICES=$serial"
  echo "ANDROID_PACKAGE=${ANDROID_PACKAGE:-com.thinkoff.tensorfold.lab}"
} >"$_out"
echo "android-local-dev-set-device: wrote $_out"